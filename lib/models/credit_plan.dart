import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'models.dart';

class CreditPlan {
  const CreditPlan(
    this.name,
    this.earned,
    this.requiredCredits,
    this.goalKey, {
    this.groups = const [],
    this.token,
    this.ownerKey,
    this.currentTerm,
    this.loadingGroups = false,
    this.groupsFailed = false,
    this.sessionExpired = false,
  });

  final String name;
  final double? earned;
  final double? requiredCredits;
  final String? goalKey;
  final List<CreditGroup> groups;
  final String? token;
  final String? ownerKey;
  final String? currentTerm;
  final bool loadingGroups;
  final bool groupsFailed;
  final bool sessionExpired;

  static List<CreditPlan> fromMessage(String message) {
    Object? rows;
    try {
      rows = jsonDecode(message);
    } on FormatException {
      return [];
    }
    if (rows is! List) return [];
    return [
      for (final row in rows.whereType<Map>())
        CreditPlan(
          _text(row['name']) ?? '培养方案',
          _credits(row['earned']),
          _credits(row['required']),
          _goalKey(_text(row['account']), _text(row['planId'])),
          groups: CreditGroup.parseList(row['groups']),
          token: _text(row['token']),
          ownerKey: accountKey(row['account']),
          currentTerm: _text(row['currentTerm']),
          loadingGroups: row['groupState'] == 'loading',
          groupsFailed: row['groupState'] == 'error',
          sessionExpired: row['sessionExpired'] == true,
        ),
    ];
  }

  static String? _text(Object? raw) =>
      raw is String && raw.trim().isNotEmpty ? raw.trim() : null;

  static String? accountKey(Object? raw) {
    final id = raw?.toString().trim();
    return id == null || id.isEmpty
        ? null
        : sha256.convert(utf8.encode(id)).toString();
  }

  static String? _goalKey(String? account, String? planId) {
    if (account == null || planId == null) return null;
    final digest = sha256.convert(utf8.encode(jsonEncode([account, planId])));
    return 'jlu_credit_goal_v1_$digest';
  }

  static double? _credits(Object? raw) {
    final value = double.tryParse(raw?.toString() ?? '');
    return value != null && value.isFinite && value >= 0 ? value : null;
  }

  String gapLabel(double? target) {
    final completed = earned;
    if (completed == null || target == null) return '数据不完整';
    final gap = target - completed;
    return gap > 1e-9 ? '还差 ${format(gap)} 学分' : '已达标';
  }

  static String format(double n) => n
      .toStringAsFixed(6)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

class CreditGroup {
  const CreditGroup(
    this.id,
    this.name,
    this.earned,
    this.requiredCredits,
    this.children,
    this.courses,
    this.courseState, [
    this.termErrors = const {},
    this.retryTerm,
  ]);
  final String id;
  final String name;
  final double? earned;
  final double? requiredCredits;
  final List<CreditGroup> children;
  final List<PlanCourse> courses;
  final String courseState;
  final Map<String, String> termErrors;
  final String? retryTerm;

  String get progress {
    if (earned == null || requiredCredits == null) return '学分数据不完整';
    final gap = requiredCredits! - earned!;
    return gap > 0 ? '还差 ${CreditPlan.format(gap)} 学分' : '学分已达标';
  }

  Iterable<CreditGroup> get _subtree sync* {
    yield this;
    for (final child in children) {
      yield* child._subtree;
    }
  }

  String activeCreditLabel(PlanCourseStatus Function(PlanCourse) statusOf) {
    final groups = _subtree.toList();
    final courses = PlanCourse.distinctCourses(groups.expand((g) => g.courses));
    var pending = groups.any((g) => g.courseState != 'ready');
    var missingCredits = false;
    var credits = 0.0;
    for (final course in courses) {
      final status = statusOf(course);
      if (status == PlanCourseStatus.unknown) pending = true;
      if (status.progress != CourseProgress.active) continue;
      final amount = course.credits;
      if (amount == null) {
        missingCredits = true;
      } else {
        credits += amount;
      }
    }
    if (credits == 0 && (pending || missingCredits)) return '正在修读学分待核对';
    final amount = CreditPlan.format(credits);
    final total = missingCredits ? '至少 $amount' : amount;
    return '正在修读 $total 学分${pending ? '（待核对）' : ''}';
  }

  static List<CreditGroup> parseList(Object? rows) {
    if (rows is! List) return [];
    return [
      for (final g in rows.whereType<Map>())
        if (CreditPlan._text(g['name']) case final String name)
          CreditGroup(
            g['id']?.toString() ?? '',
            name,
            CreditPlan._credits(g['earned']),
            CreditPlan._credits(g['required']),
            parseList(g['children']),
            [
              if (g['courses'] is List)
                for (final c in (g['courses'] as List).whereType<Map>())
                  if (CreditPlan._text(c['name']) != null)
                    PlanCourse.fromMap(c),
            ],
            g['courseState']?.toString() ?? 'idle',
            {
              if (g['termErrors'] is Map)
                for (final e in (g['termErrors'] as Map).entries)
                  if (PlanCourse._term.hasMatch(e.key.toString()))
                    e.key.toString(): e.value.toString(),
            },
            CreditPlan._text(g['retryTerm']),
          ),
    ];
  }
}

enum CourseProgress {
  active('修读中'),
  planning('待规划'),
  passed('已通过'),
  reported('已出成绩');

  const CourseProgress(this.label);
  final String label;
}

enum PlanCourseStatus {
  studying(CourseProgress.active, '正在上课'),
  classesEnded(CourseProgress.active, '已结课'),
  awaitingExam(CourseProgress.active, '已结课 · 待考试'),
  examScheduled(CourseProgress.active, '待考试'),
  examToday(CourseProgress.active, '今日有考试安排'),
  takingExam(CourseProgress.active, '考试进行中'),
  examEnded(CourseProgress.active, '考试已结束'),
  awaitingResult(CourseProgress.active, '考试已结束 · 待出成绩'),
  resultPublished(CourseProgress.reported, '成绩已发布'),
  upcoming(CourseProgress.active, '待开课'),
  selected(CourseProgress.active, '已选课'),
  selectable(CourseProgress.planning, '本轮待选'),
  future(CourseProgress.planning, '后续学期待选'),
  failed(CourseProgress.planning, '曾未通过'),
  previouslySelected(CourseProgress.planning, '往期已选 · 结果待确认'),
  pendingTerm(CourseProgress.planning, '待选 · 学期待确认'),
  missed(CourseProgress.planning, '仅见往期开课记录'),
  unread(CourseProgress.planning, '开课待定'),
  unknown(CourseProgress.planning, '修读状态待确认'),
  passed(CourseProgress.passed, '已通过');

  const PlanCourseStatus(this.progress, this.label);
  final CourseProgress progress;
  final String label;
}

class PlanCourse {
  PlanCourse.fromMap(Map row)
    : code = row['code']?.toString() ?? '',
      name = row['name'].toString(),
      uniqueName = row['uniqueName'] == true,
      credits = CreditPlan._credits(row['credits']),
      statuses = {
        if (row['statuses'] is List)
          ...(row['statuses'] as List).map((x) => x.toString()),
      },
      terms = {
        if (row['terms'] is Map)
          for (final e in (row['terms'] as Map).entries)
            if (_term.hasMatch(e.key.toString()))
              e.key.toString(): e.value.toString(),
      } {
    final term = row['timetableTerm']?.toString();
    if (term != null &&
        _term.hasMatch(term) &&
        statuses.contains('4') &&
        !statuses.contains('1') &&
        !terms.containsValue('4') &&
        !terms.containsKey(term)) {
      terms[term] = '4';
      timetableTerm = term;
    }
  }
  // Merge duplicate course codes within the caller’s list or module summary.
  static List<PlanCourse> distinctCourses(Iterable<PlanCourse> courses) {
    final result = <Object, PlanCourse>{};
    for (final course in courses) {
      final key = course.code.isEmpty ? course : course.code;
      final previous = result[key];
      result[key] = previous == null
          ? course
          : PlanCourse._combine(previous, course);
    }
    return result.values.toList();
  }

  PlanCourse._combine(PlanCourse a, PlanCourse b)
    : code = a.code,
      name = a.name,
      credits = a.credits ?? b.credits,
      uniqueName = a.uniqueName && b.uniqueName,
      statuses = {...a.statuses, ...b.statuses},
      terms = {...a.terms} {
    // Reconcile official rows before adding timetable evidence from either group.
    if (a.timetableTerm != null) terms.remove(a.timetableTerm);
    const priority = {'3': 0, '4': 1, '0': 2, '1': 3};
    for (final entry in b.terms.entries) {
      if (entry.key == b.timetableTerm) continue;
      if (!terms.containsKey(entry.key) ||
          (priority[entry.value] ?? -1) > (priority[terms[entry.key]] ?? -1)) {
        terms[entry.key] = entry.value;
      }
    }
    final inferred = {a.timetableTerm, b.timetableTerm}..remove(null);
    if (inferred.length == 1 &&
        !statuses.contains('1') &&
        !terms.containsValue('4') &&
        !terms.containsKey(inferred.single)) {
      timetableTerm = inferred.single;
      terms[timetableTerm!] = '4';
    }
  }

  String? timetableTerm;
  static final _term = RegExp(r'^\d{4}-\d{4}-[1-9]$');
  final String code;
  final String name;
  final double? credits;
  final bool uniqueName;
  final Set<String> statuses;
  // A school's enrollment/opportunity record, keyed by its academic term.
  final Map<String, String> terms;

  PlanCourseStatus status(
    String? current, {
    ({DateTime first, DateTime last})? dates,
    DateTime? now,
    List<Exam> exams = const [],
    bool scheduled = false,
    bool publishedGrade = false,
    DateTime? gradesReadAt,
  }) {
    if (statuses.contains('1')) return PlanCourseStatus.passed;
    if (current != null && _term.hasMatch(current)) {
      if (publishedGrade) return PlanCourseStatus.resultPublished;
      if (terms[current] == '4' ||
          scheduled ||
          dates != null ||
          exams.any((exam) => exam.hasPublishedDate)) {
        final time = now ?? DateTime.now();
        final today = DateTime(time.year, time.month, time.day);
        final classesEnded =
            dates != null &&
            (dates.last.hour != 0 || dates.last.minute != 0
                ? !time.isBefore(dates.last)
                : today.isAfter(dates.last));
        final known = exams.where((exam) => exam.hasPublishedDate);
        bool isFuture(Exam exam) => time.isBefore(
          exam.startsAt ??
              DateTime(exam.date.year, exam.date.month, exam.date.day),
        );
        if (known.any(
          (e) =>
              clockTimesOn(e.date, e.time).length >= 2 && e.inProgressAt(time),
        )) {
          return PlanCourseStatus.takingExam;
        }
        if (known.any((e) => !isFuture(e) && time.isBefore(e.endsAt))) {
          return PlanCourseStatus.examToday;
        }
        if (known.any(isFuture) && (classesEnded || dates == null)) {
          return classesEnded
              ? PlanCourseStatus.awaitingExam
              : PlanCourseStatus.examScheduled;
        }
        if (exams.isNotEmpty &&
            exams.every(
              (e) => e.hasPublishedDate && !time.isBefore(e.endsAt),
            ) &&
            (classesEnded || dates == null)) {
          final checkedAfterExams =
              gradesReadAt != null &&
              exams.every((e) => !gradesReadAt.isBefore(e.endsAt));
          return checkedAfterExams
              ? PlanCourseStatus.awaitingResult
              : PlanCourseStatus.examEnded;
        }
        if (classesEnded) return PlanCourseStatus.classesEnded;
        if (dates == null) return PlanCourseStatus.selected;
        if (today.isBefore(dates.first)) return PlanCourseStatus.upcoming;
        return PlanCourseStatus.studying;
      }
      bool has(String state, {required bool future}) => terms.entries.any(
        (e) =>
            e.value == state &&
            (future
                ? e.key.compareTo(current) > 0
                : e.key.compareTo(current) < 0),
      );
      if (has('4', future: true)) return PlanCourseStatus.upcoming;
      if (statuses.contains('0')) return PlanCourseStatus.failed;
      if (has('4', future: false)) return PlanCourseStatus.previouslySelected;
      if (terms[current] == '3') return PlanCourseStatus.selectable;
      if (has('3', future: true)) return PlanCourseStatus.future;
      if (!statuses.contains('4') && has('3', future: false)) {
        return PlanCourseStatus.missed;
      }
    }
    if (statuses.contains('0')) return PlanCourseStatus.failed;
    if (statuses.contains('4')) return PlanCourseStatus.selected;
    if (statuses.contains('3')) return PlanCourseStatus.pendingTerm;
    if (statuses.contains('2')) return PlanCourseStatus.unread;
    return PlanCourseStatus.unknown;
  }

  String get termSummary {
    final keys = terms.keys.toList()..sort((a, b) => b.compareTo(a));
    const labels = {'0': '未通过', '1': '通过', '3': '待选', '4': '已选'};
    return [
      if (statuses.contains('4') && !terms.containsValue('4')) '有选课记录（学期待确认）',
      if (statuses.contains('0') && !terms.containsValue('0')) '有未通过记录',
      for (final key in keys)
        if (labels.containsKey(terms[key]))
          '$key ${labels[terms[key]]}${key == timetableTerm ? '（课表核对）' : ''}',
    ].join(' · ');
  }
}
