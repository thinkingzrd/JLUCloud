import 'package:flutter/material.dart';

import '../data/app_controller.dart';
import '../services/app_update_service.dart';
import 'reminder_settings_screen.dart';

const String kAppVersion = AppUpdateService.currentVersionName;

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final loggedIn = controller.hasRealData;
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _sectionTitle(context, '外观'),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) => SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('跟随系统')),
                    ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
                  ],
                  selected: {controller.themeMode},
                  onSelectionChanged: (s) => controller.setThemeMode(s.first),
                  showSelectedIcon: false,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          _sectionTitle(context, '提醒'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.notifications_outlined),
              title: const Text('通知提醒'),
              subtitle: const Text('上课、考试、明日课程、数据与版本'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const ReminderSettingsScreen(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          _sectionTitle(context, '关于'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('版本'),
                  trailing: Text(
                    kAppVersion,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
                const Divider(height: 1),
                const ListTile(
                  leading: Icon(Icons.school_outlined),
                  title: Text('JLU 云教务'),
                  subtitle: Text('非官方的小工具，数据来自吉林大学教务系统，仅供本人参考使用。'),
                ),
              ],
            ),
          ),
          if (loggedIn) ...[
            const SizedBox(height: 24),
            _sectionTitle(context, '账号'),
            Card(
              child: ListTile(
                leading: Icon(Icons.logout, color: scheme.error),
                title: Text('退出登录', style: TextStyle(color: scheme.error)),
                subtitle: const Text('清除本地保存的成绩 / 课表 / 考试数据'),
                onTap: () {
                  controller.logout();
                  Navigator.of(context).pop();
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
