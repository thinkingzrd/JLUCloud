import 'package:flutter/material.dart';

import '../models/credit_plan.dart';

class CreditPlanCard extends StatelessWidget {
  const CreditPlanCard({
    super.key,
    required this.plan,
    required this.personalTarget,
    required this.onEdit,
    required this.onRetry,
    required this.onExpand,
    this.onRetryTerm,
    required this.courseStatus,
  });

  final CreditPlan plan;
  final double? personalTarget;
  final VoidCallback? onEdit;
  final VoidCallback onRetry;
  final ValueChanged<CreditGroup> onExpand;
  final void Function(CreditGroup, String)? onRetryTerm;
  final PlanCourseStatus Function(PlanCourse) courseStatus;

  @override
  Widget build(BuildContext context) {
    final target = personalTarget ?? plan.requiredCredits;
    final text = Theme.of(context).textTheme;
    String amount(double? value) =>
        value == null ? '—' : CreditPlan.format(value);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(plan.name, style: text.titleMedium),
            const SizedBox(height: 8),
            Text('已获 ${amount(plan.earned)} 学分', style: text.titleLarge),
            const Divider(height: 24),
            Table(
              columnWidths: const {
                0: FlexColumnWidth(1.2),
                1: FlexColumnWidth(),
                2: FlexColumnWidth(1.5),
              },
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                for (final (label, credits) in [
                  ('学校要求', plan.requiredCredits),
                  ('个人目标', target),
                ])
                  TableRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(label),
                      ),
                      Text('${amount(credits)} 学分'),
                      Text(plan.gapLabel(credits), textAlign: TextAlign.end),
                    ],
                  ),
              ],
            ),
            if (plan.goalKey == null)
              const Text('暂未识别账号或方案，个人目标仅显示学校要求。')
            else
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (personalTarget == null) const Text('个人目标默认跟随学校要求'),
                  TextButton(onPressed: onEdit, child: const Text('设置个人目标')),
                ],
              ),
            const Divider(height: 24),
            Text('学分组成', style: text.titleMedium),
            const SizedBox(height: 8),
            if (plan.loadingGroups)
              const Text('正在读取学分组成…')
            else if (plan.groupsFailed)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('学分组成读取失败'),
                  TextButton(onPressed: onRetry, child: const Text('重试')),
                ],
              )
            else if (plan.groups.isEmpty)
              Text(plan.sessionExpired ? '登录后可读取学分组成' : '教务暂未提供分项学分')
            else
              for (final group in plan.groups)
                _CreditGroupTile(
                  key: ValueKey(group.id.isEmpty ? group.name : group.id),
                  group: group,
                  onExpand: onExpand,
                  onRetryTerm: onRetryTerm,
                  courseStatus: courseStatus,
                  currentTerm: plan.currentTerm,
                ),
          ],
        ),
      ),
    );
  }
}

class _CreditGroupTile extends StatelessWidget {
  const _CreditGroupTile({
    super.key,
    required this.group,
    required this.onExpand,
    this.onRetryTerm,
    required this.courseStatus,
    required this.currentTerm,
    this.depth = 0,
  });
  final int depth;
  final CreditGroup group;
  final String? currentTerm;
  final ValueChanged<CreditGroup> onExpand;
  final void Function(CreditGroup, String)? onRetryTerm;
  final PlanCourseStatus Function(PlanCourse) courseStatus;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    String amount(double? n) => n == null ? '—' : CreditPlan.format(n);
    final levels = [group];
    var last = group;
    while (last.children.length == 1 &&
        last.children.single.name == group.name) {
      last = last.children.single;
      levels.add(last);
    }
    final courses = PlanCourse.distinctCourses(levels.expand((g) => g.courses));
    final byStatus = <PlanCourseStatus, List<PlanCourse>>{};
    for (final course in courses) {
      byStatus.putIfAbsent(courseStatus(course), () => []).add(course);
    }
    final sections = <CourseProgress, List<(PlanCourse, PlanCourseStatus)>>{};
    for (final status in PlanCourseStatus.values) {
      for (final course in byStatus[status] ?? const <PlanCourse>[]) {
        sections.putIfAbsent(status.progress, () => []).add((course, status));
      }
    }
    // Keep any current offering first, even when a past attempt also needs review.
    final planning = sections[CourseProgress.planning];
    bool thisRound(PlanCourse course, PlanCourseStatus status) =>
        status == PlanCourseStatus.selectable ||
        course.terms[currentTerm] == '3';
    if (planning != null) {
      sections[CourseProgress.planning] = [
        ...planning.where((row) => thisRound(row.$1, row.$2)),
        ...planning.where((row) => !thisRound(row.$1, row.$2)),
      ];
    }
    final states = levels.map((g) => g.courseState).toSet();
    final creditLines = {
      for (final g in levels)
        '已修 ${amount(g.earned)} / 要求 ${amount(g.requiredCredits)} · ${g.progress}',
    };
    final branches = <Widget>[
      for (final child in last.children)
        _CreditGroupTile(
          key: ValueKey(child.id),
          group: child,
          depth: depth + 1,
          onExpand: onExpand,
          onRetryTerm: onRetryTerm,
          courseStatus: courseStatus,
          currentTerm: currentTerm,
        ),
      if (states.contains('loading'))
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('正在读取课程…'),
        ),
      for (final level in levels)
        if (level.courseState == 'history')
          Text(
            level.retryTerm == null
                ? '正在核对各学期的选课记录…'
                : '正在重试 ${level.retryTerm} 学期…',
          ),
      for (final level in levels.where((g) => g.courseState == 'partial'))
        for (final e in level.termErrors.entries)
          Row(
            children: [
              Expanded(
                child: Text(
                  '${e.key} 学期 · ${e.value == 'timeout' ? '读取超时' : '读取失败'}',
                ),
              ),
              TextButton(
                onPressed: onRetryTerm == null
                    ? null
                    : () => onRetryTerm!(level, e.key),
                child: const Text('重试该学期'),
              ),
            ],
          ),
      if (states.contains('error') ||
          levels.any((g) => g.courseState == 'partial' && g.termErrors.isEmpty))
        Row(
          children: [
            Expanded(
              child: Text(
                states.contains('partial') ? '部分学期的选课记录未能读取' : '课程读取失败',
              ),
            ),
            TextButton(
              onPressed: () {
                for (final level in levels) {
                  if (level.courseState == 'error' ||
                      (level.courseState == 'partial' &&
                          level.termErrors.isEmpty)) {
                    onExpand(level);
                  }
                }
              },
              child: const Text('重试'),
            ),
          ],
        ),
      if (states.length == 1 &&
          states.contains('ready') &&
          last.children.isEmpty &&
          courses.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('教务未列出该模块的课程'),
        ),
      if (last.children.isNotEmpty && courses.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('本模块直属课程', style: text.labelLarge),
        ),
      for (final progress in CourseProgress.values)
        if (sections[progress] case final rows?)
          ExpansionTile(
            key: ValueKey(progress),
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsetsDirectional.only(start: 8),
            initiallyExpanded:
                progress != CourseProgress.passed &&
                last.children.isEmpty &&
                courses.length <= 8,
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            title: Text(
              '${progress.label} · ${rows.length} 门',
              style: text.titleSmall?.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            children: [
              for (final (course, status) in rows)
                _PlanCourseRow(
                  course: course,
                  status: status,
                  currentTerm: currentTerm,
                ),
            ],
          ),
    ];
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: EdgeInsets.zero,
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      title: Text(
        group.name,
        style: text.titleMedium?.copyWith(
          fontSize: depth == 0
              ? 22
              : depth == 1
              ? 18
              : 16,
          fontWeight: depth == 0 ? FontWeight.w700 : FontWeight.w600,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              creditLines.first,
              for (final line in creditLines.skip(1)) '课组：$line',
            ].join('\n'),
          ),
          Text(
            group.activeCreditLabel(courseStatus),
            style: text.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ],
      ),
      onExpansionChanged: (open) {
        if (open) {
          for (final level in levels.where((g) => g.courseState == 'idle')) {
            onExpand(level);
          }
        }
      },
      children: [
        for (final (index, child) in branches.indexed)
          CustomPaint(
            key: child.key,
            painter: _TreeGuide(
              color: Theme.of(context).colorScheme.outlineVariant,
              last: index == branches.length - 1,
              rtl: Directionality.of(context) == TextDirection.rtl,
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 18),
              child: child,
            ),
          ),
      ],
    );
  }
}

class _TreeGuide extends CustomPainter {
  const _TreeGuide({
    required this.color,
    required this.last,
    required this.rtl,
  });
  final Color color;
  final bool last;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.25;
    final x = rtl ? size.width - 4 : 4.0;
    final joint = size.height.clamp(0.0, 24.0);
    canvas.drawLine(Offset(x, 0), Offset(x, last ? joint : size.height), paint);
    canvas.drawLine(
      Offset(x, joint),
      Offset(x + (rtl ? -10 : 10), joint),
      paint,
    );
  }

  @override
  bool shouldRepaint(_TreeGuide old) =>
      old.color != color || old.last != last || old.rtl != rtl;
}

class _PlanCourseRow extends StatelessWidget {
  const _PlanCourseRow({
    required this.course,
    required this.status,
    required this.currentTerm,
  });

  final PlanCourse course;
  final PlanCourseStatus status;
  final String? currentTerm;

  String get statusLabel {
    final term = currentTerm;
    if (term == null) return status.label;
    if (status == PlanCourseStatus.future) {
      final futureTerms =
          course.terms.keys
              .where((t) => t.compareTo(term) > 0 && course.terms[t] == '3')
              .toList()
            ..sort();
      if (futureTerms.isNotEmpty) return '${futureTerms.first} 待选';
    }
    if (status.progress == CourseProgress.planning &&
        status != PlanCourseStatus.selectable &&
        course.terms[term] == '3') {
      return '本轮待选 · ${status.label}';
    }
    return status.label;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = statusLabel;
    final history = course.termSummary;
    final details = [
      if (course.credits != null) '${CreditPlan.format(course.credits!)} 学分',
      if (course.code.isNotEmpty) course.code,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(course.name, style: theme.textTheme.bodyMedium),
              if (status != PlanCourseStatus.passed)
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
            ],
          ),
          if (details.isNotEmpty)
            Text(details, style: theme.textTheme.bodySmall),
          if (history.isNotEmpty && history != label)
            Text(history, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// A null dialog result is cancellation; a null target restores the school goal.
Future<({double? target})?> editCreditTarget(
  BuildContext context,
  CreditPlan plan,
  double? saved,
) {
  final initial = saved ?? plan.requiredCredits;
  var input = initial == null ? '' : CreditPlan.format(initial);
  final form = GlobalKey<FormState>();
  return showDialog<({double? target})>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('设置个人目标'),
      content: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(plan.name),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: input,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: '目标学分'),
              onChanged: (value) => input = value.trim(),
              validator: (value) {
                final s = value?.trim() ?? '';
                final n = double.tryParse(s);
                return RegExp(r'^(?:\d+(?:\.\d{1,2})?|\.\d{1,2})$')
                            .hasMatch(s) &&
                        n != null &&
                        n.isFinite &&
                        n > 0
                    ? null
                    : '请输入大于 0 的学分，最多两位小数';
              },
            ),
          ],
        ),
      ),
      actions: [
        if (saved != null)
          TextButton(
            onPressed: () =>
                Navigator.pop<({double? target})>(context, (target: null)),
            child: const Text('跟随学校要求'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) {
              Navigator.pop<({double? target})>(context, (
                target: double.parse(input),
              ));
            }
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
}
