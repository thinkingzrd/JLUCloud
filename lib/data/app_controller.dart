import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/models.dart';
import '../models/credit_plan.dart';
import '../services/grade_calculator.dart';
import '../services/session_store.dart';
import 'data_source.dart';

/// 全局数据控制器：负责从数据源加载数据，并暴露给各页面。
class AppController extends ChangeNotifier {
  AppController(this._source);

  JluDataSource _source;

  bool loading = true;
  String? error;
  bool syncing = false;
  bool _hasRealData = false;
  bool get hasRealData => _hasRealData;

  List<Semester> semesters = [];
  Semester? currentSemester;
  List<Grade> grades = [];
  String? _ownerKey;
  int _sessionGeneration = 0;
  int get sessionGeneration => _sessionGeneration;
  Set<String> _staleSchedules = {};
  Set<String> _staleExams = {};
  bool scheduleIsStale(String? term) => _staleSchedules.contains(term);
  bool examsAreStale(String? term) => _staleExams.contains(term);
  bool ownsAcademicData(String? key) => key != null && key == _ownerKey;
  String studentName = '';
  final Map<String, List<ScheduleItem>> _scheduleBySemester = {};
  final Map<String, List<Exam>> _examsBySemester = {};
  Map<int, String> sectionTimes = {}; // 第N节 -> "HH:mm-HH:mm"
  Map<String, CourseMemo> courseMemos = {};
  int _weekOverride = 1;
  DateTime? lastRefreshTime;
  DateTime? _gradesReadAt;

  // 每学期第一周的星期一（用户提供），用于计算当前周次
  static const Map<String, String> semesterStartDates = {
    '2024-2025-1': '2024-08-26',
    '2024-2025-2': '2025-02-24',
    '2025-2026-1': '2025-08-25',
    '2025-2026-2': '2026-03-09',
    '2026-2027-1': '2026-09-07',
    '2026-2027-2': '2027-03-01',
  };

  final Map<String, String> _schoolStarts = {};

  String? semesterStart(String term) =>
      customStarts[term] ?? _schoolStarts[term] ?? semesterStartDates[term];

  /// 使用自定义或学校校历推算当前周次。

  int get currentWeek {
    final sem = currentSemester;
    if (sem == null) return _weekOverride;
    final startStr = semesterStart(sem.id);
    if (startStr == null) return _weekOverride;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = DateTime.parse(startStr);
    final startDate = DateTime(start.year, start.month, start.day);
    final diff = today.difference(startDate).inDays;
    final w = (diff / 7).floor() + 1;
    if (w < 1) return 0; // 开学前
    return w > 25 ? 25 : w;
  }

  /// 某节课是否在 [date] 当天实际上课（按本学期首日推算，精确到日）。
  bool occursOn(ScheduleItem it, DateTime date) {
    final sem = currentSemester;
    if (sem == null) return false;
    final startStr = semesterStart(sem.id);
    if (startStr == null) return false;
    final d = DateTime(date.year, date.month, date.day);
    final start = DateTime.parse(startStr);
    final startDate = DateTime(start.year, start.month, start.day);
    if (it.weekday != d.weekday) return false;
    final diff = d.difference(startDate).inDays;
    final week = (diff / 7).floor() + 1;
    if (week < 1) return false;
    if (!inWeek(it, week)) return false;
    final occ = startDate.add(
      Duration(days: (week - 1) * 7 + (it.weekday - 1)),
    );
    return occ == d;
  }

  /// 判断某节课是否在某周内（周次字符串解析）。
  bool inWeek(ScheduleItem it, int week) =>
      _parsedWeeks(it.weeks).contains(week);

  void setSectionTimes(Map<int, String> map) {
    sectionTimes = map;
    notifyListeners();
  }

  void setCurrentWeek(int week) {
    _weekOverride = week;
    notifyListeners();
  }

  void setSyncing(bool v) {
    syncing = v;
    notifyListeners();
  }

  /// 当前学期第一周星期一日期（可被用户自定义覆盖）。
  DateTime? firstWeekDate() {
    final sem = currentSemester;
    if (sem == null) return null;
    final str = semesterStart(sem.id);
    return str == null ? null : DateTime.parse(str);
  }

  /// 设置某学期第一周日期并持久化。
  Future<void> setFirstWeekDate(String semesterId, DateTime date) async {
    customStarts[semesterId] =
        '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('jlu_first_weeks', jsonEncode(customStarts));
    } catch (_) {}
    notifyListeners();
  }

  Map<String, String> customStarts = {};

  Future<void> _loadCustomStarts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('jlu_first_weeks');
      if (raw != null) {
        customStarts = (jsonDecode(raw) as Map<String, dynamic>).map(
          (k, v) => MapEntry(k, v as String),
        );
      }
    } catch (_) {}
  }

  Future<void> _loadThemeMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('jlu_theme_mode');
      themeMode = switch (raw) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
    } catch (_) {}
  }

  Future<void> setThemeMode(ThemeMode m) async {
    themeMode = m;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final name = switch (m) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };
      await prefs.setString('jlu_theme_mode', name);
    } catch (_) {}
  }

  Future<void> _loadShowStats() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      showStats = prefs.getBool('jlu_show_stats') ?? false;
    } catch (_) {}
  }

  Future<void> setShowStats(bool v) async {
    showStats = v;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('jlu_show_stats', v);
    } catch (_) {}
  }

  Set<int> _parsedWeeks(String weeks) {
    final out = <int>{};
    for (final part in weeks.split(RegExp('[,，、;；]'))) {
      final range = RegExp(r'(\d+)(?:\s*[-－—–~～至]\s*(\d+))?').firstMatch(part);
      if (range == null) continue;
      final first = int.tryParse(range[1]!);
      final last = int.tryParse(range[2] ?? range[1]!);
      // An academic year cannot contain more than 53 teaching weeks.
      if (first == null || last == null || first < 1 || last > 53) continue;
      for (var week = first; week <= last; week++) {
        if (part.contains('单') && week.isEven ||
            part.contains('双') && week.isOdd) {
          continue;
        }
        out.add(week);
      }
    }
    return out;
  }

  int get lastTeachingWeek => schedule
      .expand((item) => _parsedWeeks(item.weeks))
      .fold(19, (last, week) => week > last ? week : last);

  /// Match a confirmed enrollment to its first and last scheduled teaching days.
  ({DateTime first, DateTime last})? courseDates(
    String term,
    String code,
    String name, {
    required bool allowNameMatch,
    bool useEndSectionTime = false,
  }) {
    final start = DateTime.tryParse(semesterStart(term) ?? '');
    if (start == null || !hasRealData || scheduleIsStale(term)) return null;
    DateTime? first, last;
    for (final item in _scheduleBySemester[term] ?? const <ScheduleItem>[]) {
      final matches = item.courseCode?.isNotEmpty == true
          ? item.courseCode == code
          : allowNameMatch && item.courseName.trim() == name.trim();
      if (!matches) continue;
      final weeks = _parsedWeeks(item.weeks);
      if (item.hasUnplacedSessions ||
          weeks.isEmpty ||
          RegExp(r'待定|待排|未定').hasMatch(item.weeks)) {
        return null;
      }
      for (final week in weeks) {
        final day = DateTime(
          start.year,
          start.month,
          start.day + (week - 1) * 7 + item.weekday - 1,
        );
        if (first == null || day.isBefore(first)) first = day;
        final times = sectionTimes[item.endSection];
        final endOfClass = useEndSectionTime
            ? clockTimesOn(day, times ?? '').elementAtOrNull(1) ??
                  DateTime(day.year, day.month, day.day, 23, 59, 59, 999, 999)
            : day;
        if (last == null || endOfClass.isAfter(last)) last = endOfClass;
      }
    }
    return first == null || last == null ? null : (first: first, last: last);
  }

  /// Resolve against the student's records for the plan term, regardless of the
  /// semester selected in the timetable or the availability of enrollment history.
  PlanCourseStatus planCourseStatus(
    PlanCourse course,
    String? term,
    DateTime now, {
    required String? ownerKey,
  }) {
    if (!ownsAcademicData(ownerKey) ||
        !hasRealData ||
        term == null ||
        course.statuses.contains('1')) {
      return course.status(term);
    }
    final exams = examsAreStale(term)
        ? const <Exam>[]
        : _examsBySemester[term] ?? const <Exam>[];
    final termGrades = gradesForSemester(term);
    final name = course.name.trim();
    bool conflicting(String? code, String title) =>
        title.trim() == name &&
        code != null &&
        code.isNotEmpty &&
        code != course.code;
    final allowName =
        course.uniqueName &&
        course.code.isNotEmpty &&
        !exams.any((e) => conflicting(e.courseCode, e.courseName)) &&
        !termGrades.any((g) => conflicting(g.courseCode, g.courseName)) &&
        !(_scheduleBySemester[term] ?? const <ScheduleItem>[]).any(
          (s) => conflicting(s.courseCode, s.courseName),
        );
    bool matches(String? code, String title) => code != null && code.isNotEmpty
        ? code == course.code
        : allowName && title.trim() == name;
    final matchedExams = exams
        .where((e) => matches(e.courseCode, e.courseName))
        .toList();
    final published = termGrades.any(
      (g) => g.hasReportedScore && matches(g.courseCode, g.courseName),
    );
    final unresolvedGrade = termGrades.any(
      (g) =>
          (!g.hasReportedScore && matches(g.courseCode, g.courseName)) ||
          (g.courseName.trim() == name &&
              (g.courseCode ?? '').isEmpty &&
              !allowName),
    );
    return course.status(
      term,
      now: now,
      exams: matchedExams,
      scheduled:
          !scheduleIsStale(term) &&
          (_scheduleBySemester[term] ?? const <ScheduleItem>[]).any(
            (s) => matches(s.courseCode, s.courseName),
          ),
      publishedGrade: published,
      gradesReadAt: unresolvedGrade ? null : _gradesReadAt,
      dates: courseDates(
        term,
        course.code,
        name,
        allowNameMatch: allowName,
        useEndSectionTime: true,
      ),
    );
  }

  int get totalSemesterClasses =>
      schedule.fold(0, (n, it) => n + _parsedWeeks(it.weeks).length);
  int get totalSemesterSections =>
      schedule.fold(0, (n, it) => n + _parsedWeeks(it.weeks).length * it.span);

  ({int classes, int sections}) completedAt(DateTime now) {
    final start = firstWeekDate();
    var classes = 0, sections = 0;
    if (start != null) {
      final today = DateTime(now.year, now.month, now.day);
      for (final it in schedule) {
        for (final week in _parsedWeeks(it.weeks)) {
          final day = DateTime(
            start.year,
            start.month,
            start.day + (week - 1) * 7 + it.weekday - 1,
          );
          if (day.isBefore(today)) {
            classes++;
            sections += it.span;
          } else if (day == today) {
            for (
              var section = it.startSection;
              section <= it.endSection;
              section++
            ) {
              final end = clockTimesOn(
                day,
                sectionTimes[section] ?? '',
              ).elementAtOrNull(1);
              if (end != null && !now.isBefore(end)) {
                sections++;
                if (section == it.endSection) classes++;
              }
            }
          }
        }
      }
    }
    return (classes: classes, sections: sections);
  }

  List<ScheduleItem> get schedule =>
      _scheduleBySemester[currentSemester?.id] ?? [];
  List<Exam> get exams => _examsBySemester[currentSemester?.id] ?? [];
  Map<String, List<ScheduleItem>> get savedSchedules =>
      Map.unmodifiable(_scheduleBySemester);
  Map<String, List<Exam>> get savedExams => Map.unmodifiable(_examsBySemester);
  Map<String, List<ScheduleItem>> get scheduleBySemester => _scheduleBySemester;
  Map<String, List<Exam>> get examsBySemester => _examsBySemester;

  int tabIndex = 0;
  ThemeMode themeMode = ThemeMode.system;
  bool showStats = false;

  Future<void> init() async {
    await _loadCustomStarts();
    await _loadThemeMode();
    await _loadShowStats();
    loading = true;
    error = null;
    notifyListeners();
    try {
      if (await _loadPersisted()) {
        loading = false;
        notifyListeners();
        return;
      }
      // 无持久化真实数据时保持空，不加载示例数据（避免未登录显示假数）。
    } catch (e) {
      error = e.toString();
    }
    loading = false;
    notifyListeners();
  }

  /// 切换到新的数据源（如真实远程数据源）并重新加载。
  void setDataSource(JluDataSource source) {
    _source = source;
    init();
  }

  /// 一次性写入全部真实数据（成绩 + 所有学期 + 各学期课表/考试）。
  void applyAllRealData({
    required List<Grade> grades,
    required List<Semester> allSemesters,
    required Semester current,
    Map<String, List<ScheduleItem>>? scheduleBySemester,
    Map<String, List<Exam>>? examsBySemester,
    Map<int, String>? times,
    int? officialWeek,
    String? name,
    String? ownerKey,
    bool sameSession = false,
    Set<String> staleSchedules = const {},
    Set<String> staleExams = const {},
    bool completeRefresh = true,
    DateTime? gradesReadAt,
  }) {
    if (!ownsAcademicData(ownerKey)) sameSession = false;
    if (!sameSession) {
      if (scheduleBySemester == null) _scheduleBySemester.clear();
      if (examsBySemester == null) _examsBySemester.clear();
      if (times == null) sectionTimes = {};
      if (name == null) studentName = '';
    }
    if (_hasRealData && _ownerKey != ownerKey) _sessionGeneration++;
    _staleSchedules = {...staleSchedules};
    _staleExams = {...staleExams};
    _hasRealData = true;
    _ownerKey = ownerKey;
    if (times != null) sectionTimes = times;
    if (!sameSession) {
      _schoolStarts.clear();
      _weekOverride = 1;
      lastRefreshTime = null;
    }
    if (officialWeek != null) {
      _weekOverride = officialWeek;
      if (officialWeek > 0) {
        final now = DateTime.now();
        final monday = DateTime(
          now.year,
          now.month,
          now.day - (now.weekday - 1) - (officialWeek - 1) * 7,
        );
        _schoolStarts[current.id] = monday.toIso8601String().split('T').first;
      }
    }
    if (name != null) studentName = name;
    this.grades = grades;
    semesters = allSemesters;
    final selected = sameSession ? currentSemester?.id : null;
    currentSemester = allSemesters.firstWhere(
      (s) => s.id == selected,
      orElse: () => current,
    );
    if (scheduleBySemester != null) {
      final copy = <String, List<ScheduleItem>>{};
      scheduleBySemester.forEach((k, v) => copy[k] = List.of(v));
      _scheduleBySemester
        ..clear()
        ..addAll(copy);
    }
    if (examsBySemester != null) {
      final copy = <String, List<Exam>>{};
      examsBySemester.forEach((k, v) => copy[k] = List.of(v));
      _examsBySemester
        ..clear()
        ..addAll(copy);
    }
    loading = false;
    error = null;
    _gradesReadAt = gradesReadAt;
    if (completeRefresh) lastRefreshTime = DateTime.now();
    notifyListeners();
    _persistData();
  }

  /// 记录某个学期的真实课表（可能是取数时逐个学期的结果）。
  void setSemesterSchedule(String semesterId, List<ScheduleItem> list) {
    _scheduleBySemester[semesterId] = list;
    notifyListeners();
  }

  String? memoKey(String courseName) =>
      _ownerKey == null || currentSemester == null
      ? null
      : jsonEncode(['memo2', _ownerKey, currentSemester!.id, courseName]);

  CourseMemo memoFor(String courseName) =>
      courseMemos[memoKey(courseName)] ?? const CourseMemo();

  String noteFor(String courseName) => memoFor(courseName).text;

  Future<void> setCourseMemo(
    String courseName,
    CourseMemo memo, {
    String? expectedKey,
  }) async {
    final key = memoKey(courseName);
    if (key == null || (expectedKey != null && expectedKey != key)) return;
    if (memo.isEmpty) {
      courseMemos.remove(key);
    } else {
      courseMemos[key] = memo;
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'jlu_course_memos',
      jsonEncode(courseMemos.map((k, v) => MapEntry(k, v.toJson()))),
    );
  }

  void setSemesterExams(String semesterId, List<Exam> list) {
    _examsBySemester[semesterId] = list;
    notifyListeners();
  }

  void setStudentName(String name) {
    studentName = name;
    notifyListeners();
  }

  /// 把已取到的真实数据存到本地，下次打开直接显示。
  Future<void> _persistData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!_hasRealData) return;
      await prefs.setString(
        'jlu_data',
        jsonEncode({
          'g': grades.map((g) => g.toJson()).toList(),
          'sem': semesters.map((s) => s.toJson()).toList(),
          'cur': currentSemester?.id ?? '',
          'name': studentName,
          'ownerKey': _ownerKey,
          'times': sectionTimes.map((k, v) => MapEntry(k.toString(), v)),
          'week': _weekOverride,
          'schoolStarts': _schoolStarts,
          'staleSchedules': _staleSchedules.toList(),
          'staleExams': _staleExams.toList(),
          'ref': lastRefreshTime?.millisecondsSinceEpoch,
          'gradesReadAt': _gradesReadAt?.millisecondsSinceEpoch,
          'schMap': {
            for (final e in _scheduleBySemester.entries)
              e.key: e.value.map((s) => s.toJson()).toList(),
          },
          'exMap': {
            for (final e in _examsBySemester.entries)
              e.key: e.value.map((s) => s.toJson()).toList(),
          },
        }),
      );
    } catch (_) {}
  }

  Future<bool> _loadPersisted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('jlu_data');
      final memos = prefs.getString('jlu_course_memos');
      if (memos != null) {
        courseMemos = (jsonDecode(memos) as Map<String, dynamic>).map(
          (k, v) => MapEntry(k, CourseMemo.fromJson(v as Map<String, dynamic>)),
        );
      } else {
        final legacy = prefs.getString('jlu_course_notes');
        if (legacy != null) {
          courseMemos = (jsonDecode(legacy) as Map<String, dynamic>).map(
            (k, v) => MapEntry(k, CourseMemo(text: v.toString())),
          );
          await prefs.remove('jlu_course_notes');
          await prefs.setString(
            'jlu_course_memos',
            jsonEncode(courseMemos.map((k, v) => MapEntry(k, v.toJson()))),
          );
        }
      }
      if (raw == null) return false;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      grades = [
        for (final x in (j['g'] as List? ?? []))
          Grade.fromJson(x as Map<String, dynamic>),
      ];
      sectionTimes = {
        for (final e in (j['times'] as Map? ?? {}).entries)
          if (int.tryParse(e.key.toString()) case final int k)
            k: e.value.toString(),
      };
      _schoolStarts
        ..clear()
        ..addAll(Map<String, String>.from(j['schoolStarts'] as Map? ?? {}));
      _weekOverride = (j['week'] as num?)?.toInt() ?? 1;
      _ownerKey = j['ownerKey'] as String?;
      _staleSchedules = Set<String>.from(j['staleSchedules'] ?? []);
      _staleExams = Set<String>.from(j['staleExams'] ?? []);
      studentName = (j['name'] as String?) ?? '';
      final gradeMillis =
          (j.containsKey('gradesReadAt') ? j['gradesReadAt'] : j['ref'])
              as num?;
      _gradesReadAt = j['g'] is List && gradeMillis != null
          ? DateTime.fromMillisecondsSinceEpoch(gradeMillis.toInt())
          : null;
      final refreshMillis = (j['ref'] as num?)?.toInt();
      lastRefreshTime = refreshMillis == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(refreshMillis);
      semesters = [
        for (final x in (j['sem'] as List? ?? []))
          Semester.fromJson(x as Map<String, dynamic>),
      ];
      final schMap = (j['schMap'] as Map<String, dynamic>?) ?? {};
      schMap.forEach((key, value) {
        _scheduleBySemester[key] = [
          for (final x in (value as List))
            ScheduleItem.fromJson(x as Map<String, dynamic>),
        ];
      });
      final exMap = (j['exMap'] as Map<String, dynamic>?) ?? {};
      exMap.forEach((key, value) {
        _examsBySemester[key] = [
          for (final x in (value as List))
            Exam.fromJson(x as Map<String, dynamic>),
        ];
      });
      final curId = j['cur'] as String? ?? '';
      Semester? cur;
      for (final s in semesters) {
        if (s.id == curId) {
          cur = s;
          break;
        }
      }
      currentSemester = cur;
      currentSemester ??= semesters.isEmpty ? null : semesters.first;
      _hasRealData = true;
      return true;
    } catch (_) {
      return false;
    }
  }

  void selectTab(int i) {
    if (tabIndex == i) return;
    tabIndex = i;
    notifyListeners();
  }

  Future<void> selectSemester(Semester s) async {
    if (currentSemester?.id == s.id) return;
    currentSemester = s;
    notifyListeners();
    if (_hasRealData) {
      // 真实模式：没缓存的学期课表/考试就置空，避免回退到示例数据。
      _scheduleBySemester.putIfAbsent(s.id, () => []);
      _examsBySemester.putIfAbsent(s.id, () => []);
      notifyListeners();
      return;
    }
    // 若该学期课表/考试还没缓存，则尝试从数据源取（demo 或远程）。
    if (!_scheduleBySemester.containsKey(s.id) ||
        !_examsBySemester.containsKey(s.id)) {
      try {
        final sch = await _source.loadSchedule(s.id);
        _scheduleBySemester[s.id] = sch;
        _examsBySemester[s.id] = await _source.loadExams(s.id);
        notifyListeners();
      } catch (_) {}
    }
  }

  // --------------- 计算层面 ---------------
  /// 计算用成绩：同科目若有重修，取最高一次。
  List<Grade> get effectiveGrades => GradeCalculator.effective(grades);

  AverageResult get overall => GradeCalculator.summarize(grades);

  double get earnedCredits => GradeCalculator.earnedCredits(grades);

  int get failedCount => GradeCalculator.failedCount(grades);

  List<Exam> get upcomingExams =>
      exams.where((e) => e.hasPublishedDate && !e.finished).toList()..sort(
        (a, b) => (a.startsAt ?? a.endsAt).compareTo(b.startsAt ?? b.endsAt),
      );

  List<Grade> get gradesBySemester {
    final map = <String, List<Grade>>{};
    for (final g in effectiveGrades) {
      map.putIfAbsent(g.semesterId, () => []).add(g);
    }
    // 按学期 id 排序（id 形如 2024-2025-1）
    final keys = map.keys.toList()..sort();
    return [for (final k in keys) ...map[k]!];
  }

  List<Grade> gradesForSemester(String semesterId) =>
      grades.where((g) => g.semesterId == semesterId).toList();

  /// 退出登录：清空所有真实数据，回到未登录状态。
  void clearRealData() {
    _sessionGeneration++;
    _staleSchedules.clear();
    _staleExams.clear();
    _hasRealData = false;
    _ownerKey = null;
    _gradesReadAt = null;
    grades = [];
    semesters = [];
    currentSemester = null;
    studentName = '';
    lastRefreshTime = null;
    _scheduleBySemester.clear();
    _examsBySemester.clear();
    sectionTimes = {};
    _schoolStarts.clear();
    _weekOverride = 1;
    loading = false;
    error = null;
    notifyListeners();
  }

  /// 直接退出登录：清除本地会话与数据（不依赖 WebView）。
  Future<void> logout() async {
    clearRealData();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('jlu_data');
      await SessionStore.clearCookies();
    } catch (_) {}
    try {
      await WebViewCookieManager().clearCookies();
    } catch (_) {}
  }
}
