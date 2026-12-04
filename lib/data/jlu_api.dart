import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import '../services/gpa.dart';
import 'data_source.dart';
import 'jlu_parser.dart';

/// 一次登录会话（网瑞达 webvpn）。
class JluSession {
  final String baseUrl; // https://vpn.jlu.edu.cn
  final String prefix; // /https/<EDU_ID>/
  final String cookie; // Cookie 头值

  const JluSession({
    required this.baseUrl,
    required this.prefix,
    required this.cookie,
  });
}

/// 真实数据源：带会话 Cookie 调用逆向出的教务接口，解析为模型。
class JluRemoteDataSource implements JluDataSource {
  JluRemoteDataSource(this.session);

  final JluSession session;

  Map<String, String> get _headers => {
    'Cookie': session.cookie,
    'User-Agent': 'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36',
    'Accept': 'application/json, text/plain, */*',
    'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8',
    'X-Requested-With': 'XMLHttpRequest',
  };

  Uri _uri(String path) {
    final raw =
        '${session.baseUrl}${session.prefix}$path?vpn-12-o2-iedu.jlu.edu.cn';
    return Uri.parse(raw);
  }

  /// 对应模块页面的 Referer（服务器按模块上下文鉴权，缺了会 403）。
  String _referer(String module) =>
      '${session.baseUrl}${session.prefix}jwapp/sys/$module/*default/index.do';

  Future<Map<String, dynamic>> _post(
    String path, {
    Map<String, String>? form,
    String? referer,
  }) async {
    final headers = {..._headers};
    if (referer != null) {
      headers['Referer'] = referer;
      headers['Origin'] = session.baseUrl;
    }
    final resp = await http
        .post(_uri(path), headers: headers, body: form)
        .timeout(const Duration(seconds: 20));
    if (resp.statusCode == 302 || resp.statusCode == 401) {
      throw SessionExpiredException();
    }
    if (resp.statusCode != 200) {
      final txt = utf8.decode(resp.bodyBytes);
      final brief = txt.length > 120 ? txt.substring(0, 120) : txt;
      throw ApiException('HTTP ${resp.statusCode}: $brief');
    }
    return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
  }

  /// 从“当前学年学期”接口拿学期。
  @override
  Future<List<Semester>> loadSemesters() async {
    final json = await _post(
      'jwapp/sys/wdkb/modules/jshkcb/dqxnxq.do',
      referer: _referer('wdkb'),
    );
    final rows = _rows(json, 'dqxnxq');
    final out = <Semester>[];
    for (final r in rows) {
      final dm = (r['DM'] as String?) ?? (r['XNXQDM'] as String?);
      final mc = (r['MC'] as String?) ?? (r['XNXQDM_DISPLAY'] as String?);
      if (dm != null) out.add(Semester(dm, mc ?? dm));
    }
    return out;
  }

  /// 当前学期（取第一个）。
  @override
  Future<Semester> loadCurrentSemester() async {
    final list = await loadSemesters();
    return list.isEmpty ? const Semester('', '') : list.first;
  }

  /// 成绩：xscjcx.do。可选传学期；不传尽量取全部。
  @override
  Future<List<Grade>> loadGrades() async {
    final json = await _post(
      'jwapp/sys/cjcx/modules/cjcx/xscjcx.do',
      referer: _referer('cjcx'),
    );
    final rows = _rows(json, 'xscjcx');
    return rows.map(_toGrade).whereType<Grade>().toList();
  }

  /// 课表：cxxszhxqkb.do，按学期。
  @override
  Future<List<ScheduleItem>> loadSchedule(String semesterId) async {
    if (semesterId.isEmpty) return [];
    final json = await _post(
      'jwapp/sys/wdkb/modules/xskcb/cxxszhxqkb.do',
      form: {'XNXQDM': semesterId},
      referer: _referer('wdkb'),
    );
    final rows = _rows(json, 'cxxszhxqkb');
    return JluParser.scheduleRows(rows);
  }

  /// 考试安排：cxxsksap.do。
  @override
  Future<List<Exam>> loadExams(String semesterId) async {
    final param = jsonEncode({'XNXQDM': semesterId, '*order': '-KSRQ,-KSSJMS'});
    final json = await _post(
      'jwapp/sys/studentWdksapApp/WdksapController/cxxsksap.do',
      form: {'requestParamStr': param},
      referer: _referer('studentWdksapApp'),
    );
    final rows = _rows(json, 'cxxsksap');
    return rows.map(_toExam).whereType<Exam>().toList();
  }

  // ------------------------------ 解析 ------------------------------

  List<Map<String, dynamic>> _rows(Map<String, dynamic> json, String key) {
    final datas = json['datas'];
    if (datas is! Map<String, dynamic>) return [];
    final node = datas[key];
    if (node is! Map<String, dynamic>) return [];
    final rows = node['rows'];
    if (rows is! List) return [];
    return rows.whereType<Map<String, dynamic>>().toList();
  }

  Grade? _toGrade(Map<String, dynamic> r) {
    final name = (r['KCM'] as String?) ?? (r['XSKCM'] as String?);
    final credit = _num(r['XF']);
    if (name == null || credit == null || credit <= 0) return null;

    final score = _num(r['ZCJ']) ?? _convertedScore(r['XSZCJMC']);
    final gpa = _num(r['XFJD']) ?? _gpaFromScore(score);
    final semesterId = (r['XNXQDM'] as String?) ?? '';
    final semesterLabel = (r['XNXQDM_DISPLAY'] as String?) ?? semesterId;

    return Grade(
      courseName: name,
      courseCode: r['KCH']?.toString(),
      hasReportedScore: score != null,
      score: score ?? 0,
      credit: credit,
      kind: _kind(r['KCXZDM_DISPLAY']),
      nature: _nature(r['CXCKDM_DISPLAY']),
      semesterId: semesterId,
      semesterLabel: semesterLabel,
      gpaOverride: gpa,
    );
  }

  Exam? _toExam(Map<String, dynamic> r) {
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

  String _firstText(Map<String, dynamic> row, List<String> keys) {
    for (final key in keys) {
      final value = row[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  CourseKind _kind(String? display) {
    if (display == null) return CourseKind.compulsory;
    if (display.contains('限选')) return CourseKind.limitedElective;
    if (display.contains('选修')) return CourseKind.elective;
    return CourseKind.compulsory;
  }

  CourseNature _nature(String? display) {
    return (display != null && display.contains('重修'))
        ? CourseNature.retake
        : CourseNature.first;
  }

  double? _num(Object? v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    final s = v.toString().trim();
    if (s.isEmpty) return null;
    return double.tryParse(s);
  }

  double? _convertedScore(Object? display) {
    const map = <String, double>{
      '优秀': 95,
      '良好': 85,
      '中等': 75,
      '及格': 65,
      '不及格': 55,
    };
    return map[display.toString().trim()];
  }

  double _gpaFromScore(double? score) {
    if (score == null) return 0;
    return gradePoint(score);
  }
}

class SessionExpiredException implements Exception {
  @override
  String toString() => '会话已过期，请重新登录';
}

class ApiException implements Exception {
  ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}
