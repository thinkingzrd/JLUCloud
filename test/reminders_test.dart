import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jlu_cloud/data/app_controller.dart';
import 'package:jlu_cloud/data/data_source.dart';
import 'package:jlu_cloud/models/models.dart';
import 'package:jlu_cloud/services/reminders.dart';
import 'package:jlu_cloud/services/update_status.dart';
import 'package:jlu_cloud/services/app_update_service.dart';
import 'package:jlu_cloud/screens/home_screen.dart';

void main() {
  final now = DateTime(2026, 10, 12, 10);
  late AppController c;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    c = AppController(DemoDataSource())
      ..loading = false
      ..lastRefreshTime = DateTime(2026, 10, 11, 10);
    c.customStarts['active'] = '2026-10-12';
    c.currentSemester = const Semester('old', '旧学期');
    c.setSemesterSchedule('active', [
      const ScheduleItem(
        courseName: '课程A',
        teacher: '老师',
        location: '楼 楼-101',
        weekday: 2,
        startSection: 3,
        endSection: 4,
        weeks: '1-2周',
      ),
      const ScheduleItem(
        courseName: '已过课程',
        teacher: '老师',
        location: '教室',
        weekday: 1,
        startSection: 1,
        endSection: 2,
        weeks: '1周',
      ),
    ]);
    c.setSemesterExams('active', [
      Exam(
        courseName: '考试A',
        date: DateTime(2026, 10, 13),
        time: '08:00-10:00',
        location: '201',
        seat: '12',
      ),
    ]);
  });
  tearDown(() => c.dispose());
  test('all categories default off and days accept the full 1 to 14 range', () {
    expect(buildReminders(c, ReminderSettings(), now), isEmpty);
    expect(ReminderSettings.fromJson({'staleDays': 14}).staleDays, 14);
    expect(ReminderSettings.fromJson({'staleDays': 0}).staleDays, 1);
  });
  test('saved active semester reminders survive viewing another semester; past starts and empty tomorrow days are skipped', () {
    final s = ReminderSettings()
      ..classes = true
      ..exams = true
      ..tomorrow = true;
    final events = buildReminders(c, s, now, horizonDays: 8);
    final firstClass = events.firstWhere((e) => e['kind'] == 'class');
    expect(
      firstClass['at'],
      DateTime(2026, 10, 13, 9, 45).millisecondsSinceEpoch,
    );
    expect(firstClass['body'], contains('楼-101'));
    expect(events.where((e) => e['kind'] == 'class').length, 1);
    expect(
      events.firstWhere((e) => e['kind'] == 'exam')['at'],
      DateTime(2026, 10, 13, 7).millisecondsSinceEpoch,
    );
    expect(
      events.firstWhere((e) => e['kind'] == 'tomorrow')['at'],
      DateTime(2026, 10, 12, 20).millisecondsSinceEpoch,
    );
    expect(events.where((e) => e['kind'] == 'tomorrow').length, 1);
    expect(events.map((e) => e['key']).toSet().length, events.length);
  });
  test('stale reminder waits for threshold and retains one delivery key until successful refresh', () {
    final s = ReminderSettings()..stale = true;
    final first = buildReminders(c, s, now).single;
    expect(first['at'], DateTime(2026, 10, 18, 20).millisecondsSinceEpoch);
    expect(
      buildReminders(c, s, DateTime(2026, 10, 20, 10)).single['key'],
      first['key'],
    );
    c.lastRefreshTime = now;
    expect(buildReminders(c, s, now).single['key'], isNot(first['key']));
    c.lastRefreshTime = null;
    expect(buildReminders(c, s, now), isEmpty);
  });
  test('new versions create a stable key; failed checks do not schedule update alerts', () async {
    final status = UpdateStatus(
      checker: () async => const AppRelease(
        versionName: '9.0',
        versionCode: 999,
        apkUrl: '',
        sha256: '',
        notes: '',
        size: 0,
      ),
    );
    await status.check();
    final s = ReminderSettings()..updates = true;
    expect(
      buildReminders(c, s, now, status: status).single['key'],
      'update|999',
    );
    status.state = UpdateState.failed;
    status.release = null;
    expect(buildReminders(c, s, now, status: status), isEmpty);
    status.dispose();
  });
  testWidgets(
    'refresh text remains inside a growing button at large text size',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semester = c.currentSemester!;
      c.applyAllRealData(grades: [], allSemesters: [semester], current: semester);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: Scaffold(body: HomeScreen(controller: c)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final label = find.text('刷新数据');
      final button = find.ancestor(
        of: label,
        matching: find.byType(FilledButton),
      );
      expect(
        tester.getRect(button).contains(tester.getRect(label).topLeft),
        isTrue,
      );
      expect(
        tester.getRect(button).contains(tester.getRect(label).bottomRight),
        isTrue,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
