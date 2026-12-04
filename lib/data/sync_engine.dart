import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'app_controller.dart';
import 'academic_fetch.dart';
import 'academic_snapshot.dart';
import 'jlu_parser.dart';
import '../models/models.dart';
import '../models/credit_plan.dart';
import '../services/session_store.dart';
import '../services/jlu_login_route.dart';

enum SyncResult {
  cancelled,
  success,
  partial,
  sessionExpired,
  failed,
  timedOut,
}

class SyncSummary {
  const SyncSummary({
    required this.gradeCount,
    required this.courseCount,
    required this.examCount,
    this.failedCategories = const [],
  });

  final int gradeCount;
  final int courseCount;
  final int examCount;
  final List<String> failedCategories;
}

/// 常驻后台的同步引擎：拥有一个隐藏 WebView，用于“静默刷新真实数据”。
class SyncEngine {
  SyncEngine._();
  static final SyncEngine instance = SyncEngine._();

  late final WebViewController controller;
  AppController? app;

  bool _fetching = false;
  int _generation = 0;
  int _phase = 0;
  int _run = 0;
  String _base = '';
  String _vpnSuffix = '?vpn-12-o2-iedu.jlu.edu.cn';
  AcademicSnapshot? _snapshot;
  String _semester = '';
  Semester? _cur;
  List<Semester> _sems = [];
  List<Grade> _grades = [];
  DateTime? _gradesReadAt;
  String? _gradeOwner;
  Completer<SyncResult>? _completer;
  Timer? _timeout;
  SyncSummary? lastSummary;
  int _courseCount = 0;
  int _examCount = 0;

  bool get fetching => _fetching;

  void setup() {
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFFFFFFF))
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 12; Pixel 5) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (_) {},
          onPageStarted: (url) {
            if (_fetching && _isLoginUrl(url)) {
              _finish(SyncResult.sessionExpired);
            }
          },
          onPageFinished: (url) {
            if (!_fetching) return;
            if (_isLoginUrl(url)) {
              _finish(SyncResult.sessionExpired);
              return;
            }
            _injectFetch();
          },
          onWebResourceError: (error) {
            if (_fetching && error.isForMainFrame == true) {
              _finish(SyncResult.failed);
            }
          },
          onNavigationRequest: (request) {
            final url = request.url.toLowerCase();
            if (_fetching && _isLoginUrl(url)) {
              _finish(SyncResult.sessionExpired);
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..addJavaScriptChannel('JluBridge', onMessageReceived: _handleBridge);
  }

  Future<SyncResult> refresh(AppController appController) async {
    if (_fetching) return _completer?.future ?? SyncResult.failed;
    app = appController;
    _generation = appController.sessionGeneration;
    appController.addListener(_accountChanged);
    _completer = Completer<SyncResult>();
    final result = _completer!.future;
    _fetching = true;
    _phase = 0;
    final run = ++_run;
    _cur = null;
    lastSummary = null;
    _courseCount = 0;
    _examCount = 0;
    _watchPhase();
    appController.setSyncing(true);
    try {
      final route = await SessionStore.readLoginRoute().timeout(
        const Duration(seconds: 10),
      );
      if (!_fetching || _run != run) return await result;
      _base =
          route?.base ??
          'https://vpn.jlu.edu.cn/https/${JluLoginRoute.educationProxyId}';
      _vpnSuffix = route?.suffix ?? '?vpn-12-o2-iedu.jlu.edu.cn';
      await _restoreSession(run).timeout(const Duration(seconds: 10));
      if (!_fetching || _run != run) return await result;
      await controller.loadRequest(
        Uri.parse(
          '$_base/jwapp/sys/cjcx/*default/index.do?THEME=purple&EMAP_LANG=zh#/cjcx',
        ),
      );
    } catch (_) {
      if (_fetching && _run == run) _finish(SyncResult.failed);
    }
    return result;
  }

  void _accountChanged() {
    if (_fetching && app!.sessionGeneration != _generation) {
      ++_run;
      _finish(SyncResult.cancelled);
    }
  }

  void _finish(SyncResult result) {
    app?.removeListener(_accountChanged);
    _timeout?.cancel();
    _timeout = null;
    _fetching = false;
    final completer = _completer;
    _completer = null;
    app?.setSyncing(false);
    if (completer != null && !completer.isCompleted) completer.complete(result);
  }

  void _watchPhase({Duration limit = const Duration(seconds: 90)}) {
    _timeout?.cancel();
    _timeout = Timer(limit, () {
      if (_fetching) _finish(SyncResult.timedOut);
    });
  }

  void _go(String module, String route) {
    _watchPhase();
    controller.loadRequest(
      Uri.parse(
        '$_base/jwapp/sys/$module/*default/index.do?THEME=purple&EMAP_LANG=zh#/$route',
      ),
    );
  }

  void _injectFetch() {
    // Loading a VPN module and reading its records have separate deadlines.
    _watchPhase(limit: const Duration(seconds: 45));
    final js = academicFetchScript(
      base: _base,
      vpnSuffix: _vpnSuffix,
      phase: _phase,
      semesters: _sems.map((s) => s.id),
      refresh: true,
      run: _run,
    );
    controller.runJavaScript(js).catchError((Object error) {
      if (_fetching) _finish(SyncResult.failed);
    });
  }

  void _handleBridge(JavaScriptMessage msg) {
    try {
      final data = jsonDecode(msg.message) as Map<String, dynamic>;
      if (!_fetching || data['run'] != _run) return;
      if (data['t'] == 'expired') {
        _finish(SyncResult.sessionExpired);
        return;
      }
      if (data['t'] != 'sync') return;
      final phase = (data['phase'] as num?)?.toInt() ?? -1;
      if (phase != _phase) return;
      if (data['err'] != null) {
        _finish(SyncResult.failed);
        return;
      }
      if (phase == 0) {
        if ((data['status'] as num?)?.toInt() != 200) {
          _finish(
            (data['status'] as num?)?.toInt() == 401 ||
                    (data['status'] as num?)?.toInt() == 403
                ? SyncResult.sessionExpired
                : SyncResult.failed,
          );
          return;
        }
        final text = (data['txt'] as String?) ?? '';
        if (_isLoginResponse(text, data['url'] as String?)) {
          _finish(SyncResult.sessionExpired);
          return;
        }
        _grades = JluParser.grades(text);
        _gradeOwner = JluParser.recordOwner(
          text,
          'xscjcx',
          pageOwner: data['pageOwner'] as String?,
        );
        _gradesReadAt = DateTime.now();
        final map = <String, Semester>{
          if (app!.ownsAcademicData(CreditPlan.accountKey(_gradeOwner)))
            for (final t in app!.semesters) t.id: t,
        };
        for (final g in _grades) {
          if (g.semesterId.isNotEmpty) {
            map[g.semesterId] = Semester(g.semesterId, g.semesterLabel);
          }
        }
        _sems = map.values.toList()..sort((a, b) => b.id.compareTo(a.id));
        _phase = 1;
        _go('wdkb', 'xskcb');
      } else if (phase == 1) {
        final cur = JluParser.semesters((data['semTxt'] as String?) ?? '');
        if (cur.isNotEmpty) _cur = cur.first;
        _semester = _cur?.id ?? (_sems.isNotEmpty ? _sems.first.id : '');
        if (_cur != null && !_sems.any((s) => s.id == _cur!.id)) {
          _sems.insert(0, _cur!);
        }
        _snapshot = AcademicSnapshot(data);
        _phase = 2;
        _go('studentWdksapApp', 'wdksap');
      } else if (phase == 2) {
        final current = _sems.firstWhere(
          (s) => s.id == _semester,
          orElse: () => _sems.first,
        );
        final target = app!;
        // The verified snapshot can itself establish a new owner.
        target.removeListener(_accountChanged);
        final failed = _snapshot!.apply(
          target,
          _grades,
          _sems,
          current,
          data,
          sameSession: true,
          gradesReadAt: _gradesReadAt,
          gradeOwner: _gradeOwner,
        );
        _courseCount =
            target.savedSchedules[_semester]
                ?.map((e) => e.courseName)
                .toSet()
                .length ??
            0;
        _examCount = target.savedExams[_semester]?.length ?? 0;
        _persistSession(target, target.sessionGeneration);
        lastSummary = SyncSummary(
          gradeCount: _grades.length,
          courseCount: _courseCount,
          examCount: _examCount,
          failedCategories: failed,
        );
        _finish(failed.isEmpty ? SyncResult.success : SyncResult.partial);
      }
    } catch (_) {
      _finish(SyncResult.failed);
    }
  }

  bool _isLoginUrl(String url) {
    final uri = Uri.tryParse(url.toLowerCase());
    if (uri == null) return false;
    return uri.host == 'cas.jlu.edu.cn' ||
        (uri.host == 'vpn.jlu.edu.cn' &&
            (uri.path.isEmpty || uri.path == '/')) ||
        RegExp(r'/(login|signin)(?:[/?#]|$)').hasMatch(uri.path) ||
        uri.path.contains('cas.jlu.edu.cn');
  }

  bool _isLoginResponse(String text, String? url) {
    final lowerUrl = (url ?? '').toLowerCase();
    final lower = text.toLowerCase();
    return lowerUrl.contains('cas.jlu.edu.cn') ||
        lowerUrl.contains('/login') ||
        (lower.contains('<html') && lower.contains('password')) ||
        lower.contains('密码登录') ||
        lower.contains('统一身份认证');
  }

  Future<void> _restoreSession(int run) async {
    try {
      final raw = await SessionStore.readCookies();
      if (raw == null) return;
      final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      final cm = WebViewCookieManager();
      final live = <Uri, Set<String>>{};
      for (final c in list) {
        final name = (c['name'] as String?) ?? '';
        final value = (c['value'] as String?) ?? '';
        if (name.isEmpty || value.isEmpty) continue;
        final domain = c['domain'] as String? ?? 'vpn.jlu.edu.cn';
        final path = c['path'] as String? ?? '/';
        final uri = Uri.https(domain.replaceFirst(RegExp(r'^\.'), ''), path);
        final names = live[uri] ??= (await cm.getCookies(domain: uri))
            .map((cookie) => cookie.name)
            .toSet();
        if (!_fetching || _run != run) return;
        if (names.contains(name)) continue;
        await cm.setCookie(
          WebViewCookie(name: name, value: value, domain: domain, path: path),
        );
      }
    } catch (_) {}
  }

  Future<void> _persistSession(AppController target, int generation) async {
    try {
      final cm = WebViewCookieManager();
      final cookies = <WebViewCookie>[];
      for (final host in [
        'vpn.jlu.edu.cn',
        'iedu.jlu.edu.cn',
        'cas.jlu.edu.cn',
      ]) {
        cookies.addAll(await cm.getCookies(domain: Uri.https(host)));
      }
      if (cookies.isEmpty) return;
      final list = cookies
          .map(
            (c) => {
              'name': c.name,
              'value': c.value,
              'domain': c.domain,
              'path': c.path,
            },
          )
          .toList();
      if (target.sessionGeneration != generation) return;
      await SessionStore.writeCookies(jsonEncode(list));
    } catch (_) {}
  }
}
