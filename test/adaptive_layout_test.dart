import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:jlu_cloud/services/gpa.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jlu_cloud/data/app_controller.dart';
import 'package:jlu_cloud/data/data_source.dart';
import 'package:jlu_cloud/models/models.dart';
import 'package:jlu_cloud/models/credit_plan.dart';
import 'package:jlu_cloud/screens/home_screen.dart';
import 'package:jlu_cloud/screens/grades_screen.dart';
import 'package:jlu_cloud/screens/exams_screen.dart';
import 'package:jlu_cloud/screens/schedule_screen.dart';
import 'package:jlu_cloud/screens/settings_screen.dart';
import 'package:jlu_cloud/screens/reminder_settings_screen.dart';
import 'package:jlu_cloud/widgets/course_details_sheet.dart';
import 'package:jlu_cloud/screens/calculator_screen.dart';
import 'package:jlu_cloud/theme/app_theme.dart';
import 'package:jlu_cloud/widgets/credit_plan_card.dart';

void main() {
  for (final size in [
    const Size(320, 690),
    const Size(393, 852),
    const Size(780, 360),
  ]) {
    for (final scale in [1.0, 1.5, 2.0]) {
      for (final screen in [
        '首页',
        '成绩',
        '课表',
        '考试',
        '设置',
        '计算',
        '学分',
        '课程详情',
        '提醒',
        '目标反推',
      ]) {
        testWidgets('$screen ${size.width} x$scale', (tester) async {
          SharedPreferences.setMockInitialValues({});
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final demo = DemoDataSource(), app = AppController(DemoDataSource());
          final current = await demo.loadCurrentSemester();
          final grades = await demo.loadGrades();
          app.applyAllRealData(
            grades: grades,
            current: current,
            allSemesters: await demo.loadSemesters(),
            scheduleBySemester: {
              current.id: await demo.loadSchedule(current.id),
            },
            examsBySemester: {
              current.id: [
                Exam(
                  courseName: '数据结构与算法设计（双语）',
                  date: DateTime.now().add(const Duration(days: 2)),
                  time: '08:00-10:00',
                  seat: '123',
                  location: '前卫南区第三教室',
                ),
              ],
            },
            name: '课程测试同学',
          );
          app.showStats = true;
          final plan = CreditPlan.fromMessage(
            '[{"name":"软件工程（卓越计划）","account":"A","planId":"1","earned":110.5,"required":178,"groups":[{"id":"g","name":"专业教育课程","required":38,"earned":2}]}]',
          ).single;
          final sample = (await demo.loadSchedule(current.id)).first;
          final page = switch (screen) {
            '课程详情' => CourseDetailsSheet(controller: app, item: sample),
            '提醒' => const ReminderSettingsScreen(),
            '目标反推' => CalculatorScreen(controller: app),
            '首页' => HomeScreen(controller: app),
            '成绩' => GradesScreen(controller: app),
            '课表' => ScheduleScreen(controller: app),
            '考试' => ExamsScreen(controller: app),
            '设置' => SettingsScreen(controller: app),
            '计算' => CalculatorScreen(controller: app),
            _ => SingleChildScrollView(
              child: CreditPlanCard(
                plan: plan,
                personalTarget: null,
                onEdit: () {},
                onRetry: () {},
                onExpand: (_) {},
                courseStatus: (c) => c.status(current.id),
              ),
            ),
          };
          await tester.pumpWidget(
            MaterialApp(
              theme: scale == 1.5 ? AppTheme.dark() : AppTheme.light(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Scaffold(body: page),
            ),
          );
          await tester.pumpAndSettle();
          if (screen == '成绩') {
            final score = find.text(formatScore2(app.overall.weightedScore));
            await tester.scrollUntilVisible(
              score,
              120,
              scrollable: find
                  .byWidgetPredicate(
                    (w) =>
                        w is Scrollable &&
                        w.axisDirection == AxisDirection.down,
                  )
                  .first,
            );
            await tester.pumpAndSettle();
            final text = tester.renderObject<RenderParagraph>(score);
            final boxes = text.getBoxesForSelection(
              TextSelection(
                baseOffset: 0,
                extentOffset: text.text.toPlainText().length,
              ),
            );
            expect(
              boxes.map((box) => box.top).toSet(),
              hasLength(1),
              reason: '加权均分应在同一行完整显示',
            );
          }
          if (screen == '目标反推') {
            await tester.tap(find.text('目标反推'));
            await tester.pumpAndSettle();
          }
          final lists = find.byType(Scrollable);
          if (lists.evaluate().isNotEmpty) {
            final v = lists
                .evaluate()
                .where(
                  (e) =>
                      (e.widget as Scrollable).axisDirection ==
                      AxisDirection.down,
                )
                .firstOrNull;
            if (v != null) {
              final scroll = (v as StatefulElement).state as ScrollableState;
              for (int i = 0; i < 4; i++) {
                scroll.position.jumpTo(
                  (scroll.position.pixels + size.height * .65).clamp(
                    0,
                    scroll.position.maxScrollExtent,
                  ),
                );
                await tester.pumpAndSettle();
              }
            }
          }
        });
      }
    }
  }
}
