import 'package:flutter/material.dart';

import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_controller.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../services/course_appearance.dart';
import '../widgets/week_schedule_grid.dart';
import '../widgets/course_details_sheet.dart';
import 'schedule_poster_screen.dart';
import 'academic_refresh.dart';

class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  int _view = 0; // 0=周课表列表 1=学期课表 2=周课表表格
  int _week = 1;
  final _todayKey = GlobalKey();
  bool _locateToday = true;
  String? _backgroundPath;
  double _backgroundOpacity = 0.18;
  final _picker = ImagePicker();

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _week = c.currentWeek < 1 ? 1 : c.currentWeek;
    _loadWeekAppearance();
    CourseAppearance.instance.load();
  }

  Future<void> _loadWeekAppearance() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _backgroundPath = prefs.getString('jlu_schedule_background');
      _backgroundOpacity =
          prefs.getDouble('jlu_schedule_background_opacity') ?? 0.18;
    });
  }

  Future<void> _pickWeekBackground() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 88,
      maxWidth: 2400,
    );
    if (picked == null) return;
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}${Platform.pathSeparator}schedule');
    await dir.create(recursive: true);
    final path =
        '${dir.path}${Platform.pathSeparator}background_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File(picked.path).copy(path);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('jlu_schedule_background', path);
    if (mounted) setState(() => _backgroundPath = path);
  }

  Future<void> _showWeekAppearance() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '课表背景',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await _pickWeekBackground();
                          setSheetState(() {});
                        },
                        icon: const Icon(Icons.image_outlined),
                        label: const Text('选择背景图片'),
                      ),
                    ),
                    if (_backgroundPath != null)
                      IconButton(
                        tooltip: '恢复白色背景',
                        onPressed: () async {
                          final prefs = await SharedPreferences.getInstance();
                          await prefs.remove('jlu_schedule_background');
                          setState(() => _backgroundPath = null);
                          setSheetState(() {});
                        },
                        icon: const Icon(Icons.delete_outline),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('图片透明度'),
                    Expanded(
                      child: Slider(
                        value: _backgroundOpacity,
                        min: 0.05,
                        max: 0.65,
                        divisions: 12,
                        label: '${(_backgroundOpacity * 100).round()}%',
                        onChanged: (value) {
                          setState(() => _backgroundOpacity = value);
                          setSheetState(() {});
                          SharedPreferences.getInstance().then(
                            (prefs) => prefs.setDouble(
                              'jlu_schedule_background_opacity',
                              value,
                            ),
                          );
                        },
                      ),
                    ),
                    Text('${(_backgroundOpacity * 100).round()}%'),
                  ],
                ),
                const Text('默认使用白色背景', style: TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const _defaultTimes = <int, String>{
    1: '08:00-08:45',
    2: '08:55-09:40',
    3: '10:00-10:45',
    4: '10:55-11:40',
    5: '13:30-14:15',
    6: '14:25-15:10',
    7: '15:30-16:15',
    8: '16:25-17:10',
    9: '18:20-19:05',
    10: '19:05-19:50',
    11: '20:00-20:45',
    12: '20:45-21:30',
  };
  String _timeOf(int n) => c.sectionTimes[n] ?? _defaultTimes[n] ?? '';
  String _range(ScheduleItem k) =>
      '${_timeOf(k.startSection).split('-').first}-${_timeOf(k.endSection).split('-').last}';
  String? _kind(ScheduleItem k) {
    if (k.kind != null) return k.kind!.label;
    final matches = c.grades.where(
      (g) =>
          g.semesterId == c.currentSemester?.id && g.courseName == k.courseName,
    );
    return matches.isEmpty ? null : matches.first.kind.label;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: _view == 1 && scheme.brightness == Brightness.light
          ? const Color(0xffeef1f7)
          : scheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
              child: Row(
                children: [
                  const Text(
                    '课表',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final entry in const [
                          (0, Icons.today_outlined, '周课表'),
                          (1, Icons.view_list_outlined, '学期课表'),
                          (2, Icons.grid_view_rounded, '周课表网格'),
                        ])
                          IconButton(
                            tooltip: entry.$3,
                            onPressed: () => setState(() {
                              _view = entry.$1;
                              if (_view == 0) _locateToday = true;
                            }),
                            icon: Icon(entry.$2, size: 17),
                            style: IconButton.styleFrom(
                              minimumSize: const Size(30, 34),
                              padding: EdgeInsets.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              backgroundColor: _view == entry.$1
                                  ? scheme.surface
                                  : Colors.transparent,
                              foregroundColor: _view == entry.$1
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (c.hasRealData)
                    IconButton(
                      tooltip: '刷新教务数据',
                      icon: const Icon(Icons.refresh),
                      onPressed: c.syncing
                          ? null
                          : () => refreshAcademicData(context, c),
                    ),
                  Expanded(
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<Semester>(
                        value: c.currentSemester,
                        isExpanded: true,
                        isDense: true,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                        selectedItemBuilder: (_) => [
                          for (final sem in c.semesters)
                            Align(
                              alignment: Alignment.centerRight,
                              child: Text(
                                _shortSemester(sem.label),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        items: [
                          for (final sem in c.semesters)
                            DropdownMenuItem(
                              value: sem,
                              child: Text(sem.label),
                            ),
                        ],
                        onChanged: (sem) {
                          if (sem != null) {
                            c.selectSemester(sem);
                            setState(() {
                              _week = c.currentWeek < 1 ? 1 : c.currentWeek;
                              _locateToday = true;
                            });
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (c.scheduleIsStale(c.currentSemester?.id))
              const Text('课表未更新，下方显示上次保存的记录。'),
            if (_view != 1)
              _weekSelector()
            else
              SizedBox(
                height: 38,
                child: Row(
                  children: [
                    IconButton(
                      onPressed: _showScheduleSettings,
                      tooltip: '课表设置',
                      icon: const Icon(Icons.tune_rounded, size: 20),
                    ),
                    const Text('学期课程安排', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _weekSelector() {
    final scheme = Theme.of(context).colorScheme;
    final monday = c.firstWeekDate()?.add(Duration(days: (_week - 1) * 7));
    final sunday = monday?.add(const Duration(days: 6));
    final range = monday == null || sunday == null
        ? ''
        : '${monday.month}.${monday.day}–${sunday.month}.${sunday.day}';
    return Row(
      children: [
        IconButton(
          onPressed: _showScheduleSettings,
          tooltip: '课表设置',
          icon: const Icon(Icons.tune_rounded, size: 20),
        ),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: _week > 1 ? () => setState(() => _week--) : null,
                tooltip: '上一周',
                icon: const Icon(Icons.chevron_left),
              ),
              Flexible(
                child: InkWell(
                  onTap: _pickWeek,
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 2,
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '第 $_week 周',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (range.isNotEmpty)
                          Text(
                            range,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: _week < c.lastTeachingWeek
                    ? () => setState(() => _week++)
                    : null,
                tooltip: '下一周',
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
        if (_view == 2)
          IconButton(
            tooltip: '导出本周课表',
            onPressed: _exportWeek,
            icon: const Icon(Icons.ios_share_outlined, size: 20),
          ),
      ],
    );
  }

  String _shortSemester(String label) {
    final match = RegExp(r'(\d{4})-(\d{4}).*?第?([12])学期').firstMatch(label);
    return match == null
        ? label
        : '${match[1]!.substring(2)}–${match[2]!.substring(2)} / ${match[3]}学期';
  }

  void _exportWeek() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => SchedulePosterScreen(
        controller: c,
        week: _week,
        maxWeek: c.lastTeachingWeek,
      ),
    ),
  );

  Future<void> _pickWeek() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '选择周次',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var week = 1; week <= c.lastTeachingWeek; week++)
                      ChoiceChip(
                        label: Text('第 $week 周'),
                        selected: week == _week,
                        showCheckmark: false,
                        onSelected: (_) => Navigator.pop(sheetContext, week),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _week = picked);
  }

  Future<void> _showScheduleSettings() async {
    final option = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.wallpaper_outlined),
                title: const Text('背景'),
                onTap: () => Navigator.pop(sheetContext, 0),
              ),
              ListTile(
                leading: const Icon(Icons.edit_calendar_outlined),
                title: const Text('设置学期第一周日期'),
                enabled: c.currentSemester != null,
                onTap: () => Navigator.pop(sheetContext, 1),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (option == 0) await _showWeekAppearance();
    if (option == 1) await _pickFirstWeek();
  }

  Future<void> _pickFirstWeek() async {
    final sem = c.currentSemester;
    if (sem == null) return;
    final current = c.customStarts[sem.id];
    final initial = current == null ? DateTime.now() : DateTime.parse(current);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
      helpText: '选择本学期第一周的星期一',
    );
    if (picked != null) {
      await c.setFirstWeekDate(sem.id, picked);
      setState(() => _week = c.currentWeek < 1 ? 1 : c.currentWeek);
    }
  }

  Widget _buildBody() {
    if (_view == 1) return _horizontalList();
    if (_view == 2) return _weekGrid();
    return _dayList();
  }

  Map<String, Color> get _courseColors => {
    for (final item in c.schedule)
      item.courseName: CourseAppearance.instance.color(
        c.currentSemester?.id ?? '',
        item.courseName,
      ),
  };

  Widget _weekGrid() => ListenableBuilder(
    listenable: CourseAppearance.instance,
    builder: (context, _) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            children: [
              if (_backgroundPath != null)
                Positioned.fill(
                  child: Opacity(
                    opacity: _backgroundOpacity,
                    child: Image.file(
                      File(_backgroundPath!),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              WeekScheduleGrid(
                items: c.schedule
                    .where((item) => c.inWeek(item, _week))
                    .toList(),
                times: c.sectionTimes,
                monday: c.firstWeekDate()?.add(Duration(days: (_week - 1) * 7)),
                colors: _courseColors,
                background: _backgroundPath != null
                    ? Colors.transparent
                    : dark
                    ? const Color(0xff20334b)
                    : const Color(0xffe8eef7),
                foreground: dark ? Colors.white : const Color(0xff29394e),
                onCourseTap: (item) => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder: (_) => CourseDetailsSheet(controller: c, item: item),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _dayList() {
    final items = c.schedule;
    final now = DateTime.now();
    final todayDate = DateTime(now.year, now.month, now.day);
    final sem = c.currentSemester;
    final startStr = sem == null ? null : c.semesterStart(sem.id);
    final monday = startStr == null
        ? null
        : DateTime.parse(startStr).add(Duration(days: (_week - 1) * 7));
    final byDay = <int, List<ScheduleItem>>{};
    for (final k in items) {
      if (_view == 0 && !c.inWeek(k, _week)) continue;
      byDay.putIfAbsent(k.weekday, () => []).add(k);
    }
    final scheme = Theme.of(context).colorScheme;
    final weekLessons = byDay.values.expand((x) => x).toList();
    final currentWeek =
        monday != null &&
        !todayDate.isBefore(monday) &&
        todayDate.isBefore(monday.add(const Duration(days: 7)));
    if (_locateToday) {
      _locateToday = false;
      if (currentWeek)
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _view == 0 && _todayKey.currentContext != null) {
            Scrollable.ensureVisible(_todayKey.currentContext!, alignment: 0);
          }
        });
    }
    return SingleChildScrollView(
      key: ValueKey('week-$_week'),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
            child: Text(
              '本周共 ${weekLessons.length} 节课 · ${weekLessons.fold<int>(0, (n, k) => n + k.span)} 小节',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          for (var d = 1; d <= 7; d++) ...[
            if (byDay.containsKey(d) || (currentWeek && d == now.weekday)) ...[
              Padding(
                key: currentWeek && d == now.weekday ? _todayKey : null,
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: (d >= 6)
                            ? AppTheme.accent.withValues(alpha: 0.15)
                            : AppTheme.seed.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _weekName(d),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: d >= 6 ? AppTheme.accent : AppTheme.seed,
                        ),
                      ),
                    ),
                    if (monday != null &&
                        _isSameDay(
                          monday.add(Duration(days: d - 1)),
                          todayDate,
                        ))
                      Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.warning,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          '今天',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    const Spacer(),
                    Text(
                      '${byDay[d]?.length ?? 0} 门课',
                      style: TextStyle(fontSize: 12, color: scheme.outline),
                    ),
                  ],
                ),
              ),
              if (!byDay.containsKey(d))
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('今天没有课程安排'),
                ),
              for (final k in _sorted(byDay[d] ?? [])) _dayCard(k, scheme),
            ],
          ],
          SizedBox(height: MediaQuery.sizeOf(context).height * .65),
        ],
      ),
    );
  }

  List<ScheduleItem> _sorted(List<ScheduleItem> list) {
    final l = List<ScheduleItem>.from(list);
    l.sort((a, b) => a.startSection.compareTo(b.startSection));
    return l;
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Widget _dayCard(ScheduleItem k, ColorScheme scheme) {
    final color = _courseColors[k.courseName] ?? AppTheme.seed;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .025),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 4,
              height: 44,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          k.courseName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      '第${k.startSection}-${k.endSection}节',
                      if (_range(k).isNotEmpty) _range(k),
                    ].join('  '),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (k.location.isNotEmpty)
                    Text(
                      k.location,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '教师${k.teacher.isEmpty ? '未提供' : k.teacher}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (_kind(k) != null) ...[
                        const SizedBox(width: 8),
                        SubjectTag(text: _kind(k)!, color: scheme.primary),
                      ],
                    ],
                  ),
                  if (k.weeks.isNotEmpty)
                    Text(
                      k.weeks,
                      style: TextStyle(fontSize: 11, color: scheme.outline),
                    ),
                  if (c.noteFor(k.courseName).isNotEmpty)
                    Text(
                      '备注：${c.noteFor(k.courseName)}',
                      style: TextStyle(fontSize: 12, color: scheme.primary),
                    ),
                  if (k.adjusted)
                    const Text(
                      '（已调课）',
                      style: TextStyle(fontSize: 11, color: AppTheme.warning),
                    ),
                  if (k.conflict)
                    const Text(
                      '（时间冲突）',
                      style: TextStyle(fontSize: 11, color: AppTheme.danger),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _horizontalList() {
    final items = c.schedule;
    final courses = <(String, String), List<ScheduleItem>>{};
    for (final k in items) {
      courses.putIfAbsent(k.courseIdentity, () => []).add(k);
    }
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        if (courses.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '共 ${courses.length} 门课',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        if (courses.isEmpty)
          const EmptyState(text: '本学期暂无课表')
        else
          for (final group in courses.values)
            _courseBar(group.first.courseName, group, scheme),
      ],
    );
  }

  Widget _scheduleTag(String text, ColorScheme scheme) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
    decoration: BoxDecoration(
      color: scheme.primary.withValues(alpha: .13),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11,
        height: 1.5,
        fontWeight: FontWeight.w600,
        color: scheme.primary,
      ),
    ),
  );

  String _compactLocation(String location) {
    return compactCourseLocation(location);
  }

  Widget _courseBar(String name, List<ScheduleItem> occ, ColorScheme scheme) {
    final color = _courseColors[name] ?? scheme.primaryContainer;
    final sorted = List<ScheduleItem>.of(occ)
      ..sort((a, b) {
        final day = a.weekday.compareTo(b.weekday);
        return day == 0 ? a.startSection.compareTo(b.startSection) : day;
      });
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 10),
      decoration: BoxDecoration(
        color: scheme.brightness == Brightness.dark
            ? scheme.surfaceContainerLow
            : Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xff263755).withValues(alpha: .065),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 3,
                height: 23,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (occ.first.teacher.isNotEmpty)
                      Text(
                        occ.first.teacher,
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    if (_kind(occ.first) != null)
                      _scheduleTag(_kind(occ.first)!, scheme),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          for (final item in sorted)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 7,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (item.weeks.isNotEmpty)
                        _scheduleTag(item.weeks, scheme),
                      Text(
                        '${_weekName(item.weekday)} · ${item.startSection}–${item.endSection}节',
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (_range(item).isNotEmpty)
                        Text(
                          _range(item),
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  if (item.location.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        _compactLocation(item.location),
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (item.adjusted || item.conflict)
                    Text(
                      [
                        if (item.adjusted) '已调课',
                        if (item.conflict) '时间冲突',
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 11,
                        color: item.conflict
                            ? AppTheme.danger
                            : AppTheme.warning,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _weekName(int weekday) {
    const names = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return names[weekday - 1];
  }
}
