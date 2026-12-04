import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jlu_cloud/data/app_controller.dart';
import 'package:jlu_cloud/data/academic_snapshot.dart';
import 'package:jlu_cloud/data/data_source.dart';
import 'package:jlu_cloud/data/jlu_parser.dart';
import 'package:jlu_cloud/models/credit_plan.dart';
import 'package:jlu_cloud/models/models.dart';
import 'package:jlu_cloud/screens/credit_plan_screen.dart';
import 'package:jlu_cloud/screens/exams_screen.dart';
import 'package:jlu_cloud/screens/grades_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'login_screen_test.dart' show FakeWebViewPlatform;

const term = Semester('2026-2027-1', '本学期');
String response(String key, List rows) => jsonEncode({
  'datas': {
    key: {'rows': rows},
  },
});
final owner = CreditPlan.accountKey('sample-A');
const id = 'C1', name = '示例课程';
Map<String, dynamic> grade(
  String k,
  String n,
  Object? score, {
  bool repeat = false,
}) => {
  'KCH': k,
  'KCM': n,
  'ZCJ': score,
  'XF': 2,
  'XNXQDM': term.id,
  'CXCKDM_DISPLAY': repeat ? '重修' : '初修',
};
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('切换账号时，部分响应或混入旧账号的学期记录均不覆盖原数据', () {
    final app = AppController(DemoDataSource());
    final oldExams = [
      Exam.fromJson({'n': '旧考试', 'd': 0}),
    ];
    app.applyAllRealData(
      ownerKey: owner,
      grades: [],
      allSemesters: [term],
      current: term,
      examsBySemester: {term.id: oldExams},
    );
    final snapshot = AcademicSnapshot({
      'stTxt': response('cxxsjbxx', [
        {'XH': 'sample-B', 'XM': '乙'},
      ]),
      'schMap': {
        term.id: {'s': 200, 't': response('cxxszhxqkb', [])},
      },
    });
    void refresh(
      List<Map<String, dynamic>>? rows, {
      String gradeOwner = 'sample-B',
      String examOwner = 'sample-B',
    }) {
      snapshot.apply(
        app,
        [],
        [term],
        term,
        {
          'pageOwner': examOwner,
          'exMap': {
            if (rows != null)
              term.id: {'s': 200, 't': response('cxxsksap', rows)},
          },
        },
        sameSession: true,
        gradeOwner: gradeOwner,
      );
    }

    expect(() => refresh(null), throwsFormatException);
    expect(() => refresh([], examOwner: 'sample-A'), throwsFormatException);
    expect(() => refresh([], gradeOwner: 'sample-A'), throwsFormatException);
    expect(
      () => refresh([
        {'KCM': '旧考试', 'XH': 'sample-A'},
      ]),
      throwsFormatException,
    );
    expect(app.ownsAcademicData(owner), isTrue);
    expect(app.exams.single.courseName, '旧考试');
    refresh([]);
    expect(app.ownsAcademicData(CreditPlan.accountKey('sample-B')), isTrue);
    expect(app.exams, isEmpty);
  });

  test('未排定的节次在保存后仍能阻止提前判为结课', () {
    final slot = {
      'KCH': id,
      'KCM': name,
      'SKXQ': 1,
      'KSJC': 1,
      'JSJC': 2,
      'ZCMC': '1-4周',
    };
    final parsed = JluParser.schedule(
      response('cxxszhxqkb', [
        slot,
        {...slot, 'KCH': 'C2'},
        {...slot, 'SKXQ': null},
      ]),
    );
    final restored = parsed
        .map((s) => ScheduleItem.fromJson(s.toJson()))
        .toList();
    expect(restored.length, 2);
    expect(restored.first.hasUnplacedSessions, isTrue);
    expect(restored.last.hasUnplacedSessions, isFalse);
    final app = AppController(DemoDataSource());
    app.applyAllRealData(
      ownerKey: owner,
      grades: [],
      allSemesters: [term],
      current: term,
      scheduleBySemester: {term.id: restored},
    );
    final c = PlanCourse.fromMap({
      'code': id,
      'name': name,
      'statuses': ['2'],
    });
    expect(
      app
          .planCourseStatus(c, term.id, DateTime(2026, 12, 3), ownerKey: owner)
          .label,
      '已选课',
    );
  });

  testWidgets('课程时间与资料不全', (tester) async {
    final app = AppController(DemoDataSource());
    final c = PlanCourse.fromMap({
      'code': id,
      'name': name,
      'statuses': ['4'],
      'terms': {term.id: '4'},
    });
    ScheduleItem slot(String weeks) => ScheduleItem(
      courseName: name,
      courseCode: id,
      teacher: '',
      location: '',
      weekday: 1,
      startSection: 1,
      endSection: 2,
      weeks: weeks,
    );
    String calc(
      List<String> weeks,
      DateTime at, {
      List<Exam> exams = const [],
      DateTime? read,
    }) {
      app.applyAllRealData(
        ownerKey: owner,
        grades: [],
        current: term,
        allSemesters: [term],
        scheduleBySemester: {term.id: weeks.map(slot).toList()},
        examsBySemester: {term.id: exams},
        gradesReadAt: read,
      );
      return app.planCourseStatus(c, term.id, at, ownerKey: owner).label;
    }

    final day = DateTime(2026, 12, 3);
    expect(calc(['1,16'], day), '正在上课');
    expect(calc(['1-4周'], day), '已结课');
    expect(calc([], day), '已选课');
    final incomplete = calc(['1-4周', '待定'], day);
    expect(incomplete, '已选课');
    expect(calc(['待定', '1-4周'], day), '已选课');
    final completed = Exam(
      courseName: name,
      courseCode: id,
      date: DateTime(2026, 11, 30),
      time: '18:00-20:00',
      seat: '',
      location: '',
    );
    expect(
      calc(['1-4周'], day, exams: [completed], read: DateTime(2026, 11, 29)),
      '考试已结束',
    );
    expect(calc(['1-4周'], day, exams: [completed], read: day), '考试已结束 · 待出成绩');
    await tester.pumpAndSettle();
  });
  test('未出分不影响统计，明确零分计入不及格', () {
    final app = AppController(DemoDataSource());

    app.grades = JluParser.grades(
      response('xscjcx', [grade(id, name, 90), grade('C2', '无分数', null)]),
    );
    expect(app.grades.last.hasReportedScore, false);
    expect(app.failedCount, 0);
    expect(app.overall.weightedScore, 90);
    app.grades = [
      ...app.grades,
      ...JluParser.grades(response('xscjcx', [grade('C3', '零分课程', 0)])),
    ];
    expect(app.failedCount, 1);
    expect(app.overall.weightedScore, 45);
  });
  test('同名异代码独立计分，同代码重修取最高分', () {
    final app = AppController(DemoDataSource());
    app.grades = JluParser.grades(
      response('xscjcx', [
        grade('A', '课程同名', 80),
        grade('B', '课程同名', 55),
        grade('B', '课程同名', 70, repeat: true),
      ]),
    );
    expect(app.effectiveGrades.length, 2);
    expect(app.earnedCredits, 4);
    expect(app.failedCount, 0);
  });
  testWidgets('成绩列表保留未出分记录，同时只统计已出分记录', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(750, 1500);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = AppController(DemoDataSource());
    app.applyAllRealData(
      grades: JluParser.grades(
        response('xscjcx', [
          grade('A', '已评分课程', 90),
          grade('B', '等待成绩课程', null),
        ]),
      ),
      allSemesters: [term],
      current: term,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GradesScreen(controller: app)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('待出分'), findsOneWidget);
    expect(find.text('未过'), findsNothing);
    expect(find.textContaining('参与课程 1 门'), findsOneWidget);
  });
  testWidgets('未发布考试日期的考试页', (tester) async {
    final app = AppController(DemoDataSource());
    final exams = JluParser.exams(
      response('cxxsksap', [
        {'KCM': name, 'KCH': id, 'KSSJMS': ''},
      ]),
    );
    app.applyAllRealData(
      grades: [],
      allSemesters: [term],
      current: term,
      examsBySemester: {term.id: exams},
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ExamsScreen(controller: app)),
      ),
    );
    await tester.pump();
    final date = DateTime.now().toIso8601String().split('T').first;
    expect(exams.single.hasPublishedDate, false);
    expect(find.textContaining(date), findsNothing);
    expect(find.text('进行中 1 场'), findsNothing);
    expect(exams.single.startsAt, isNull);
    expect(app.upcomingExams, isEmpty);
    expect(find.text('考试日期待公布'), findsOneWidget);
  });
  testWidgets('不同账号的方案与本地学业快照', (tester) async {
    final platform = FakeWebViewPlatform();
    WebViewPlatform.instance = platform;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 1500);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final a = AppController(DemoDataSource());
    a.applyAllRealData(
      ownerKey: owner,
      name: '样本账号甲',
      allSemesters: [term],
      current: term,
      grades: [
        Grade(
          courseName: name,
          courseCode: id,
          semesterId: term.id,
          semesterLabel: '',
          score: 85,
          credit: 2,
          kind: CourseKind.compulsory,
          nature: CourseNature.first,
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp(home: CreditPlanScreen(controller: a)));
    await tester.pump();
    final web = platform.controllers.single;
    web.delegate.finished!(web.requests.single.uri.toString());
    web.message(
      jsonEncode([
        {
          'account': 'sample-B',
          'name': '乙的方案',
          'planId': 'p',
          'currentTerm': term.id,
          'groups': [
            {
              'id': 'module',
              'name': '课组',
              'courseState': 'ready',
              'courses': [
                {
                  'code': id,
                  'name': name,
                  'uniqueName': true,
                  'statuses': ['2'],
                },
              ],
            },
          ],
        },
      ]),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('课组'));
    await tester.pumpAndSettle();
    expect(find.text('已出成绩 · 1 门'), findsNothing);
    expect(find.text('成绩已发布'), findsNothing);
    expect(find.text('同步教务数据'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
