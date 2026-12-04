import 'package:flutter_test/flutter_test.dart';
import 'package:jlu_cloud/models/credit_plan.dart';
import 'package:jlu_cloud/data/app_controller.dart';
import 'package:jlu_cloud/data/data_source.dart';
import 'package:jlu_cloud/models/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('timetable attribution requires confirmed enrollment and yields to explicit terms', () {
    PlanCourse course(String status, Map<String, String> terms) =>
        PlanCourse.fromMap({
          'code': 'C1',
          'name': '软件设计模式',
          'statuses': [status],
          'terms': terms,
          'timetableTerm': '2026-2027-1',
        });
    final inferred = course('4', {});
    expect(inferred.termSummary, '2026-2027-1 已选（课表核对）');
    expect(course('3', {}).terms, isEmpty);
    expect(course('4', {'2026-2027-1': '3'}).timetableTerm, isNull);
    final official = course('4', {'2025-2026-2': '4'});
    for (final ordered in [
      [inferred, official],
      [official, inferred],
    ]) {
      final merged = PlanCourse.distinctCourses(ordered).single;
      expect(merged.timetableTerm, isNull);
      expect(merged.termSummary, '2025-2026-2 已选');
    }
  });

  const current = '2026-2027-1';
  const past = '2025-2026-2';
  const next = '2026-2027-2';
  final now = DateTime(2026, 12, 3);
  PlanCourse course(List<String> states, Map<String, String> terms) =>
      PlanCourse.fromMap({
        'name': '测试课程',
        'code': 'C01',
        'statuses': states,
        'terms': terms,
      });

  testWidgets(
    'timetable uses the official term, course code and actual teaching weeks',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final app = AppController(DemoDataSource());
      addTearDown(app.dispose);
      const actual = Semester(current, '本学期');
      const old = Semester(past, '上学期');
      app.applyAllRealData(
        grades: [],
        allSemesters: [actual, old],
        current: old,
        scheduleBySemester: {
          current: [
            const ScheduleItem(
              courseName: '同名课',
              courseCode: 'C01',
              teacher: '',
              location: '',
              weekday: 1,
              startSection: 1,
              endSection: 2,
              weeks: '1-4周(单)，7周',
            ),
            const ScheduleItem(
              courseName: '旧缓存课程',
              teacher: '',
              location: '',
              weekday: 1,
              startSection: 1,
              endSection: 2,
              weeks: '2-5周(双)',
            ),
          ],
        },
      );
      final dates = app.courseDates(
        current,
        'C01',
        '同名课',
        allowNameMatch: false,
      )!;
      expect(dates.first, DateTime(2026, 9, 7));
      expect(dates.last, DateTime(2026, 10, 19));
      expect(
        app.courseDates(current, 'different', '同名课', allowNameMatch: true),
        isNull,
      );
      expect(
        app.courseDates(current, 'C02', '旧缓存课程', allowNameMatch: false),
        isNull,
      );
      expect(
        app.courseDates(current, 'C02', '旧缓存课程', allowNameMatch: true)?.last,
        DateTime(2026, 9, 28),
      );
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'status follows personal records even without selection history',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final app = AppController(DemoDataSource());
      addTearDown(app.dispose);
      const semester = Semester(current, '本学期');
      final now = DateTime(2026, 12, 3, 15);
      final candidate = PlanCourse.fromMap({
        'code': 'X42',
        'name': '样本甲',
        'uniqueName': true,
        'statuses': ['3'],
        'terms': {current: '3'},
      });
      final renamed = PlanCourse.fromMap({
        'code': 'X42',
        'name': '样本乙',
        'uniqueName': true,
      });
      final unrelated = PlanCourse.fromMap({
        'code': 'OTHER',
        'name': '样本甲',
        'uniqueName': false,
      });
      final slot = ScheduleItem(
        courseCode: 'X42',
        courseName: '样本甲',
        teacher: '',
        location: '',
        weekday: 1,
        startSection: 1,
        endSection: 2,
        weeks: '1-4周',
      );
      Exam exam(int day) => Exam(
        courseCode: 'X42',
        courseName: '样本甲',
        date: DateTime(2026, 12, day),
        time: '09:00-10:30',
        location: '',
        seat: '',
      );
      void snapshot({
        List<Exam> exams = const [],
        List<Grade> grades = const [],
        DateTime? checked,
      }) => app.applyAllRealData(
        grades: grades,
        ownerKey: CreditPlan.accountKey('sample-A'),
        allSemesters: [semester],
        current: semester,
        scheduleBySemester: {
          current: [slot],
        },
        examsBySemester: {current: exams},
        gradesReadAt: checked,
      );
      void expectBoth(PlanCourseStatus status) {
        for (final c in [candidate, renamed]) {
          expect(
            app.planCourseStatus(
              c,
              current,
              now,
              ownerKey: CreditPlan.accountKey('sample-A'),
            ),
            status,
          );
        }
        expect(
          app.planCourseStatus(
            unrelated,
            current,
            now,
            ownerKey: CreditPlan.accountKey('sample-A'),
          ),
          PlanCourseStatus.unknown,
        );
      }

      snapshot();
      expectBoth(PlanCourseStatus.classesEnded);
      snapshot(exams: [exam(7)]);
      expectBoth(PlanCourseStatus.awaitingExam);
      snapshot(exams: [exam(2)], checked: DateTime(2026, 12, 1));
      expectBoth(PlanCourseStatus.examEnded);
      snapshot(exams: [exam(2)], checked: now);
      expectBoth(PlanCourseStatus.awaitingResult);
      final reported = Grade(
        courseCode: 'X42',
        courseName: '样本甲',
        score: 0,
        credit: 2,
        kind: CourseKind.compulsory,
        nature: CourseNature.first,
        semesterId: current,
        semesterLabel: '',
      );
      snapshot(exams: [exam(2)], grades: [reported], checked: now);
      expectBoth(PlanCourseStatus.resultPublished);
      await tester.pumpAndSettle();
    },
  );

  test('dated selection evidence distinguishes past, current and later opportunities', () {
    expect(course(['2'], {}).status(current), PlanCourseStatus.unread);
    expect(course(['3'], {}).status(current), PlanCourseStatus.pendingTerm);
    expect(course(['2'], {past: '3'}).status(current), PlanCourseStatus.missed);
    expect(
      course(['3'], {past: '3', next: '3'}).status(current),
      PlanCourseStatus.future,
    );
    expect(
      course(['3'], {past: '3', current: '3'}).status(current),
      PlanCourseStatus.selectable,
    );
    expect(
      course(['4'], {past: '4'}).status(current),
      PlanCourseStatus.previouslySelected,
    );
    expect(
      course(['4'], {next: '4'}).status(current),
      PlanCourseStatus.upcoming,
    );
    expect(course(['0'], {past: '0'}).status(current), PlanCourseStatus.failed);
    expect(
      course(['1'], {past: '1', next: '3'}).status(current),
      PlanCourseStatus.passed,
    );
    expect(course(['2'], {past: '3'}).status(null), PlanCourseStatus.unread);
  });

  test('exam and grade evidence after classes end, including unknown and multiple exams', () {
    final c = course(['4'], {current: '4'});
    final dates = (first: DateTime(2026, 9), last: DateTime(2026, 11, 27, 15));
    Exam exam(int day, String time, {bool known = true}) => Exam(
      courseName: '测试课程',
      date: DateTime(2026, 12, day),
      time: time,
      location: '',
      seat: '',
      hasPublishedDate: known,
    );
    PlanCourseStatus state(
      List<Exam> exams,
      DateTime instant, {
      bool published = false,
    }) => c.status(
      current,
      dates: dates,
      exams: exams,
      now: instant,
      publishedGrade: published,
      gradesReadAt: instant,
    );
    final morning = exam(3, '08:00-10:00');
    final later = exam(7, '18:00-20:00');
    expect(
      state([morning], DateTime(2026, 12, 3, 8)),
      PlanCourseStatus.takingExam,
    );
    expect(
      state([morning], DateTime(2026, 12, 3, 10)),
      PlanCourseStatus.awaitingResult,
    );
    expect(
      state([morning, later], DateTime(2026, 12, 4)),
      PlanCourseStatus.awaitingExam,
    );
    expect(
      state([exam(3, '')], DateTime(2026, 12, 3, 10)),
      PlanCourseStatus.examToday,
    );
    expect(
      state([exam(3, '', known: false)], DateTime(2026, 12, 4)),
      PlanCourseStatus.classesEnded,
    );
    expect(
      state([], DateTime(2026, 11, 27, 15)),
      PlanCourseStatus.classesEnded,
    );
    expect(
      state([morning], DateTime(2026, 12, 4), published: true),
      PlanCourseStatus.resultPublished,
    );
  });

  test('confirmed current enrollment uses actual scheduled teaching dates', () {
    final c = course(['4'], {current: '4'});
    final dates = (first: DateTime(2026, 11, 2), last: DateTime(2026, 12, 4));
    expect(c.status(current), PlanCourseStatus.selected);
    expect(
      c.status(current, dates: dates, now: now),
      PlanCourseStatus.studying,
    );
    expect(
      c.status(current, dates: dates, now: DateTime(2026, 10)),
      PlanCourseStatus.upcoming,
    );
    expect(
      c.status(current, dates: dates, now: DateTime(2026, 12, 5)),
      PlanCourseStatus.classesEnded,
    );
    expect(
      course(['2'], {past: '3'}).status(current, dates: dates, now: now),
      PlanCourseStatus.studying,
    );
  });

  test(
    'the same code keeps its status and credit requirements in each group',
    () {
      final passed = course(['1'], {past: '1'});
      final waiting = course(['2'], {next: '3'});
      final child = CreditGroup('c', '子模块', 2, 2, [], [passed], 'ready');
      final parent = CreditGroup(
        'p',
        '模块',
        2,
        7.5,
        [child],
        [waiting],
        'ready',
      );
      expect(parent.courses.single.status(current), PlanCourseStatus.future);
      expect(child.courses.single.status(current), PlanCourseStatus.passed);
      expect(parent.progress, '还差 5.5 学分');
      expect(child.progress, '学分已达标');
    },
  );
}
