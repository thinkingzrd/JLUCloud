import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jlu_cloud/screens/credit_plan_screen.dart';
import 'package:jlu_cloud/models/credit_plan.dart';
import 'package:jlu_cloud/widgets/credit_plan_card.dart';

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'login_screen_test.dart' show FakeWebViewPlatform;

void main() {
  test('each plan has its own credit target, including missing values', () {
    final plans = CreditPlan.fromMessage('''[
      {"name":"主修","earned":"10.25","required":"12"},
      {"name":"辅修","earned":"8","required":"8"},
      {"name":"其他","earned":"9","required":"8"},
      {"name":"未发布","earned":"8","required":"--"}
    ]''');
    expect(plans[0].gapLabel(plans[0].requiredCredits), contains('还差 1.75 学分'));
    expect(plans[1].gapLabel(plans[1].requiredCredits), contains('已达标'));
    expect(plans[2].gapLabel(plans[2].requiredCredits), contains('已达标'));
    expect(plans[3].gapLabel(plans[3].requiredCredits), contains('数据不完整'));
    expect(CreditPlan.fromMessage('null'), isEmpty);
  });

  testWidgets(
    'expired sessions and individual term retries have distinct actions',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final platform = FakeWebViewPlatform();
      WebViewPlatform.instance = platform;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(600, 1400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(const MaterialApp(home: CreditPlanScreen()));
      await tester.pump();
      final web = platform.controllers.single;
      web.delegate.finished!(web.requests.single.uri.toString());
      void publish(bool expired) => web.message(
        jsonEncode([
          {
            'account': 'a',
            'planId': 'p',
            'token': 't',
            'name': '培养方案',
            'sessionExpired': expired,
            'groups': [
              {
                'id': 'g',
                'name': '就业创业指导',
                'courseState': expired ? 'expired' : 'partial',
                'termErrors': {
                  '2025-2026-2': 'timeout',
                  '2026-2027-2': 'failed',
                },
              },
            ],
          },
        ]),
      );
      publish(false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('就业创业指导'));
      await tester.pumpAndSettle();
      expect(find.text('2025-2026-2 学期 · 读取超时'), findsOneWidget);
      expect(find.text('2026-2027-2 学期 · 读取失败'), findsOneWidget);
      await tester.tap(find.text('重试该学期').first);
      expect(web.scripts.last, contains('"retryTerm":"2025-2026-2"'));
      publish(true);
      await tester.pumpAndSettle();
      expect(find.text('重新登录'), findsOneWidget);
      expect(find.text('重试该学期'), findsNothing);
    },
  );
  testWidgets('credit groups show the school figures for each plan', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final platform = FakeWebViewPlatform();
    WebViewPlatform.instance = platform;
    await tester.pumpWidget(const MaterialApp(home: CreditPlanScreen()));
    await tester.pump();
    final web = platform.controllers.single;
    web.delegate.finished!(web.requests.single.uri.toString());
    void publish(String state, List<Map<String, Object?>> groups) =>
        web.message(
          jsonEncode([
            {
              'name': '主修',
              'account': 'a',
              'planId': 'p',
              'required': 178,
              'groupState': state,
              'groups': groups,
            },
          ]),
        );
    publish('loading', []);
    await tester.pump();
    expect(find.text('正在读取学分组成…'), findsOneWidget);
    publish('ready', [
      {'name': '专业教育课程', 'earned': 2.5, 'required': 38},
      {'name': '通识教育课程', 'earned': 0, 'required': null},
    ]);
    await tester.pump();
    expect(find.text('专业教育课程'), findsOneWidget);
    expect(find.text('通识教育课程'), findsOneWidget);
    expect(find.text('已修 2.5 / 要求 38 · 还差 35.5 学分'), findsOneWidget);
    expect(find.text('已修 0 / 要求 — · 学分数据不完整'), findsOneWidget);
    publish('error', []);
    await tester.pump();
    expect(find.text('学分组成读取失败'), findsOneWidget);
    expect(find.text('178 学分'), findsNWidgets(2));
  });

  testWidgets(
    'in-progress credits count active courses once per module subtree',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final platform = FakeWebViewPlatform();
      WebViewPlatform.instance = platform;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(600, 1300);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(const MaterialApp(home: CreditPlanScreen()));
      await tester.pump();
      final web = platform.controllers.single;
      web.delegate.finished!(web.requests.single.uri.toString());
      Future<void> publish(Map<String, Object?> group) async {
        web.message(
          jsonEncode([
            {
              'name': '主修',
              'account': 'a',
              'planId': 'p',
              'earned': 4,
              'required': 12,
              'currentTerm': '2026-2027-1',
              'groupState': 'ready',
              'groups': [group],
            },
          ]),
        );
        await tester.pumpAndSettle();
      }

      const root = {'id': 'm', 'name': '专业教育', 'earned': 4, 'required': 12};
      Map<String, Object?> course(
        String code,
        String name,
        double? credits,
        String status,
      ) => {
        'code': code,
        'name': name,
        'credits': credits,
        'statuses': [status],
      };
      final shared = course('C1', '数据库', 2.5, '4');
      final pending = course('C2', '专业写作', 1, '4');
      final passed = course('C3', '计算基础', 4, '1');
      final future = {
        ...course('C4', '机器学习', 3, '2'),
        'terms': {'2026-2027-2': '3'},
      };
      final unweighted = course('C5', '实习', null, '4');
      final direct = course('C6', '项目实践', 2, '4');

      await publish({...root, 'courseState': 'idle'});
      expect(find.text('正在修读学分待核对'), findsOneWidget);
      expect(find.text('正在修读 0 学分'), findsNothing);
      await publish({
        ...root,
        'courseState': 'ready',
        'courses': [passed, future],
      });
      expect(find.text('正在修读 0 学分'), findsOneWidget);
      await publish({
        ...root,
        'courseState': 'ready',
        'courses': [unweighted],
      });
      expect(find.text('正在修读学分待核对'), findsOneWidget);
      await publish({
        ...root,
        'courseState': 'ready',
        'courses': [pending, unweighted],
      });
      expect(find.text('正在修读 至少 1 学分'), findsOneWidget);

      await publish({
        ...root,
        'courseState': 'ready',
        'courses': [shared, passed, direct],
        'children': [
          {
            'id': 'sub',
            'name': '选修',
            'earned': 0,
            'required': 5,
            'courseState': 'ready',
            'courses': [shared, pending, future],
          },
        ],
      });
      expect(find.text('已修 4 / 要求 12 · 还差 8 学分'), findsOneWidget);
      expect(find.text('正在修读 5.5 学分'), findsOneWidget);
      await tester.tap(find.text('专业教育'));
      await tester.pumpAndSettle();
      expect(find.text('已修 0 / 要求 5 · 还差 5 学分'), findsOneWidget);
      expect(find.text('正在修读 3.5 学分'), findsOneWidget);
    },
  );

  testWidgets('goals persist by verified user and plan, independent of names', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final platform = FakeWebViewPlatform();
    WebViewPlatform.instance = platform;
    Future<void> open() async {
      await tester.pumpWidget(const MaterialApp(home: CreditPlanScreen()));
      await tester.pump();
      final web = platform.controllers.last;
      web.delegate.finished!(web.requests.single.uri.toString());
    }

    Future<void> display(
      String? user,
      String? id, {
      String name = '同名方案',
      int school = 20,
    }) async {
      platform.controllers.last.message(
        jsonEncode([
          {
            'account': user,
            'planId': id,
            'name': name,
            'earned': 10,
            'required': school,
          },
        ]),
      );
      await tester.pumpAndSettle();
    }

    Future<void> edit() async {
      await tester.tap(find.text('设置个人目标'));
      await tester.pumpAndSettle();
    }

    Future<void> enter(String value) async {
      await tester.enterText(find.byType(TextFormField), value);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
    }

    await open();
    await display('student-A', 'major');
    await edit();
    await enter('-3');
    expect(find.textContaining('请输入大于 0'), findsOneWidget);
    await enter('12.5');
    expect(find.text('还差 2.5 学分'), findsOneWidget);
    expect(find.text('还差 10 学分'), findsOneWidget);

    await display('student-A', 'minor');
    expect(find.text('还差 10 学分'), findsNWidgets(2));
    await edit();
    await enter('9');
    expect(find.text('已达标'), findsOneWidget);
    await display('student-B', 'major');
    expect(find.text('还差 10 学分'), findsNWidgets(2));
    await edit();
    await enter('15');

    await tester.pumpWidget(const SizedBox());
    await open();
    await display('student-A', 'major', name: '更新后的方案名称', school: 22);
    expect(find.text('还差 12 学分'), findsOneWidget);
    expect(find.text('还差 2.5 学分'), findsOneWidget);
    await edit();
    await tester.tap(find.text('跟随学校要求'));
    await tester.pumpAndSettle();
    expect(find.text('还差 12 学分'), findsNWidgets(2));
    await display('student-B', 'major');
    expect(find.text('还差 5 学分'), findsOneWidget);
    await display('student-A', 'minor');
    expect(find.text('已达标'), findsOneWidget);

    await edit();
    await display('student-B', 'major');
    await enter('19');
    expect(find.text('还差 5 学分'), findsOneWidget);
    await display(null, 'major');
    expect(find.text('设置个人目标'), findsNothing);
    await display('student-A', null);
    expect(find.text('设置个人目标'), findsNothing);
  });

  testWidgets('two visible plans keep their own goal across reauthentication', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final platform = FakeWebViewPlatform();
    WebViewPlatform.instance = platform;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 1100);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const MaterialApp(home: CreditPlanScreen()));
    await tester.pump();
    final web = platform.controllers.single;
    final module = web.requests.single.uri.toString();
    String plans(String account) => jsonEncode([
      for (final name in ['主修', '辅修'])
        {
          'account': account,
          'planId': name,
          'name': name,
          'earned': 10,
          'required': name == '主修' ? 20 : 15,
        },
    ]);
    Finder cardText(String plan, String text) => find.descendant(
      of: find.widgetWithText(Card, plan),
      matching: find.text(text),
    );
    Future<void> navigate(String url) async {
      web.delegate.started!(url);
      web.delegate.finished!(url);
      await tester.pump();
    }

    Future<void> publish(String account) async {
      web.message(plans(account));
      await tester.pumpAndSettle();
    }

    await navigate(module);
    await publish('A');
    await tester.tap(cardText('主修', '设置个人目标'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '12.25');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(cardText('主修', '还差 2.25 学分'), findsOneWidget);
    expect(cardText('辅修', '还差 5 学分'), findsNWidgets(2));

    await navigate('https://cas.jlu.edu.cn/tpass/login');
    await publish('A');
    expect(find.text('学校网页'), findsOneWidget);
    expect(find.text('设置个人目标'), findsNothing);

    await navigate(module);
    await publish('B');
    expect(cardText('主修', '还差 10 学分'), findsNWidgets(2));
    await navigate(module);
    await publish('A');
    expect(cardText('主修', '还差 2.25 学分'), findsOneWidget);
    expect(cardText('辅修', '还差 5 学分'), findsNWidgets(2));
  });

  testWidgets(
    'opening a group requests only that group and shows its course history',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final platform = FakeWebViewPlatform();
      WebViewPlatform.instance = platform;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(600, 1200);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(const MaterialApp(home: CreditPlanScreen()));
      await tester.pump();
      final web = platform.controllers.single;
      web.delegate.finished!(web.requests.single.uri.toString());
      void publish(String state) => web.message(
        jsonEncode([
          {
            'account': 'qa',
            'planId': 'p',
            'token': 't',
            'currentTerm': '2026-2027-1',
            'name': '培养方案',
            'groups': [
              {
                'id': 'g',
                'name': '课组',
                'earned': 2,
                'required': 8,
                'courseState': state,
                'children': [
                  {
                    'id': 'sub',
                    'name': '子模块',
                    'earned': 2,
                    'required': 4,
                    'courseState': 'ready',
                    'children': [
                      {
                        'id': 'leaf',
                        'name': '必修课组',
                        'earned': 2,
                        'required': 2,
                        'courseState': 'ready',
                        'courses': [
                          {
                            'code': 'C2',
                            'name': '已修必修课',
                            'credits': 2,
                            'statuses': ['1'],
                            'terms': {'2025-2026-2': '1'},
                          },
                        ],
                      },
                    ],
                  },
                ],
                if (state == 'ready')
                  'courses': [
                    {
                      'code': 'C1',
                      'name': '后续选修课',
                      'credits': 2,
                      'statuses': ['2'],
                      'terms': {'2026-2027-2': '3'},
                    },
                  ],
              },
            ],
          },
        ]),
      );
      publish('idle');
      await tester.pumpAndSettle();
      await tester.tap(find.text('课组'));
      await tester.pumpAndSettle();
      expect(web.scripts.last, contains('"group":"g"'));
      expect(web.scripts.last, contains('"token":"t"'));
      publish('error');
      await tester.pumpAndSettle();
      await tester.tap(find.text('重试'));
      expect(web.scripts.last, contains('"group":"g"'));
      publish('ready');
      await tester.pumpAndSettle();
      expect(find.textContaining('还差 6 学分'), findsOneWidget);
      expect(find.text('待规划 · 1 门'), findsOneWidget);
      expect(find.text('本模块直属课程'), findsOneWidget);
      expect(find.text('已通过 · 1 门'), findsNothing);
      await tester.tap(find.text('待规划 · 1 门'));
      await tester.pumpAndSettle();
      expect(find.text('后续选修课'), findsOneWidget);
      await tester.tap(find.text('子模块'));
      await tester.pumpAndSettle();
      expect(find.textContaining('还差 2 学分'), findsOneWidget);
      expect(find.text('必修课组'), findsOneWidget);
      expect(find.text('已通过 · 1 门'), findsNothing);
      await tester.tap(find.text('必修课组'));
      await tester.pumpAndSettle();
      expect(find.text('已通过 · 1 门'), findsOneWidget);
      expect(find.text('已修必修课'), findsNothing);
      await tester.tap(find.text('已通过 · 1 门'));
      await tester.pumpAndSettle();
      expect(find.text('已修必修课'), findsOneWidget);
      expect(find.text('2025-2026-2 通过'), findsOneWidget);
      expect(find.text('后续选修课'), findsOneWidget);
      expect(find.textContaining('2026-2027-2 待选'), findsOneWidget);
    },
  );

  testWidgets(
    'progress groups show course details and put current choices first',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(500, 1400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const statusByCourse = {
        '算法实践': PlanCourseStatus.missed,
        '机器学习': PlanCourseStatus.awaitingExam,
        '计算机网络': PlanCourseStatus.studying,
        '操作系统': PlanCourseStatus.passed,
        '编译原理': PlanCourseStatus.selectable,
      };
      final group = CreditGroup('major', '专业课', 3, 12, [], [
        for (final entry in statusByCourse.entries)
          PlanCourse.fromMap({'name': entry.key, 'code': entry.value.name}),
      ], 'ready');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CreditPlanCard(
                plan: CreditPlan('主修', 3, 12, null, groups: [group]),
                personalTarget: null,
                onEdit: null,
                onRetry: () {},
                onExpand: (_) {},
                courseStatus: (course) => statusByCourse[course.name]!,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('专业课'));
      await tester.pumpAndSettle();
      expect(find.text('修读中 · 2 门'), findsOneWidget);
      expect(find.text('待规划 · 2 门'), findsOneWidget);
      expect(find.text('已通过 · 1 门'), findsOneWidget);
      expect(find.text('计算机网络'), findsOneWidget);
      expect(find.text('正在上课'), findsOneWidget);
      expect(find.text('机器学习'), findsOneWidget);
      expect(find.text('已结课 · 待考试'), findsOneWidget);
      expect(find.text('本轮待选'), findsOneWidget);
      expect(find.text('仅见往期开课记录'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('编译原理')).dy,
        lessThan(tester.getTopLeft(find.text('算法实践')).dy),
      );
      expect(find.text('操作系统'), findsNothing);
      await tester.tap(find.text('已通过 · 1 门'));
      await tester.pumpAndSettle();
      expect(find.text('操作系统'), findsOneWidget);
    },
  );

  testWidgets('same-name chains open once and stop at a branching group', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 1500);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final requests = <String>[];
    final waiting = PlanCourse.fromMap({
      'code': 'C1',
      'name': '编译原理',
      'statuses': ['3'],
      'terms': {'2026-2027-1': '3'},
    });
    final passed = PlanCourse.fromMap({
      'code': 'C1',
      'name': '编译原理',
      'statuses': ['1'],
      'terms': {'2025-2026-2': '1'},
    });
    Future<void> show(String middleState) async {
      final leaf = CreditGroup('leaf', '必修', 2, 4, [], [passed], 'ready');
      final middle = CreditGroup('middle', '必修', 2, 4, [leaf], [], middleState);
      final outer = CreditGroup(
        'outer',
        '必修',
        2,
        6,
        [middle],
        [waiting],
        'idle',
      );
      final branch = CreditGroup(
        'branch',
        '选修',
        0,
        8,
        [
          CreditGroup('same', '选修', 0, 4, [], [], 'ready'),
          CreditGroup('other', '跨学院', 0, 4, [], [], 'ready'),
        ],
        [],
        'ready',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CreditPlanCard(
                plan: CreditPlan('主修', 2, 14, null, groups: [outer, branch]),
                personalTarget: null,
                onEdit: null,
                onRetry: () {},
                onExpand: (g) => requests.add(g.id),
                courseStatus: (c) => c.status('2026-2027-1'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show('idle');
    await tester.tap(find.text('必修'));
    await tester.pumpAndSettle();
    expect(find.text('必修'), findsOneWidget);
    expect(requests, ['outer', 'middle']);
    expect(find.text('已通过 · 1 门'), findsOneWidget);
    await tester.tap(find.text('已通过 · 1 门'));
    await tester.pumpAndSettle();
    expect(find.text('编译原理'), findsOneWidget);
    expect(
      find.textContaining('2026-2027-1 待选 · 2025-2026-2 通过'),
      findsOneWidget,
    );
    expect(find.textContaining('还差 4 学分'), findsOneWidget);
    expect(find.textContaining('还差 2 学分'), findsOneWidget);
    await show('partial');
    await tester.tap(find.text('重试'));
    expect(requests.last, 'middle');
    await tester.tap(find.text('选修'));
    await tester.pumpAndSettle();
    expect(find.text('选修'), findsNWidgets(2));
    expect(find.text('跨学院'), findsOneWidget);
  });

  for (final base in [
    'https://iedu.jlu.edu.cn',
    'https://vpn.jlu.edu.cn/https/actualProxy',
  ]) {
    testWidgets('opens the academic plan through the saved route $base', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'jlu_login_base': base});
      final platform = FakeWebViewPlatform();
      WebViewPlatform.instance = platform;
      await tester.pumpWidget(const MaterialApp(home: CreditPlanScreen()));
      await tester.pump();
      final controller = platform.controllers.single;
      final uri = controller.requests.single.uri;
      expect(uri.toString(), startsWith('$base/jwapp/sys/xywccx/'));
      controller.delegate.finished!('https://cas.jlu.edu.cn/tpass/login');
      controller.message('[{"earned":9,"required":10}]');
      await tester.pump();
      expect(controller.scripts, isEmpty);
      expect(find.text('学校网页'), findsOneWidget);
      controller.delegate.finished!(uri.toString());
      controller.message('[{"name":"示例方案","earned":9,"required":10}]');
      await tester.pump();
      expect(find.text('示例方案'), findsOneWidget);
      expect(find.text('还差 1 学分'), findsNWidgets(2));
      await tester.tap(find.text('教务原页'));
      await tester.pump();
      expect(find.text('学校网页'), findsOneWidget);
    });
  }
}
