import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import 'package:jlu_cloud/data/app_controller.dart';
import 'package:jlu_cloud/data/academic_snapshot.dart';
import 'package:jlu_cloud/data/data_source.dart';
import 'package:jlu_cloud/data/sync_engine.dart';
import 'package:jlu_cloud/models/models.dart';
import 'package:jlu_cloud/models/credit_plan.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'login_screen_test.dart' show FakeWebViewPlatform;

const term = Semester('2026-2027-1', '当前学期');
final key = CreditPlan.accountKey('sample-A');
String pack(String module, List rows) => jsonEncode({
  'datas': {
    module: {'rows': rows},
  },
});
Map ok(String module, List rows) => {'s': 200, 't': pack(module, rows)};
ScheduleItem slot(String weeks, {int day = 1}) => ScheduleItem(
  courseName: '样课',
  courseCode: 'C1',
  teacher: '',
  location: '',
  weekday: day,
  startSection: 1,
  endSection: 2,
  weeks: weeks,
);
AppController appWith({
  List<ScheduleItem> slots = const [],
  List<Exam> exams = const [],
  int? week,
  Map<int, String>? times,
}) {
  final a = AppController(DemoDataSource());
  a.applyAllRealData(
    current: term,
    allSemesters: [term],
    grades: [],
    name: '样本姓名',
    ownerKey: key,
    officialWeek: week,
    times: times,
    scheduleBySemester: {term.id: slots},
    examsBySemester: {term.id: exams},
  );
  return a;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final plat = FakeWebViewPlatform();
  final engine = SyncEngine.instance;
  setUpAll(() {
    WebViewPlatform.instance = plat;
    engine.setup();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (_) async => null,
    );
  });
  test('单双周课只计入实际开课周', () {
    final a = appWith(slots: [slot('1-7周(单)')]);
    expect(a.inWeek(a.schedule.first, 2), false);
    expect(a.totalSemesterClasses, 4);
  });
  test('按每一小节的结束时刻计算进度', () {
    final a = appWith(
      slots: [slot('1')],
      times: {1: '08:00-08:45', 2: '08:55-09:40'},
    );
    final day = DateTime.parse(a.semesterStart(term.id)!);
    expect(a.completedAt(day), (classes: 0, sections: 0));
    expect(a.completedAt(day.add(const Duration(hours: 8, minutes: 45))), (
      classes: 0,
      sections: 1,
    ));
    expect(a.completedAt(day.add(const Duration(hours: 9, minutes: 40))), (
      classes: 1,
      sections: 2,
    ));
  });
  test('两个同名账号分别保存课程备注', () async {
    final a = appWith();
    await a.setCourseMemo('样课', const CourseMemo(text: '甲的复习重点'));
    await a.logout();
    a.applyAllRealData(
      current: term,
      allSemesters: [term],
      grades: [],
      name: '样本姓名',
      ownerKey: CreditPlan.accountKey('sample-B'),
    );
    expect(a.noteFor('样课'), isEmpty);
    a.applyAllRealData(
      current: term,
      allSemesters: [term],
      grades: [],
      name: '改名',
      ownerKey: key,
    );
    expect(a.noteFor('样课'), '甲的复习重点');
  });
  test('当前学期考试读取失败时保留缓存并暂停推断', () {
    final ex = Exam(
      courseCode: 'C1',
      courseName: '样课',
      date: DateTime(2026, 11, 5),
      time: '10:00-12:00',
      seat: '',
      location: '',
    );
    final a = appWith(exams: [ex]);
    final now = DateTime(2026, 11, 9);
    final snap = AcademicSnapshot({
      'pageOwner': 'sample-A',
      'schMap': {term.id: ok('cxxszhxqkb', [])},
    });
    final missing = snap.apply(
      a,
      [],
      [term],
      term,
      {
        'exMap': {
          term.id: {'s': 0},
        },
      },
      gradeOwner: 'sample-A',
      sameSession: true,
      gradesReadAt: now,
    );
    expect(missing, contains('考试'));
    final c = PlanCourse.fromMap({
      'code': 'C1',
      'name': '样课',
      'statuses': ['4'],
      'terms': {term.id: '4'},
    });
    expect(a.exams, [ex]);
    expect(a.examsAreStale(term.id), isTrue);
    expect(a.planCourseStatus(c, term.id, now, ownerKey: key).label, '已选课');
  });
  for (final loggingOut in [true, false]) {
    test(loggingOut ? '退出后忽略迟到的教务响应' : '跨学期刷新保留未出分的历史学期', () async {
      plat.controllers.last.requests.clear();
      plat.controllers.last.scripts.clear();
      final a = appWith(slots: [slot('1-7周(单)')]);
      final result = engine.refresh(a);
      final web = plat.controllers.last;
      for (int i = 0; i < 80 && web.requests.isEmpty; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      web.delegate.finished!(web.requests.single.uri.toString());
      final run = int.parse(
        RegExp(r'run = (\d+)').firstMatch(web.scripts.last)![1]!,
      );
      void send(int phase, Map data) => web.message(
        jsonEncode({
          'run': run,
          'phase': phase,
          't': 'sync',
          'pageOwner': 'sample-A',
          ...data,
        }),
      );
      final current = loggingOut ? term.id : '2026-2027-2';
      send(0, {'status': 200, 'txt': pack('xscjcx', [])});
      send(1, {
        'semTxt': pack('dqxnxq', [
          {'DM': current},
        ]),
        'schMap': {current: ok('cxxszhxqkb', [])},
        'jcTxt': pack('jc', [
          {'DM': '1', 'KSSJ': '08:00', 'JSSJ': '08:45'},
        ]),
        'zcTxt': pack('dqzc', [
          {'ZC': 1},
        ]),
        'stTxt': pack('cxxsjbxx', [
          {'XH': 'sample-A', 'XM': '样本姓名'},
        ]),
      });
      if (loggingOut) {
        await a.logout();
        expect(a.hasRealData, false);
      }
      send(2, {
        'exMap': {current: ok('cxxsksap', [])},
      });
      expect(
        await result,
        loggingOut ? SyncResult.cancelled : SyncResult.partial,
      );
      if (loggingOut) {
        expect(a.hasRealData, false);
        expect(a.ownsAcademicData(key), false);
        await Future<void>.delayed(Duration.zero);
        expect(
          (await SharedPreferences.getInstance()).getString('jlu_data'),
          isNull,
        );
      } else {
        expect(a.savedSchedules[term.id]!.single.courseName, '样课');
        expect(a.semesters.map((s) => s.id), containsAll([term.id, current]));
      }
    });
  }
}
