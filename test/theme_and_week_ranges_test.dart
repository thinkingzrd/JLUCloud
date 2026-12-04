import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import 'package:jlu_cloud/data/app_controller.dart';
import 'package:jlu_cloud/data/data_source.dart';
import 'package:jlu_cloud/data/sync_engine.dart';
import 'package:jlu_cloud/main.dart';
import 'package:jlu_cloud/models/models.dart';
import 'package:jlu_cloud/screens/settings_screen.dart';

import 'login_screen_test.dart' show FakeWebViewPlatform;

void main() {
  test('overlapping week ranges agree with a set of actual occurrences', () {
    final r = Random(48183);
    final app = AppController(DemoDataSource());
    for (int i = 0; i < 80; i++) {
      final a = 1 + r.nextInt(12),
          b = a + r.nextInt(10),
          extra = 1 + r.nextInt(24),
          parity = r.nextInt(3);
      final want = {
        for (var w = a; w <= b; w++)
          if (parity == 0 || (parity == 1 ? w.isOdd : w.isEven)) w,
        extra,
      };
      final item = ScheduleItem(
        courseName: '周次',
        teacher: '',
        location: '',
        weekday: 1,
        startSection: 1,
        endSection: 2,
        weeks:
            '$a${['-', '至', '～', '—'][r.nextInt(4)]}$b周${['', '(单)', '（双）'][parity]}${[',', '，', '、', '；'][r.nextInt(4)]}$extra',
      );
      expect(
        {
          for (int w = 0; w < 27; w++)
            if (app.inWeek(item, w)) w,
        },
        want,
        reason: item.weeks,
      );
    }
  });
  testWidgets(
    'system brightness, manual override, persistence and return to system',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'jlu_theme_mode': 'unknown-legacy',
      });
      final platform = FakeWebViewPlatform();
      WebViewPlatform.instance = platform;
      SyncEngine.instance.setup();
      final a = AppController(DemoDataSource());
      await a.init();
      final d = tester.binding.platformDispatcher;
      const first = Brightness.light;
      const other = Brightness.dark;
      d.platformBrightnessTestValue = first;
      addTearDown(d.clearPlatformBrightnessTestValue);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(JluApp(controller: a));
      await tester.pumpAndSettle();
      Brightness actual() =>
          Theme.of(tester.element(find.byType(NavigationBar))).brightness;
      expect(actual(), first);
      d.platformBrightnessTestValue = other;
      await tester.pumpAndSettle();
      expect(actual(), other);
      appNavigatorKey.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => SettingsScreen(controller: a)),
      );
      await tester.pumpAndSettle();
      const override = Brightness.dark;
      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      d.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(find.text('设置'))).brightness, override);
      final restarted = AppController(DemoDataSource());
      await restarted.init();
      expect(restarted.themeMode, ThemeMode.dark);
      await tester.tap(find.text('跟随系统'));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.text('设置'))).brightness,
        d.platformBrightness,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
}
