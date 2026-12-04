import 'package:flutter/material.dart';

import '../data/app_controller.dart';
import '../data/sync_engine.dart';
import '../services/session_store.dart';
import 'login_screen.dart';

Future<void> refreshAcademicData(
  BuildContext context,
  AppController controller,
) async {
  final result = await SyncEngine.instance.refresh(controller);
  if (!context.mounted || result == SyncResult.cancelled) return;
  if (result == SyncResult.sessionExpired ||
      result == SyncResult.failed ||
      result == SyncResult.timedOut) {
    await _showRefreshFailure(
      context,
      controller,
      result == SyncResult.sessionExpired
          ? '登录已过期，请重新登录。'
          : result == SyncResult.timedOut
          ? '刷新超时，请检查网络或重新登录。'
          : '刷新失败，请检查网络或重新登录。',
    );
    return;
  }
  final summary = SyncEngine.instance.lastSummary;
  final text = summary == null
      ? '数据刷新完成'
      : '成绩 ${summary.gradeCount} 条 · 课表 ${summary.courseCount} 门 · 考试 ${summary.examCount} 场';
  final failed = summary?.failedCategories ?? const <String>[];
  if (failed.isNotEmpty) {
    await _showRefreshFailure(
      context,
      controller,
      '${failed.join('、')}获取失败，其余数据已更新。',
      partial: true,
    );
  } else {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('刷新完成：$text')));
  }
}

Future<void> _showRefreshFailure(
  BuildContext context,
  AppController controller,
  String reason, {
  bool partial = false,
}) async {
  final relogin = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(partial ? '部分数据未更新' : '刷新未完成'),
      content: Text('$reason\n${partial ? '未更新的数据保留原记录。' : '本地数据和原获取时间已保留。'}'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('重新登录'),
        ),
      ],
    ),
  );
  if (relogin == true && context.mounted)
    await _openRelogin(context, controller, '请重新完成教务认证');
}

Future<void> _openRelogin(
  BuildContext context,
  AppController controller,
  String reason,
) async {
  await SessionStore.clearCookies();
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(reason)));
  final refreshed = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('重新登录')),
        body: LoginScreen(controller: controller, forceLogin: true),
      ),
    ),
  );
  if (!context.mounted) return;
  if (refreshed == true) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('登录成功，数据已刷新')));
  }
}
