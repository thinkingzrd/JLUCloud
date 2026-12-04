import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/app_controller.dart';
import 'academic_refresh.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../services/app_update_service.dart';
import '../services/update_status.dart';
import '../theme/app_theme.dart';
import 'login_screen.dart';
import 'campus_notices_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  AppController get controller => widget.controller;
  static int _photoIndex = math.Random().nextInt(3);
  late final PageController _photos = PageController(initialPage: _photoIndex);
  @override
  void dispose() {
    _photos.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn = controller.hasRealData;
    final next =
        controller.examsAreStale(controller.currentSemester?.id) ||
            controller.upcomingExams.isEmpty
        ? null
        : controller.upcomingExams.first;

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _header(context),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .035),
                  blurRadius: 18,
                  offset: const Offset(0, 5),
                ),
              ],
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant
                    .withValues(alpha: .4),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _versionRow(context),
                const SizedBox(height: 14),
                Builder(
                  builder: (context) {
                    MaterialPageRoute accountRoute() => MaterialPageRoute(
                      builder: (_) => Scaffold(
                        appBar: AppBar(title: const Text('账户 / 数据同步')),
                        body: LoginScreen(controller: controller),
                      ),
                    );
                    if (loggedIn) {
                      return Row(
                        children: [
                          Expanded(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 14,
                                    height: 1.25,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: controller.syncing
                                    ? null
                                    : () => refreshAcademicData(
                                        context,
                                        controller,
                                      ),
                                icon: const Icon(Icons.sync),
                                label: const Text('刷新数据'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                side: BorderSide(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .outlineVariant,
                                ),
                              ),
                              onPressed: () => controller.logout(),
                              icon: const Icon(Icons.logout),
                              label: const Text('退出'),
                            ),
                          ),
                        ],
                      );
                    }
                    return SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () =>
                            Navigator.of(context).push(accountRoute()),
                        icon: const Icon(Icons.login),
                        label: const Text('登录'),
                      ),
                    );
                  },
                ),
                if (controller.syncing) _syncingRow(context),
                const SizedBox(height: 12),
                Divider(
                  height: 1,
                  color: Theme.of(context).colorScheme.outlineVariant
                      .withValues(alpha: .55),
                ),
                const SizedBox(height: 12),
                _dataFetchTime(context),
              ],
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const CampusNoticesScreen()),
            ),
            icon: const Icon(Icons.campaign_outlined),
            label: const Text('校内通知'),
          ),
          const SizedBox(height: 14),
          if (loggedIn &&
              controller.showStats &&
              controller.failedCount > 0) ...[
            const SizedBox(height: 14),
            _failedCard(context),
          ],
          const SizedBox(height: 14),
          if (loggedIn && next != null) ...[
            _nextExamCard(context, next),
            const SizedBox(height: 14),
          ],
          if (loggedIn) _todayCard(context) else _loginHint(context),
          if (loggedIn) ...[
            const SizedBox(height: 14),
            _completionCard(context),
          ],
        ],
      ),
    );
  }

  Widget _syncingRow(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Text(
            '正在刷新…',
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _completionCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = controller.totalSemesterClasses;
    final completed = controller.completedAt(DateTime.now());
    final done = completed.classes;
    final totalSections = controller.totalSemesterSections;
    final doneSections = completed.sections;
    final frac = totalSections == 0 ? 0.0 : doneSections / totalSections;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            height: 96,
            child: CustomPaint(
              painter: _PiePainter(
                fraction: frac,
                color: AppTheme.seed,
                track: scheme.surfaceContainerHigh,
              ),
              child: Center(
                child: Text(
                  '${(frac * 100).toStringAsFixed(0)}%',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '本学期进度',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  '已上完 $done / $total 节课',
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  total > 0 ? '按课表及下课时间推算' : '暂无课表',
                  style: TextStyle(fontSize: 11, color: scheme.outline),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    return SizedBox(
      height: 136,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            Positioned.fill(
              child: PageView.builder(
                controller: _photos,
                itemCount: 3,
                onPageChanged: (index) => setState(() => _photoIndex = index),
                itemBuilder: (_, index) => Image.asset(
                  'assets/home/campus_${index + 1}.jpg',
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0x88000000), Color(0x22000000)],
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 20,
              top: 30,
              right: 64,
              child: IgnorePointer(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      controller.studentName.isNotEmpty
                          ? '你好，${controller.studentName[0]}同学'
                          : '你好，同学',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      '吉林大学教务管理系统',
                      style: TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              right: 10,
              top: 30,
              child: IconButton(
                tooltip: '设置',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SettingsScreen(controller: controller),
                  ),
                ),
                icon: const Icon(Icons.settings_outlined, color: Colors.white),
              ),
            ),
            Positioned(
              bottom: 12,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(
                    3,
                    (index) => Container(
                      width: index == _photoIndex ? 16 : 5,
                      height: 5,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(
                          alpha: index == _photoIndex ? .95 : .5,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _versionRow(BuildContext context) => ListenableBuilder(
    listenable: UpdateStatus.instance,
    builder: (context, _) {
      final state = UpdateStatus.instance.state;
      final label = switch (state) {
        UpdateState.idle => '等待检查更新',
        UpdateState.checking => '正在检查更新…',
        UpdateState.latest => '已是最新版本',
        UpdateState.available => '有新版本可更新',
        UpdateState.failed => '检查失败，可重试',
      };
      final scheme = Theme.of(context).colorScheme;
      final statusColor = state == UpdateState.latest
          ? (scheme.brightness == Brightness.dark
                ? const Color(0xff87d9ae)
                : const Color(0xff23774f))
          : state == UpdateState.failed
          ? scheme.error
          : scheme.primary;
      return Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'v${AppUpdateService.currentVersionName}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
                InkWell(
                  onTap: state == UpdateState.checking
                      ? null
                      : () => _checkForUpdates(context, useKnownRelease: true),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          state == UpdateState.available
                              ? Icons.new_releases_outlined
                              : state == UpdateState.failed
                              ? Icons.error_outline
                              : state == UpdateState.checking
                              ? Icons.hourglass_top_rounded
                              : Icons.check_circle_outline,
                          size: 13,
                          color: statusColor,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: statusColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          TextButton.icon(
            onPressed: state == UpdateState.checking
                ? null
                : () => _checkForUpdates(context),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 36),
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            icon: const Icon(Icons.system_update_alt, size: 15),
            label: const Text('检查更新'),
          ),
        ],
      );
    },
  );

  String _two(int value) => value.toString().padLeft(2, '0');

  Widget _dataFetchTime(BuildContext context) {
    final last = controller.lastRefreshTime?.toLocal();
    final label = last == null
        ? '尚无完整同步记录'
        : '上次完整同步：${last.year}-${_two(last.month)}-${_two(last.day)} '
              '${_two(last.hour)}:${_two(last.minute)}';
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      children: [
        Icon(
          Icons.schedule_rounded,
          size: 14,
          color: color.withValues(alpha: .8),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: 11, height: 1.4, color: color),
          ),
        ),
      ],
    );
  }

  Future<void> _checkForUpdates(
    BuildContext context, {
    bool useKnownRelease = false,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(content: Text('正在检查更新…')));
    try {
      final status = UpdateStatus.instance;
      if (!useKnownRelease || status.state != UpdateState.available)
        await status.check(force: true);
      if (status.state == UpdateState.failed)
        throw const SocketException('更新检查失败，请重试');
      final release = status.release!;
      if (!context.mounted) return;
      messenger.hideCurrentSnackBar();
      if (release.versionCode <= AppUpdateService.currentVersionCode) {
        messenger.showSnackBar(const SnackBar(content: Text('当前已是最新版本')));
        return;
      }
      final download = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('发现新版本 ${release.versionName}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (release.size > 0)
                Text(
                  '安装包 ${(release.size / 1024 / 1024).toStringAsFixed(1)} MB',
                ),
              if (release.notes.trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(release.notes),
              ],
              const SizedBox(height: 12),
              const Text('下载后会进入 Android 系统安装确认页。'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('稍后'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('下载更新'),
            ),
          ],
        ),
      );
      if (download == true && context.mounted) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _UpdateDownloadDialog(release: release),
        );
      }
    } catch (error) {
      if (!context.mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(content: Text('检查更新失败：${_friendlyUpdateError(error)}')),
      );
    }
  }

  String _friendlyUpdateError(Object error) {
    final text = error.toString().replaceFirst('FormatException: ', '');
    if (text.contains('TimeoutException')) return '连接超时';
    if (text.contains('SocketException')) return '网络不可用';
    return text;
  }

  Widget _loginHint(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_outline, color: scheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '登录后查看你的成绩、课表、考试与计算',
              style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  Widget _failedCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: AppTheme.danger.withValues(alpha: 0.10),
      child: ListTile(
        leading: const Icon(
          Icons.warning_amber_rounded,
          color: AppTheme.danger,
        ),
        title: Text(
          '你有 ${controller.failedCount} 门课程未通过',
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: AppTheme.danger,
          ),
        ),
        subtitle: Text(
          '进入成绩页查看详情',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
        trailing: const Icon(Icons.chevron_right, color: AppTheme.danger),
      ),
    );
  }

  Widget _nextExamCard(BuildContext context, Exam exam) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppTheme.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(Icons.timer_outlined, color: AppTheme.accent),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    exam.inProgressAt(DateTime.now()) ? '正在考试' : '下一场考试',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    exam.courseName,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${exam.time} · ${exam.location}',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (MediaQuery.textScalerOf(context).scale(14) > 18)
                    ExamCountdown(exam: exam),
                ],
              ),
            ),
            if (MediaQuery.textScalerOf(context).scale(14) <= 18)
              ExamCountdown(exam: exam),
          ],
        ),
      ),
    );
  }

  Widget _todayCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final showingTomorrow = now.hour >= 21;
    final today = DateTime(
      now.year,
      now.month,
      now.day,
    ).add(Duration(days: showingTomorrow ? 1 : 0));
    final items =
        controller.schedule.where((s) => controller.occursOn(s, today)).toList()
          ..sort((a, b) => a.startSection.compareTo(b.startSection));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  showingTomorrow ? '明日课程' : '今日课程',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                Text(
                  _weekName(today.weekday),
                  style: TextStyle(fontSize: 13, color: scheme.outline),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (items.isEmpty)
              Text(
                showingTomorrow ? '明天没有课程安排' : '今天没有课程安排',
                style: TextStyle(color: scheme.outline),
              )
            else
              for (final s in items) _scheduleMiniRow(s),
          ],
        ),
      ),
    );
  }

  Widget _scheduleMiniRow(ScheduleItem s) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            width: 44,
            padding: const EdgeInsets.symmetric(vertical: 5),
            decoration: BoxDecoration(
              color: _courseColor(s).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '${s.startSection}-${s.endSection}节',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                color: _courseColor(s),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.courseName,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${_courseTime(s)} · ${s.teacher} · ${s.location}',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _courseTime(ScheduleItem item) {
    const fallback = {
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
    final start =
        controller.sectionTimes[item.startSection] ??
        fallback[item.startSection];
    final end =
        controller.sectionTimes[item.endSection] ?? fallback[item.endSection];
    if (start == null || end == null) return '时间未提供';
    return '${start.split('-').first}–${end.split('-').last}';
  }

  Color _courseColor(ScheduleItem s) {
    if (s.conflict) return AppTheme.danger;
    if (s.adjusted) return AppTheme.warning;
    return AppTheme.seed;
  }

  String _weekName(int weekday) {
    const names = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return names[weekday - 1];
  }
}

class _UpdateDownloadDialog extends StatefulWidget {
  const _UpdateDownloadDialog({required this.release});

  final AppRelease release;

  @override
  State<_UpdateDownloadDialog> createState() => _UpdateDownloadDialogState();
}

class _UpdateDownloadDialogState extends State<_UpdateDownloadDialog> {
  double _progress = 0;
  String? _error;
  String? _apkPath;
  bool _installPermissionRequested = false;

  @override
  void initState() {
    super.initState();
    _download();
  }

  Future<void> _download() async {
    setState(() {
      _error = null;
      _progress = 0;
    });
    try {
      final file = await AppUpdateService.download(widget.release, (value) {
        if (mounted) setState(() => _progress = value.clamp(0, 1));
      });
      if (!mounted) return;
      _apkPath = file.path;
      await _install();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _install() async {
    final path = _apkPath;
    if (path == null) return;
    try {
      final result = await AppUpdateService.install(File(path));
      if (!mounted) return;
      if (result == 'permission') {
        setState(() => _installPermissionRequested = true);
      } else if (result == 'installer') {
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) setState(() => _error = '无法打开安装程序：$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_error == null ? '正在更新' : '更新失败'),
      content: _error != null
          ? Text(_error!.replaceFirst('FormatException: ', ''))
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(
                  value: _apkPath == null ? _progress : null,
                ),
                const SizedBox(height: 12),
                Text(
                  _installPermissionRequested
                      ? '请允许“安装未知应用”，返回后点击继续安装。'
                      : _apkPath == null
                      ? '正在下载 ${(100 * _progress).toStringAsFixed(0)}%'
                      : '正在打开系统安装程序…',
                ),
              ],
            ),
      actions: [
        if (_error != null) ...[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
          FilledButton(onPressed: _download, child: const Text('重试')),
        ] else if (_installPermissionRequested)
          FilledButton(onPressed: _install, child: const Text('继续安装')),
      ],
    );
  }
}

class _PiePainter extends CustomPainter {
  final double fraction;
  final Color color;
  final Color track;

  _PiePainter({
    required this.fraction,
    required this.color,
    required this.track,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 5;
    final trackPaint = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);
    final sweep = 2 * math.pi * fraction.clamp(0.0, 1.0);
    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _PiePainter old) =>
      old.fraction != fraction || old.color != color;
}
