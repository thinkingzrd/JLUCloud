import 'package:flutter/material.dart';

import '../data/app_controller.dart';
import '../models/models.dart';
import '../services/course_appearance.dart';

class CourseDetailsSheet extends StatelessWidget {
  const CourseDetailsSheet({
    super.key,
    required this.controller,
    required this.item,
  });
  final AppController controller;
  final ScheduleItem item;
  Future<void> _pickColor(BuildContext context) async {
    final chosen = await showModalBottomSheet<Color>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '课程颜色',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final color in CourseAppearance.palette)
                      InkWell(
                        onTap: () => Navigator.pop(sheet, color),
                        borderRadius: BorderRadius.circular(24),
                        child: CircleAvatar(
                          radius: 23,
                          backgroundColor: color,
                          child: const Icon(
                            Icons.palette_outlined,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (chosen == null) return;
    try {
      await CourseAppearance.instance.setColor(
        controller.currentSemester?.id ?? '',
        item.courseName,
        chosen,
      );
    } catch (_) {
      if (context.mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('颜色保存失败，请重试')));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: CourseAppearance.instance,
    builder: (context, _) {
      final color = CourseAppearance.instance.color(
        controller.currentSemester?.id ?? '',
        item.courseName,
      );
      final occurrences =
          controller.schedule
              .where((x) => x.courseIdentity == item.courseIdentity)
              .toList()
            ..sort(
              (a, b) => a.weekday == b.weekday
                  ? a.startSection.compareTo(b.startSection)
                  : a.weekday.compareTo(b.weekday),
            );
      const days = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .8,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.courseName,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        item.teacher.isEmpty ? '教师未提供' : item.teacher,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () => _pickColor(context),
                        icon: const Icon(Icons.palette_outlined),
                        label: const Text('更换课程颜色'),
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          backgroundColor: Colors.white.withValues(alpha: .12),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        controller.currentSemester?.label ?? '本学期安排',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 12),
                      for (final course in occurrences)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${days[course.weekday.clamp(1, 7) - 1]} · 第${course.startSection}–${course.endSection}节',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '时间  ${sectionTime(controller.sectionTimes, course.startSection).split('-').first}–${sectionTime(controller.sectionTimes, course.endSection).split('-').last}',
                                ),
                                Text(
                                  '教室  ${course.location.isEmpty ? '未提供' : course.location}',
                                ),
                                Text(
                                  '教师  ${course.teacher.isEmpty ? '未提供' : course.teacher}',
                                ),
                                Text(
                                  '周次  ${course.weeks.isEmpty ? '未提供' : course.weeks}',
                                ),
                                if (course.kind != null)
                                  Text('课程类型  ${course.kind!.label}'),
                                if (course.adjusted || course.conflict)
                                  Text(
                                    [
                                      if (course.adjusted) '已调课',
                                      if (course.conflict) '时间冲突',
                                    ].join(' · '),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('关闭'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
