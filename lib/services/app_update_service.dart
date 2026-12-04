import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class AppRelease {
  const AppRelease({
    required this.versionName,
    required this.versionCode,
    required this.apkUrl,
    required this.sha256,
    required this.notes,
    required this.size,
  });

  final String versionName;
  final int versionCode;
  final String apkUrl;
  final String sha256;
  final String notes;
  final int size;

  factory AppRelease.fromJson(
    Map<String, dynamic> json,
    Map<String, dynamic> artifact,
  ) => AppRelease(
    versionName: json['versionName'] as String? ?? '',
    versionCode: (json['versionCode'] as num?)?.toInt() ?? 0,
    apkUrl: artifact['apkUrl'] as String? ?? '',
    sha256: (artifact['sha256'] as String? ?? '').toLowerCase(),
    notes: json['notes'] as String? ?? '',
    size: (artifact['size'] as num?)?.toInt() ?? 0,
  );
}

class AppUpdateService {
  AppUpdateService._();

  static const currentVersionName = '1.0.68';
  static const currentVersionCode = 72;

  static const manifestUrl =
      'https://gitee.com/tktcr/jlucloud-releases/raw/master/update.json';

  static const _channel = MethodChannel('com.jlu.jlu_cloud/updater');

  static Future<AppRelease> check() async {
    if (manifestUrl.isEmpty) {
      throw const FormatException('更新源尚未配置');
    }
    final uri = Uri.parse(manifestUrl);
    if (uri.scheme != 'https') throw const FormatException('更新地址必须使用 HTTPS');
    final response = await http.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw HttpException('更新服务器返回 ${response.statusCode}');
    }
    final json =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final abi =
        await _channel.invokeMethod<String>('primaryAbi') ?? 'arm64-v8a';
    final artifacts = json['artifacts'] as Map<String, dynamic>? ?? const {};
    final artifact = artifacts[abi] as Map<String, dynamic>?;
    if (artifact == null) throw FormatException('没有适用于本设备（$abi）的安装包');
    final release = AppRelease.fromJson(json, artifact);
    if (release.versionCode <= 0 ||
        release.versionName.isEmpty ||
        release.apkUrl.isEmpty ||
        release.sha256.length != 64) {
      throw const FormatException('更新信息格式不正确');
    }
    if (Uri.parse(release.apkUrl).scheme != 'https') {
      throw const FormatException('安装包地址必须使用 HTTPS');
    }
    return release;
  }

  static Future<File> download(
    AppRelease release,
    void Function(double progress) onProgress,
  ) async {
    final request = http.Request('GET', Uri.parse(release.apkUrl));
    final response = await request.send().timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw HttpException('安装包下载失败：${response.statusCode}');
    }
    final expected = response.contentLength ?? release.size;
    final directory = Directory(
      '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}updates',
    );
    await directory.create(recursive: true);
    final file = File(
      '${directory.path}${Platform.pathSeparator}JLUCloud-${release.versionName}.apk',
    );
    final sink = file.openWrite();
    var received = 0;
    try {
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (expected > 0) onProgress(received / expected);
      }
    } finally {
      await sink.close();
    }
    final digest = (await sha256.bind(file.openRead()).first).toString();
    if (digest.toLowerCase() != release.sha256) {
      await file.delete();
      throw const FormatException('安装包校验失败，请重新下载');
    }
    onProgress(1);
    return file;
  }

  static Future<String> install(File apk) async {
    return await _channel.invokeMethod<String>('installApk', {
          'path': apk.path,
        }) ??
        'unknown';
  }
}
