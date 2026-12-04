import 'dart:convert';

import '../models/models.dart';
import '../services/gpa.dart';

/// 把教务接口返回的 JSON 文本解析为模型。
class JluParser {
  const JluParser._();

  static List<Map<String, dynamic>> _rows(String text, String key) {
    final json = jsonDecode(text) as Map<String, dynamic>;
    final datas = json['datas'];
    if (datas is! Map<String, dynamic>) throw FormatException('缺少 $key 数据');
    final node = datas[key];
    if (node is! Map<String, dynamic>) throw FormatException('缺少 $key 模块');
    final rows = node['rows'];
    if (rows is! List) throw FormatException('缺少 $key 记录');
    return rows.whereType<Map<String, dynamic>>().toList();
  }

  static List<Grade> grades(String text) {
    return _rows(text, 'xscjcx').map(_toGrade).whereType<Grade>().toList();
  }

  static List<ScheduleItem> schedule(String text) {
    return scheduleRows(_rows(text, 'cxxszhxqkb'));
  }

  static List<ScheduleItem> scheduleRows(List<Map<String, dynamic>> rows) {
    final unplacedCodes = <String>{};
    final unplacedNames = <String>{};
    final unplacedWithoutCode = <String>{};
    for (final row in rows.where((row) => !_hasSlot(row))) {
      final code = row['KCH']?.toString().trim() ?? '';
      final name = (row['KCM'] ?? row['XSKCM'])?.toString().trim() ?? '';
      if (code.isNotEmpty) unplacedCodes.add(code);
      if (name.isNotEmpty) {
        unplacedNames.add(name);
        if (code.isEmpty) unplacedWithoutCode.add(name);
      }
    }
    return [
      for (final row in rows.where(_hasSlot))
        ?_toSchedule(row, unplacedCodes, unplacedNames, unplacedWithoutCode),
    ];
  }

  static List<Exam> exams(String text) {
    return _rows(text, 'cxxsksap').map(_toExam).whereType<Exam>().toList();
  }

  static List<Semester> semesters(String text) {
    final out = <Semester>[];
    for (final r in _rows(text, 'dqxnxq')) {
      final dm = (r['DM'] as String?) ?? (r['XNXQDM'] as String?);
      final mc = (r['MC'] as String?) ?? (r['XNXQDM_DISPLAY'] as String?);
      if (dm != null) out.add(Semester(dm, mc ?? dm));
    }
    return out;
  }

  /// 节次 -> 时刻，来自 jc.do。
  static Map<int, String> sectionTimes(String text) {
    final out = <int, String>{};
    for (final r in _rows(text, 'jc')) {
      final dm = _num(r['DM'])?.toInt();
      final ks = r['KSSJ'] as String?;
      final js = r['JSSJ'] as String?;
      if (dm != null && ks != null && js != null) {
        out[dm] = '$ks-$js';
      }
    }
    return out;
  }

  static int? currentWeek(String text) {
    final rows = _rows(text, 'dqzc');
    if (rows.isEmpty) return null;
    return _num(rows.first['ZC'])?.toInt();
  }

  static String? recordOwner(String text, String module, {String? pageOwner}) {
    final owners = _rows(text, module)
        .map((row) => row['XH']?.toString().trim())
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet();
    if (pageOwner != null && pageOwner.trim().isNotEmpty)
      owners.add(pageOwner.trim());
    if (owners.length > 1) throw const FormatException('教务记录的所属账号不一致');
    return owners.singleOrNull;
  }

  static String studentName(String text) {
    final rows = _rows(text, 'cxxsjbxx');
    if (rows.isEmpty) return '';
    return (rows.first['XM'] as String?) ?? '';
  }

  static Grade? _toGrade(Map<String, dynamic> r) {
    final name = (r['KCM'] as String?) ?? (r['XSKCM'] as String?);
    final credit = _num(r['XF']);
    if (name == null || credit == null || credit <= 0) return null;
    final score = _num(r['ZCJ']) ?? _convertedScore(r['XSZCJMC']);
    final gpa = _num(r['XFJD']) ?? (score == null ? null : gradePoint(score));
    final semesterId = (r['XNXQDM'] as String?) ?? '';
    return Grade(
      courseName: name,
      courseCode: r['KCH']?.toString(),
      hasReportedScore: score != null,
      score: score ?? 0,
      credit: credit,
      kind: _kind(r['KCXZDM_DISPLAY']),
      nature: _nature(r['CXCKDM_DISPLAY']),
      semesterId: semesterId,
      semesterLabel: (r['XNXQDM_DISPLAY'] as String?) ?? semesterId,
      gpaOverride: gpa,
    );
  }

  static bool _hasSlot(Map<String, dynamic> row) {
    final weekday = _num(row['SKXQ']);
    final start = _num(row['KSJC']);
    final end = _num(row['JSJC']);
    return weekday != null &&
        weekday >= 1 &&
        weekday <= 7 &&
        start != null &&
        start >= 1 &&
        end != null &&
        end >= start;
  }

  static ScheduleItem? _toSchedule(
    Map<String, dynamic> r,
    Set<String> unplacedCodes,
    Set<String> unplacedNames,
    Set<String> unplacedWithoutCode,
  ) {
    final name = (r['KCM'] as String?) ?? (r['XSKCM'] as String?);
    if (name == null) return null;
    final code = r['KCH']?.toString().trim() ?? '';
    final loc = [
      r['JXLDM_DISPLAY'],
      r['JASMC'],
    ].where((x) => x != null && x.toString().isNotEmpty).join(' ');
    return ScheduleItem(
      courseCode: r['KCH']?.toString(),
      courseName: name,
      teacher: (r['SKJS'] as String?) ?? '',
      location: loc,
      weekday: _num(r['SKXQ'])!.toInt(),
      startSection: _num(r['KSJC'])!.toInt(),
      endSection: _num(r['JSJC'])!.toInt(),
      hasUnplacedSessions: code.isEmpty
          ? unplacedNames.contains(name.trim())
          : unplacedCodes.contains(code) ||
                unplacedWithoutCode.contains(name.trim()),
      weeks: (r['ZCMC'] as String?) ?? '',
      kind: _scheduleKind(r['KCXZDM_DISPLAY'] ?? r['KCXZ_DISPLAY']),
    );
  }

  static Exam? _toExam(Map<String, dynamic> r) {
    final name = (r['KCM'] as String?) ?? (r['KSM'] as String?);
    if (name == null) return null;
    final dateStr = (r['KSRQ'] as String?) ?? (r['KSSJ'] as String?);
    final time = (r['KSSJMS'] as String?) ?? (r['KSAP'] as String?) ?? '';
    final dateInTime = RegExp(r'^\s*(\d{4}-\d{2}-\d{2})').firstMatch(time)?[1];
    final date =
        DateTime.tryParse('$dateStr'.replaceFirst(' ', 'T')) ??
        DateTime.tryParse(dateInTime ?? '');
    return Exam(
      courseName: name,
      courseCode: r['KCH']?.toString(),
      hasPublishedDate: date != null,
      date: date ?? DateTime.fromMillisecondsSinceEpoch(0),
      time: time,
      location: _firstText(r, const [
        'KSDD_DISPLAY',
        'KSDD',
        'KSCMC_DISPLAY',
        'KSCMC',
        'KCMC_DISPLAY',
        'KCDMC',
        'JASMC',
      ]),
      seat: (r['ZWH_DISPLAY'] as String?) ?? (r['ZWH'] as String?) ?? '',
    );
  }

  static CourseKind _kind(String? d) {
    if (d == null) return CourseKind.compulsory;
    if (d.contains('限选')) return CourseKind.limitedElective;
    if (d.contains('选修')) return CourseKind.elective;
    return CourseKind.compulsory;
  }

  static String _firstText(Map<String, dynamic> row, List<String> keys) {
    for (final key in keys) {
      final value = row[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  static CourseKind? _scheduleKind(Object? value) {
    final d = value?.toString();
    if (d == null || d.trim().isEmpty) return null;
    return _kind(d);
  }

  static CourseNature _nature(String? d) => (d != null && d.contains('重修'))
      ? CourseNature.retake
      : CourseNature.first;

  static double? _num(Object? v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    final s = v.toString().trim();
    if (s.isEmpty) return null;
    return double.tryParse(s);
  }

  static double? _convertedScore(Object? d) {
    const map = <String, double>{
      '优秀': 95,
      '良好': 85,
      '中等': 75,
      '及格': 65,
      '不及格': 55,
    };
    return map[d.toString().trim()];
  }
}
