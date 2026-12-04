import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'data/app_controller.dart';
import 'data/data_source.dart';
import 'data/sync_engine.dart';
import 'services/update_status.dart';
import 'services/reminders.dart';
import 'screens/exams_screen.dart';
import 'screens/grades_screen.dart';
import 'screens/home_screen.dart';
import 'screens/schedule_screen.dart';
import 'theme/app_theme.dart';

final appNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SyncEngine.instance.setup();
  final controller = AppController(DemoDataSource());
  await controller.init();
  Reminders.instance.returnToRoot = () =>
      appNavigatorKey.currentState?.popUntil((route) => route.isFirst);
  Reminders.instance.init(controller);
  runApp(JluApp(controller: controller));
}

class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();
}

class JluApp extends StatelessWidget {
  const JluApp({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => MaterialApp(
        title: 'JLU 云教务',
        scrollBehavior: const _AppScrollBehavior(),
        navigatorKey: appNavigatorKey,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: controller.themeMode,
        builder: (context, child) {
          final scheme = Theme.of(context).colorScheme;
          final icons = scheme.brightness == Brightness.dark
              ? Brightness.light
              : Brightness.dark;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarIconBrightness: icons,
              systemNavigationBarIconBrightness: icons,
              systemNavigationBarColor: scheme.surface,
              systemNavigationBarContrastEnforced: false,
            ),
            child: child!,
          );
        },
        home: _Root(controller: controller),
      ),
    );
  }
}

class _Root extends StatefulWidget {
  const _Root({required this.controller});

  final AppController controller;

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> with WidgetsBindingObserver {
  AppController get controller => widget.controller;
  Timer? _examTick;

  void _scheduleExamTick() {
    _examTick?.cancel();
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        (controller.tabIndex != 0 && controller.tabIndex != 3)) {
      return;
    }
    final now = DateTime.now();
    final pending = controller.upcomingExams;
    if (pending.isEmpty &&
        (controller.tabIndex != 0 || controller.schedule.isEmpty)) {
      return;
    }
    var next = now
        .copyWith(second: 0, millisecond: 0, microsecond: 0)
        .add(const Duration(minutes: 1));
    for (final exam in pending) {
      for (final boundary in [exam.startsAt, exam.endsAt]) {
        if (boundary != null &&
            boundary.isAfter(now) &&
            boundary.isBefore(next)) {
          next = boundary;
        }
      }
    }
    _examTick = Timer(next.difference(now), () => setState(() {}));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    UpdateStatus.instance.check();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _examTick?.cancel();
    if (state == AppLifecycleState.resumed) {
      setState(() {});
      UpdateStatus.instance.check();
      Reminders.instance.refreshAccess().then(
        (_) => Reminders.instance.reschedule(),
      );
    }
  }

  @override
  void dispose() {
    _examTick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.loading) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (controller.error != null) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('加载失败：${controller.error}'),
              ),
            ),
          );
        }
        _scheduleExamTick();
        final pages = <Widget>[
          HomeScreen(controller: controller),
          GradesScreen(controller: controller),
          ScheduleScreen(controller: controller),
          ExamsScreen(controller: controller),
        ];
        return Scaffold(
          body: Stack(
            children: [
              // 常驻后台的隐藏同步 WebView（活动但不可见/不响应点击）
              Positioned.fill(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: 0,
                    child: WebViewWidget(
                      controller: SyncEngine.instance.controller,
                    ),
                  ),
                ),
              ),
              pages[controller.tabIndex],
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: controller.tabIndex,
            onDestinationSelected: controller.selectTab,
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: '首页',
              ),
              NavigationDestination(
                icon: Icon(Icons.assessment_outlined),
                selectedIcon: Icon(Icons.assessment),
                label: '成绩',
              ),
              NavigationDestination(
                icon: Icon(Icons.calendar_today_outlined),
                selectedIcon: Icon(Icons.calendar_today),
                label: '课表',
              ),
              NavigationDestination(
                icon: Icon(Icons.event_note_outlined),
                selectedIcon: Icon(Icons.event_note),
                label: '考试',
              ),
            ],
          ),
        );
      },
    );
  }
}
