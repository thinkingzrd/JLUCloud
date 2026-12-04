import '../models/models.dart';
import '../models/credit_plan.dart';
import 'app_controller.dart';
import 'jlu_parser.dart';

/// Commit only after the grade, timetable and exam phases have returned.
class AcademicSnapshot {
  AcademicSnapshot(this.timetable);
  final Map<String, dynamic> timetable;

  List<String> apply(
    AppController app,
    List<Grade> grades,
    List<Semester> terms,
    Semester current,
    Map<String, dynamic> exams, {
    required bool sameSession,
    DateTime? gradesReadAt,
    String? gradeOwner,
  }) {
    final student = timetable['stTxt'] as String?;
    final profileOwner = student == null
        ? null
        : JluParser.recordOwner(student, 'cxxsjbxx');
    final owners =
        {
              profileOwner,
              gradeOwner,
              timetable['pageOwner'] as String?,
              exams['pageOwner'] as String?,
            }
            .whereType<String>()
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toSet();
    if (owners.length != 1) {
      throw const FormatException('无法核对教务数据所属账号');
    }
    final owner = owners.single;
    final ownerKey = CreditPlan.accountKey(owner)!;
    final keepCached = sameSession && app.ownsAcademicData(ownerKey);
    if (app.ownsAcademicData(ownerKey)) {
      final known = {
        for (final t in app.semesters) t.id: t,
        for (final t in terms) t.id: t,
      };
      terms = known.values.toList()..sort((a, b) => b.id.compareTo(a.id));
    }
    final missing = <String>{};
    final staleSchedules = <String>{}, staleExams = <String>{};
    Map<String, List<T>> collect<T>(
      Object? source,
      String label,
      String module,
      List<T> Function(String) parse,
      Map<String, List<T>> cached,
      Set<String> stale,
    ) {
      final result = <String, List<T>>{};
      for (final term in terms) {
        final entry = source is Map ? source[term.id] : null;
        if (entry is Map && entry['s'] == 200 && entry['t'] is String) {
          final text = entry['t'] as String;
          final rowOwner = JluParser.recordOwner(text, module);
          if (rowOwner != null && rowOwner != owner) {
            throw const FormatException('学期记录所属账号不一致');
          }
          result[term.id] = parse(text);
        } else {
          stale.add(term.id);
          missing.add(label);
          if (keepCached && cached.containsKey(term.id)) {
            result[term.id] = cached[term.id]!;
          }
        }
      }
      return result;
    }

    final schedule = collect(
      timetable['schMap'],
      '课表',
      'cxxszhxqkb',
      JluParser.schedule,
      app.savedSchedules,
      staleSchedules,
    );
    final examMap = collect(
      exams['exMap'],
      '考试',
      'cxxsksap',
      JluParser.exams,
      app.savedExams,
      staleExams,
    );
    if (!keepCached && missing.isNotEmpty) {
      throw FormatException('${missing.join('、')}未完整返回');
    }
    final sections = timetable['jcTxt'] as String?;
    final week = timetable['zcTxt'] as String?;
    final times = sections == null ? null : JluParser.sectionTimes(sections);
    final number = week == null ? null : JluParser.currentWeek(week);
    final name = student == null ? null : JluParser.studentName(student);
    if (times == null || times.isEmpty) missing.add('节次时间');
    if (number == null) missing.add('教学周');
    if (name == null || name.isEmpty) missing.add('学生信息');
    app.applyAllRealData(
      grades: grades,
      allSemesters: terms,
      current: current,
      scheduleBySemester: schedule,
      examsBySemester: examMap,
      times: times?.isNotEmpty == true ? times : (keepCached ? null : {}),
      officialWeek: number,
      sameSession: keepCached,
      ownerKey: ownerKey,
      staleSchedules: staleSchedules,
      staleExams: staleExams,
      completeRefresh: missing.isEmpty,
      gradesReadAt: gradesReadAt,
      name: name?.isNotEmpty == true ? name : (keepCached ? null : ''),
    );
    return missing.toList();
  }
}
