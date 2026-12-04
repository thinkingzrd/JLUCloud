import 'package:flutter/material.dart';

import '../data/app_controller.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'academic_refresh.dart';

class ExamsScreen extends StatelessWidget {
  const ExamsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final undated = controller.exams.where((e) => !e.hasPublishedDate).toList();
    final pending = controller.upcomingExams;
    final ongoing = pending.where((exam) => exam.inProgressAt(now)).toList();
    final upcoming = pending.where((exam) => !exam.inProgressAt(now)).toList();
    final finished = controller.exams.where((e) => e.finished).toList()
      ..sort((a, b) => b.endsAt.compareTo(a.endsAt));

    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final title = const Text(
                  '考试安排',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                );
                final refresh = controller.hasRealData
                    ? IconButton(
                        tooltip: '刷新教务数据',
                        icon: const Icon(Icons.refresh),
                        onPressed: controller.syncing
                            ? null
                            : () => refreshAcademicData(context, controller),
                      )
                    : const SizedBox.shrink();
                final picker = SemesterPicker(
                  semesters: controller.semesters,
                  selected: controller.currentSemester,
                  onChanged: controller.selectSemester,
                );
                if (constraints.maxWidth <
                    MediaQuery.textScalerOf(context).scale(14) * 26) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(child: title),
                          refresh,
                        ],
                      ),
                      picker,
                    ],
                  );
                }
                return Row(
                  children: [
                    title,
                    const Spacer(),
                    refresh,
                    Flexible(flex: 3, child: picker),
                  ],
                );
              },
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                if (controller.examsAreStale(controller.currentSemester?.id))
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text('考试安排未更新，下方显示上次保存的记录。'),
                  ),
                if (ongoing.isNotEmpty) ...[
                  _sectionTitle(context, '进行中 ${ongoing.length} 场'),
                  for (final e in ongoing) _examCard(context, e),
                ],
                if (upcoming.isEmpty && ongoing.isEmpty && undated.isEmpty)
                  const EmptyState(text: '当前学期暂无待考安排')
                else if (upcoming.isNotEmpty) ...[
                  _sectionTitle(context, '待考 ${upcoming.length} 场'),
                  for (final e in upcoming) _examCard(context, e),
                ],
                if (undated.isNotEmpty) ...[
                  _sectionTitle(context, '日期待定 ${undated.length} 场'),
                  for (final e in undated) _examCard(context, e),
                ],
                if (finished.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _sectionTitle(context, '已结束 ${finished.length} 场'),
                  for (final e in finished)
                    _examCard(context, e, finished: true),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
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

  Widget _examCard(BuildContext context, Exam e, {bool finished = false}) {
    final scheme = Theme.of(context).colorScheme;
    final color = finished ? scheme.outline : AppTheme.accent;
    final details = [
      if (e.location.isNotEmpty) e.location,
      if (e.seat.isNotEmpty) '座位 ${e.seat}',
    ].join(' · ');

    final date = _formatDate(e.date);
    final time = e.time.trim();
    final when = e.hasPublishedDate
        ? (time.startsWith(date)
              ? time
              : [date, if (time.isNotEmpty) time].join('  '))
        : ['考试日期待公布', if (time.isNotEmpty) time].join(' · ');
    final status = finished
        ? Text(
            '已结束',
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          )
        : e.hasPublishedDate
        ? ExamCountdown(exam: e)
        : null;
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 5,
                height: 48,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.courseName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      when,
                      style: TextStyle(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (details.isNotEmpty)
                      Text(
                        details,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    if (status != null && large)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: status,
                      ),
                  ],
                ),
              ),
              if (status != null && !large)
                Padding(padding: const EdgeInsets.only(left: 8), child: status),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime d) => '${d.year}-${_p(d.month)}-${_p(d.day)}';

  String _p(int v) => v.toString().padLeft(2, '0');
}
