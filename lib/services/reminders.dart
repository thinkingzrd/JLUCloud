import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_controller.dart';
import '../models/models.dart';
import 'course_appearance.dart';
import 'update_status.dart';

class ReminderSettings {
  bool classes = false,
      exams = false,
      tomorrow = false,
      stale = false,
      updates = false;
  int classMinutes = 15,
      examMinutes = 60,
      tomorrowMinute = 1200,
      adminMinute = 1200,
      staleDays = 7;
  Map<String, dynamic> toJson() => {
    'classes': classes,
    'exams': exams,
    'tomorrow': tomorrow,
    'stale': stale,
    'updates': updates,
    'classMinutes': classMinutes,
    'examMinutes': examMinutes,
    'tomorrowMinute': tomorrowMinute,
    'adminMinute': adminMinute,
    'staleDays': staleDays,
  };
  static ReminderSettings fromJson(Map<String, dynamic> j) {
    final s = ReminderSettings();
    s.classes = j['classes'] == true;
    s.exams = j['exams'] == true;
    s.tomorrow = j['tomorrow'] == true;
    s.stale = j['stale'] == true;
    s.updates = j['updates'] == true;
    s.classMinutes = ((j['classMinutes'] as num?)?.toInt() ?? 15).clamp(0, 180);
    s.examMinutes = ((j['examMinutes'] as num?)?.toInt() ?? 60).clamp(0, 1440);
    s.tomorrowMinute = ((j['tomorrowMinute'] as num?)?.toInt() ?? 1200).clamp(
      0,
      1439,
    );
    s.adminMinute = ((j['adminMinute'] as num?)?.toInt() ?? 1200).clamp(
      0,
      1439,
    );
    s.staleDays = ((j['staleDays'] as num?)?.toInt() ?? 7).clamp(1, 14);
    return s;
  }
}

String clockText(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
DateTime? startClock(DateTime date, String text) =>
    clockTimesOn(date, text).firstOrNull;

List<Map<String, dynamic>> buildReminders(
  AppController c,
  ReminderSettings s,
  DateTime now, {
  UpdateStatus? status,
  int horizonDays = 180,
}) {
  if (c.lastRefreshTime == null) return [];
  final events = <String, Map<String, dynamic>>{};
  final today = DateTime(now.year, now.month, now.day);
  void add(String key, DateTime at, String title, String body, String kind) {
    if (!at.isAfter(now)) return;
    events[key] = {
      'key': key,
      'at': at.millisecondsSinceEpoch,
      'wall':
          '${at.year}-${at.month.toString().padLeft(2, '0')}-${at.day.toString().padLeft(2, '0')} ${clockText(at.hour * 60 + at.minute)}',
      'title': title,
      'body': body,
      'kind': kind,
    };
  }

  final summaries = <DateTime, List<String>>{};
  for (final entry in c.savedSchedules.entries) {
    if (c.scheduleIsStale(entry.key)) continue;
    final raw = c.semesterStart(entry.key);
    final first = raw == null ? null : DateTime.tryParse(raw);
    if (first == null) continue;
    for (var day = 0; day < horizonDays; day++) {
      final date = DateTime(today.year, today.month, today.day + day);
      final week =
          (date
                      .difference(DateTime(first.year, first.month, first.day))
                      .inDays /
                  7)
              .floor() +
          1;
      if (week < 1 || week > 25) continue;
      final courses =
          entry.value
              .where((x) => x.weekday == date.weekday && c.inWeek(x, week))
              .toList()
            ..sort((a, b) => a.startSection.compareTo(b.startSection));
      for (final x in courses) {
        final time = sectionTime(c.sectionTimes, x.startSection);
        final at = startClock(date, time);
        if (at == null) continue;
        final room = compactCourseLocation(x.location);
        final line =
            '${clockText(at.hour * 60 + at.minute)} ${x.courseName}${room.isEmpty ? '' : ' · $room'}';
        summaries.putIfAbsent(date, () => []).add(line);
        if (s.classes)
          add(
            'class|${entry.key}|${date.toIso8601String()}|${x.courseName}|${x.startSection}|${x.location}',
            at.subtract(Duration(minutes: s.classMinutes)),
            '上课提醒 · ${x.courseName}',
            line,
            'class',
          );
      }
    }
  }
  if (s.tomorrow) {
    for (final entry in summaries.entries) {
      final at = DateTime(
        entry.key.year,
        entry.key.month,
        entry.key.day - 1,
        s.tomorrowMinute ~/ 60,
        s.tomorrowMinute % 60,
      );
      final lines = entry.value.toSet().toList();
      add(
        'tomorrow|${entry.key.toIso8601String()}',
        at,
        '明日课程 · ${lines.length} 次课',
        lines.join('\n'),
        'tomorrow',
      );
    }
  }
  if (s.exams) {
    for (final entry in c.savedExams.entries) {
      if (c.examsAreStale(entry.key)) continue;
      for (final x in entry.value) {
        final at = x.startsAt;
        if (at == null) continue;
        add(
          'exam|${entry.key}|${x.courseName}|${at.toIso8601String()}',
          at.subtract(Duration(minutes: s.examMinutes)),
          '考试提醒 · ${x.courseName}',
          '${x.date.month}/${x.date.day} ${x.time} · ${x.location}${x.seat.isEmpty ? '' : ' · 座位 ${x.seat}'}',
          'exam',
        );
      }
    }
  }
  DateTime adminAfter(DateTime threshold) {
    var at = DateTime(
      threshold.year,
      threshold.month,
      threshold.day,
      s.adminMinute ~/ 60,
      s.adminMinute % 60,
    );
    if (at.isBefore(threshold) || !at.isAfter(now)) {
      final base = threshold.isAfter(now) ? threshold : now;
      at = DateTime(
        base.year,
        base.month,
        base.day,
        s.adminMinute ~/ 60,
        s.adminMinute % 60,
      );
      if (at.isBefore(threshold) || !at.isAfter(now))
        at = DateTime(at.year, at.month, at.day + 1, at.hour, at.minute);
    }
    return at;
  }

  if (s.stale)
    add(
      'stale|${c.lastRefreshTime!.millisecondsSinceEpoch}',
      adminAfter(c.lastRefreshTime!.add(Duration(days: s.staleDays))),
      '请更新教务数据',
      '已超过 ${s.staleDays} 天未成功刷新，打开应用刷新课程和考试安排。',
      'stale',
    );
  if (s.updates &&
      status?.state == UpdateState.available &&
      status?.release != null) {
    final release = status!.release!;
    add(
      'update|${release.versionCode}',
      adminAfter(now),
      '有新版本 ${release.versionName}',
      '打开应用检查更新并安装。',
      'update',
    );
  }
  return events.values.toList()
    ..sort((a, b) => (a['at'] as int).compareTo(b['at'] as int));
}

class Reminders extends ChangeNotifier {
  static final instance = Reminders();
  static const channel = MethodChannel('com.jlu.jlu_cloud/reminders');
  ReminderSettings settings = ReminderSettings();
  bool permission = false, exact = false;
  int scheduled = 0;
  String? error;
  VoidCallback? returnToRoot;
  AppController? _controller;
  Timer? _timer;
  String? _signature;
  Future<void> _queue = Future.value();
  Future<void> init(AppController controller) async {
    if (_controller != null) return;
    _controller = controller;
    void open(String? kind) {
      if (kind == null) return;
      returnToRoot?.call();
      controller.selectTab(
        kind == 'class' || kind == 'tomorrow'
            ? 2
            : kind == 'exam'
            ? 3
            : 0,
      );
    }

    channel.setMethodCallHandler((call) async {
      if (call.method == 'tap') open(call.arguments as String?);
    });
    try {
      open(await channel.invokeMethod<String>('tap'));
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    try {
      settings = ReminderSettings.fromJson(
        jsonDecode(prefs.getString('jlu_reminders') ?? '{}')
            as Map<String, dynamic>,
      );
    } catch (_) {}
    controller.addListener(reschedule);
    UpdateStatus.instance.addListener(reschedule);
    await refreshAccess();
    reschedule();
  }

  Future<void> refreshAccess() async {
    try {
      final state = await channel.invokeMapMethod<String, dynamic>('status');
      final enabled = state?['permission'] == true,
          precise = state?['exact'] == true;
      if (enabled != permission || precise != exact) _signature = null;
      permission = enabled;
      exact = precise;
    } catch (_) {
      error = '此设备暂不支持通知提醒';
    }
    notifyListeners();
  }

  Future<bool> requestAccess() async {
    final granted = await channel.invokeMethod<bool>('request') ?? false;
    await refreshAccess();
    return granted;
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString('jlu_reminders', jsonEncode(settings.toJson())))
      throw StateError('设置保存失败');
    notifyListeners();
    reschedule();
  }

  void reschedule() {
    _timer?.cancel();
    _timer = Timer(
      const Duration(milliseconds: 500),
      () => _queue = _queue.then((_) => _sync()),
    );
  }

  Future<void> _sync() async {
    final c = _controller;
    if (c == null || c.loading) return;
    try {
      final payload = buildReminders(
        c,
        settings,
        DateTime.now(),
        status: UpdateStatus.instance,
      );
      final signature = jsonEncode(payload);
      if (signature == _signature) return;
      final result = await channel.invokeMapMethod<String, dynamic>('replace', {
        'events': signature,
      });
      scheduled = (result?['count'] as num?)?.toInt() ?? 0;
      _signature = signature;
      error = null;
    } catch (_) {
      error = '提醒安排失败，请重试';
    }
    notifyListeners();
  }

  Future<void> systemSettings(bool precise) =>
      channel.invokeMethod(precise ? 'exactSettings' : 'notificationSettings');
  Future<void> test() => channel.invokeMethod('test');
}
