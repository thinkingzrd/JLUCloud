import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jlu_cloud/data/app_controller.dart';
import 'package:jlu_cloud/data/data_source.dart';
import 'package:jlu_cloud/models/models.dart';
import 'package:jlu_cloud/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'an account without grades retains its logout action on restart',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final account = AppController(DemoDataSource());
      addTearDown(account.dispose);
      const term = Semester('term', '测试学期');
      account.applyAllRealData(grades: [], allSemesters: [term], current: term);
      expect(account.hasRealData, isTrue);
      await tester.pumpAndSettle();
      final restored = AppController(DemoDataSource());
      addTearDown(restored.dispose);
      await restored.init();
      expect(restored.currentSemester?.id, term.id);
      await tester.pumpWidget(
        MaterialApp(home: SettingsScreen(controller: restored)),
      );
      expect(find.text('退出登录'), findsOneWidget);
      restored.clearRealData();
      expect(restored.hasRealData, isFalse);
    },
  );
}
