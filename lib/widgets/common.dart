import 'package:flutter/material.dart';

import '../models/models.dart';

/// 共享的课程筛选下拉（全部 / 必修(不含军事/体育) / 必修+限选(不含军事/体育)）。
class GradeFilterPicker extends StatelessWidget {
  final GradeFilter value;
  final ValueChanged<GradeFilter> onChanged;

  const GradeFilterPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.filter_list, size: 16, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Flexible(
              child: DropdownButtonHideUnderline(
                child: DropdownButton<GradeFilter>(
                  isExpanded: true,
                  itemHeight: null,
                  selectedItemBuilder: (_) => [
                    for (final m in GradeFilter.values)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          m.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  value: value,
                  dropdownColor: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                  isDense: true,
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  items: [
                    for (final m in GradeFilter.values)
                      DropdownMenuItem(value: m, child: Text(m.label)),
                  ],
                  onChanged: (m) {
                    if (m != null) onChanged(m);
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 渐变顶部卡片头。
class GradientHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final List<Color> colors;

  const GradientHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.colors = const [Color(0xFF1B6EC2), Color(0xFF23B5AF)],
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: colors.first.withValues(alpha: 0.30),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.9),
                      fontSize: 13,
                    ),
                  ),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 统计小卡。
class StatCard extends StatelessWidget {
  final bool compact;
  final String label;
  final String value;
  final String? hint;
  final IconData icon;
  final Color color;

  const StatCard({
    super.key,
    this.compact = false,
    required this.label,
    required this.value,
    this.hint,
    required this.icon,
    this.color = const Color(0xFF1B6EC2),
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: EdgeInsets.all(compact ? 10 : 16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(compact ? 5 : 7),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: compact ? 16 : 18),
              ),
              const Spacer(),
            ],
          ),
          SizedBox(height: compact ? 6 : 14),
          Text(
            value,
            style: TextStyle(
              fontSize: compact ? 21 : 24,
              fontWeight: FontWeight.w800,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
          if (hint != null) ...[
            const SizedBox(height: 4),
            Text(hint!, style: TextStyle(fontSize: 11, color: scheme.outline)),
          ],
        ],
      ),
    );
  }
}

/// 用于标记（通过/挂科/必修/限选等）的小圆角标签。
class SubjectTag extends StatelessWidget {
  final String text;
  final Color color;

  const SubjectTag({super.key, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// 空态提示。
class EmptyState extends StatelessWidget {
  final String text;
  const EmptyState({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          text,
          style: TextStyle(color: Theme.of(context).colorScheme.outline),
        ),
      ),
    );
  }
}

/// 学期选择下拉。
class SemesterPicker extends StatelessWidget {
  final bool compact;
  final List<Semester> semesters;
  final Semester? selected;
  final ValueChanged<Semester> onChanged;

  const SemesterPicker({
    super.key,
    this.compact = false,
    required this.semesters,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 14,
        vertical: compact ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<Semester>(
          isExpanded: true,
          itemHeight: null,
          selectedItemBuilder: (_) => [
            for (final s in semesters)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  s.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          value: selected,
          isDense: true,
          borderRadius: BorderRadius.circular(16),
          dropdownColor: scheme.surfaceContainerHigh,
          style: TextStyle(
            color: scheme.onSurface,
            fontSize: compact ? 12 : 14,
            fontWeight: FontWeight.w600,
          ),
          items: semesters
              .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }
}

/// 首页和考试列表使用相同的开考倒计时。
class ExamCountdown extends StatelessWidget {
  const ExamCountdown({super.key, required this.exam});

  final Exam exam;

  @override
  Widget build(BuildContext context) {
    final remaining = exam.startsAt?.difference(DateTime.now());
    final countingDown = remaining != null && remaining > Duration.zero;
    final minutes = remaining == null
        ? 0
        : (remaining.inMicroseconds / Duration.microsecondsPerMinute).ceil();
    final label = remaining == null
        ? '时间待定'
        : countingDown
        ? '${minutes ~/ 1440}天${minutes ~/ 60 % 24}时${minutes % 60}分'
        : '已开考';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.w800,
            fontSize: 15,
          ),
        ),
        if (countingDown)
          Text(
            '剩余',
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.outline,
            ),
          ),
      ],
    );
  }
}
