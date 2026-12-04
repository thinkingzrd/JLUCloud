import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jlu_cloud/data/app_controller.dart';
import 'package:jlu_cloud/data/data_source.dart';
import 'package:jlu_cloud/data/sync_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'login_screen_test.dart' show FakeWebViewPlatform;

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late FakeWebViewPlatform platform;
  setUpAll(() {
    platform = FakeWebViewPlatform();
    WebViewPlatform.instance = platform;
    SyncEngine.instance.setup();
  });
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      secureStorage,
      (_) async => null,
    );
  });
  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      secureStorage,
      null,
    );
  });

  for (final base in [
    'https://iedu.jlu.edu.cn',
    'https://vpn.jlu.edu.cn/https/actualProxy',
  ]) {
    test('background refresh reuses confirmed route: $base', () async {
      SharedPreferences.setMockInitialValues({'jlu_login_base': base});
      platform.controllers.last.requests.clear();
      platform.controllers.last.scripts.clear();
      final app = AppController(DemoDataSource());
      final result = SyncEngine.instance.refresh(app);
      // Flush async setup and mocked secure-storage/preferences reads.
      for (
        var i = 0;
        i < 30 && platform.controllers.last.requests.isEmpty;
        i++
      ) {
        await Future<void>.delayed(Duration.zero);
      }
      final controller = platform.controllers.last;
      expect(
        controller.requests.single.uri.toString(),
        startsWith('$base/jwapp/'),
      );
      controller.delegate.finished!(controller.requests.single.uri.toString());
      final script = controller.scripts.last;
      expect(
        script.contains('?vpn-12-o2-iedu.jlu.edu.cn'),
        base.contains('vpn.jlu.edu.cn'),
      );
      final run = int.parse(RegExp(r'run = (\d+)').firstMatch(script)![1]!);
      controller.message('{"t":"expired","run":${run - 1}}');
      expect(app.syncing, isTrue);
      controller.message('{"t":"expired","run":$run}');
      expect(await result, SyncResult.sessionExpired);
      expect(app.syncing, isFalse);
      app.dispose();
    });
  }
}
