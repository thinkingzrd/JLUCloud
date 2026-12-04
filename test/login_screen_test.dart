import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jlu_cloud/data/app_controller.dart';
import 'package:jlu_cloud/data/data_source.dart';
import 'package:jlu_cloud/models/models.dart';
import 'package:jlu_cloud/screens/login_screen.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

void main() {
  late FakeWebViewPlatform platform;
  late AppController app;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    platform = FakeWebViewPlatform();
    WebViewPlatform.instance = platform;
    app = AppController(DemoDataSource());
    app.grades = [
      const Grade(
        courseName: '缓存课程',
        score: 90,
        credit: 2,
        kind: CourseKind.compulsory,
        nature: CourseNature.first,
        semesterId: '2026-2027-1',
        semesterLabel: '2026-2027 第1学期',
      ),
    ];
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    app.dispose();
  });

  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.pump();
    }
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LoginScreen(controller: app, forceLogin: true)),
      ),
    );
    await flush(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await flush(tester);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  }

  testWidgets(
    'entry switch loads direct education and preserves cached grades',
    (tester) async {
      await open(tester);
      await tester.tap(find.text('教务直连'));
      await flush(tester);
      expect(
        platform.controllers.last.requests.last.uri.toString(),
        'https://iedu.jlu.edu.cn/',
      );
      expect(app.grades.single.courseName, '缓存课程');
      await tester.tap(find.text('WebVPN'));
      await flush(tester);
      expect(
        platform.controllers.last.requests.last.uri.toString(),
        'https://vpn.jlu.edu.cn/',
      );
      await close(tester);
    },
  );

  testWidgets(
    'diagnostics expose navigation categories but never URL tickets',
    (tester) async {
      await open(tester);
      final controller = platform.controllers.last;
      controller.delegate.finished!(
        'https://cas.jlu.edu.cn/tpass/login?ticket=SECRET-TICKET',
      );
      controller.message('{"t":"authenticationPage"}');
      await flush(tester);
      await tester.tap(find.byTooltip('登录诊断'));
      await flush(tester);
      expect(
        find.textContaining('加载完成：https://cas.jlu.edu.cn · 认证页'),
        findsOneWidget,
      );
      expect(find.textContaining('SECRET-TICKET'), findsNothing);
      expect(
        controller.scripts.any((s) => s.contains("t === '密码登录'")),
        isFalse,
      );
      await tester.tap(find.text('关闭'));
      await flush(tester);
      await close(tester);
    },
  );

  testWidgets('untrusted certificate is cancelled with a safe diagnosis', (
    tester,
  ) async {
    await open(tester);
    final error = FakeSslError('The certificate authority is not trusted.');
    platform.controllers.last.delegate.sslError!(error);
    await flush(tester);
    expect(error.cancelled, isTrue);
    expect(error.proceeded, isFalse);
    expect(find.textContaining('CERT_AUTHORITY_UNTRUSTED'), findsOneWidget);
    expect(app.grades.single.courseName, '缓存课程');
    await close(tester);
  });

  testWidgets(
    'school VPN access restriction keeps authentication visible without fetching',
    (tester) async {
      await open(tester);
      final controller = platform.controllers.last;
      controller.message('{"t":"vpnAccessBlocked"}');
      await flush(tester);
      expect(find.textContaining('学校网页限制 WebVPN 访问'), findsOneWidget);
      expect(controller.scripts.any((s) => s.contains('xscjcx.do')), isFalse);
      expect(app.grades.single.courseName, '缓存课程');
      await close(tester);
    },
  );

  testWidgets('VPN login leaves navigation visible and never fetches grades', (
    tester,
  ) async {
    await open(tester);
    final controller = platform.controllers.last;
    controller.delegate.finished!('https://vpn.jlu.edu.cn/');
    controller.message('{"t":"vpnLoggedIn"}');
    await flush(tester);
    expect(controller.requests, hasLength(1));
    expect(controller.scripts.any((s) => s.contains('xscjcx.do')), isFalse);
    expect(find.text('学校网页'), findsOneWidget);
    expect(find.textContaining('VPN 已登录'), findsOneWidget);
    expect(app.grades.single.courseName, '缓存课程');
    await close(tester);
  });

  testWidgets('education verification begins only on an education URL', (
    tester,
  ) async {
    await open(tester);
    final controller = platform.controllers.last;
    controller.delegate.finished!('https://iedu.jlu.edu.cn/');
    await flush(tester);
    expect(controller.requests.last.uri.host, 'iedu.jlu.edu.cn');
    expect(controller.requests.last.uri.path, contains('/jwapp/sys/cjcx/'));
    expect(find.text('学校网页'), findsOneWidget);
    controller.delegate.finished!(controller.requests.last.uri.toString());
    await flush(tester);
    expect(controller.scripts.last, contains("var SUF='';"));
    controller.message(
      '{"t":"jluData","phase":0,"status":401,"txt":"<html>login</html>"}',
    );
    await flush(tester);
    expect(find.textContaining('HTTP 401'), findsOneWidget);
    expect(app.grades.single.courseName, '缓存课程');
    await close(tester);
  });

  testWidgets(
    'CAS redirect returns to visible authentication instead of fetching',
    (tester) async {
      await open(tester);
      final controller = platform.controllers.last;
      controller.delegate.finished!('https://iedu.jlu.edu.cn/');
      await flush(tester);
      controller.delegate.started!('https://cas.jlu.edu.cn/login');
      controller.delegate.finished!('https://cas.jlu.edu.cn/login');
      await flush(tester);
      expect(find.text('学校网页'), findsOneWidget);
      expect(find.textContaining('请完成教务系统认证'), findsOneWidget);
      expect(controller.scripts.any((s) => s.contains('xscjcx.do')), isFalse);
      await close(tester);
    },
  );

  testWidgets('HTTP 200 HTML is not treated as authenticated data', (
    tester,
  ) async {
    await open(tester);
    final controller = platform.controllers.last;
    controller.delegate.finished!('https://iedu.jlu.edu.cn/');
    await flush(tester);
    controller.message(
      '{"t":"jluData","phase":0,"status":200,"txt":"<!DOCTYPE html><html>login</html>"}',
    );
    await flush(tester);
    expect(find.textContaining('HTML_RESPONSE'), findsOneWidget);
    expect(app.grades.single.courseName, '缓存课程');
    await close(tester);
  });

  testWidgets(
    'valid education data starts synchronization and keeps cached grades',
    (tester) async {
      await open(tester);
      final controller = platform.controllers.last;
      controller.delegate.finished!('https://iedu.jlu.edu.cn/');
      await flush(tester);
      controller.message(
        r'{"t":"jluData","phase":0,"status":200,"txt":"{\"datas\":{\"xscjcx\":{\"rows\":[]}}}"}',
      );
      await flush(tester);
      expect(controller.requests.last.uri.path, contains('/jwapp/sys/wdkb/'));
      expect(find.text('正在登录…'), findsOneWidget);
      expect(app.grades.single.courseName, '缓存课程');
      await close(tester);
    },
  );

  testWidgets('cookie exception is visible and retry preserves cached data', (
    tester,
  ) async {
    platform.cookieError = true;
    await open(tester);
    expect(find.textContaining('清理登录会话失败'), findsOneWidget);
    platform.cookieError = false;
    await tester.tap(find.text('重新尝试'));
    await flush(tester);
    expect(platform.controllers.last.requests, hasLength(1));
    expect(find.text('登录页面未能正常打开'), findsNothing);
    expect(app.grades.single.courseName, '缓存课程');
    await close(tester);
  });

  testWidgets('stalled initialization and missing page callbacks time out', (
    tester,
  ) async {
    platform.cookieHang = true;
    await open(tester);
    await tester.pump(const Duration(seconds: 11));
    await flush(tester);
    expect(find.textContaining('清理登录会话超时'), findsOneWidget);
    platform.cookieHang = false;
    await tester.tap(find.text('重新尝试'));
    await flush(tester);
    await tester.pump(const Duration(seconds: 31));
    await flush(tester);
    expect(find.textContaining('网页加载超过 30 秒'), findsOneWidget);
    await close(tester);
  });

  testWidgets(
    'finished but empty page produces a diagnosis; nonempty page does not',
    (tester) async {
      await open(tester);
      final controller = platform.controllers.last;
      controller.delegate.finished!('https://vpn.jlu.edu.cn/');
      await tester.pump(const Duration(seconds: 9));
      await flush(tester);
      expect(find.text('登录页面未能正常打开'), findsNothing);
      controller.probe = '{"textLength":0,"visible":0}';
      controller.delegate.finished!('https://vpn.jlu.edu.cn/');
      await tester.pump(const Duration(seconds: 9));
      await flush(tester);
      expect(find.textContaining('EMPTY_PAGE'), findsOneWidget);
      await close(tester);
    },
  );

  testWidgets(
    'subresource errors are ignored and main-frame diagnostics redact tokens',
    (tester) async {
      await open(tester);
      final controller = platform.controllers.last;
      controller.delegate.resourceError!(
        const WebResourceError(
          errorCode: -2,
          description: 'net::ERR_NAME_NOT_RESOLVED',
          isForMainFrame: false,
        ),
      );
      await flush(tester);
      expect(find.text('登录页面未能正常打开'), findsNothing);
      controller.delegate.started!(
        'https://cas.jlu.edu.cn/login?ticket=SECRET',
      );
      controller.delegate.resourceError!(
        const WebResourceError(
          errorCode: -11,
          description: 'net::ERR_CERT_AUTHORITY_INVALID https://cas.jlu.edu.cn/login?ticket=SECRET',
          isForMainFrame: true,
        ),
      );
      await flush(tester);
      expect(find.textContaining('ERR_CERT_AUTHORITY_INVALID'), findsOneWidget);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      await tester.tap(find.text('复制诊断信息'));
      await flush(tester);
      expect(copied, contains('https://cas.jlu.edu.cn'));
      expect(copied, isNot(contains('SECRET')));
      expect(copied, isNot(contains('ticket')));
      await close(tester);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    },
  );
}

class FakeWebViewPlatform extends WebViewPlatform {
  final controllers = <FakeController>[];
  bool cookieError = false;
  bool cookieHang = false;
  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) {
    final controller = FakeController(params);
    controllers.add(controller);
    return controller;
  }

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => FakeDelegate(params);
  @override
  PlatformWebViewCookieManager createPlatformCookieManager(
    PlatformWebViewCookieManagerCreationParams params,
  ) => FakeCookies(params, this);
  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => FakeWidget(params);
}

class FakeController extends PlatformWebViewController {
  FakeController(super.params) : super.implementation();
  late FakeDelegate delegate;
  late JavaScriptChannelParams channel;
  final requests = <LoadRequestParams>[];
  final scripts = <String>[];
  String probe = '{"textLength":10,"visible":1}';
  void message(String text) =>
      channel.onMessageReceived(JavaScriptMessage(message: text));
  @override
  Future<void> setOverScrollMode(WebViewOverScrollMode mode) async {}
  @override
  Future<void> setJavaScriptMode(JavaScriptMode mode) async {}
  @override
  Future<void> setBackgroundColor(Color color) async {}
  @override
  Future<void> setUserAgent(String? userAgent) async {}
  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {
    delegate = handler as FakeDelegate;
  }

  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async {
    channel = params;
  }

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    requests.add(params);
  }

  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async {}
  @override
  Future<void> runJavaScript(String script) async {
    scripts.add(script);
  }

  @override
  Future<Object> runJavaScriptReturningResult(String script) async => probe;
}

class FakeDelegate extends PlatformNavigationDelegate {
  FakeDelegate(super.params) : super.implementation();
  PageEventCallback? started;
  PageEventCallback? finished;
  WebResourceErrorCallback? resourceError;
  SslAuthErrorCallback? sslError;
  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback callback,
  ) async {}
  @override
  Future<void> setOnPageStarted(PageEventCallback callback) async {
    started = callback;
  }

  @override
  Future<void> setOnPageFinished(PageEventCallback callback) async {
    finished = callback;
  }

  @override
  Future<void> setOnProgress(ProgressCallback callback) async {}
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback callback) async {
    resourceError = callback;
  }

  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback callback) async {}
  @override
  Future<void> setOnSSlAuthError(SslAuthErrorCallback callback) async {
    sslError = callback;
  }

  @override
  Future<void> setOnUrlChange(UrlChangeCallback callback) async {}
}

class FakeSslError extends PlatformSslAuthError {
  FakeSslError(String description)
    : super(certificate: null, description: description);
  bool cancelled = false;
  bool proceeded = false;
  @override
  Future<void> cancel() async {
    cancelled = true;
  }

  @override
  Future<void> proceed() async {
    proceeded = true;
  }
}

class FakeCookies extends PlatformWebViewCookieManager {
  FakeCookies(super.params, this.platform) : super.implementation();
  final FakeWebViewPlatform platform;
  @override
  Future<bool> clearCookies() async {
    if (platform.cookieError) throw StateError('cookie failure');
    if (platform.cookieHang) return Completer<bool>().future;
    return true;
  }
}

class FakeWidget extends PlatformWebViewWidget {
  FakeWidget(super.params) : super.implementation();
  @override
  Widget build(BuildContext context) => const Center(child: Text('学校网页'));
}
