import 'package:flutter/material.dart';

import '../data/app_controller.dart';
import '../models/models.dart';
import '../services/gpa.dart';
import '../services/grade_calculator.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'calculator_screen.dart';
import 'academic_refresh.dart';
import 'credit_plan_screen.dart';

class GradesScreen extends StatefulWidget {
  const GradesScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<GradesScreen> createState() => _GradesScreenState();
}

class _GradesScreenState extends State<GradesScreen> {
  String? _semesterId; // null = 全部
  GradeFilter _filter = GradeFilter.all;
  final TextEditingController _searchCtl = TextEditingController();
  String _query = '';

  AppController get c => widget.controller;

  List<Grade> get _filtered {
    var list = _semesterId == null
        ? [...c.effectiveGrades, ...c.grades.where((g) => !g.hasReportedScore)]
        : c.gradesForSemester(_semesterId!);
    list = list.where(_filter.test).toList();
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where((g) => g.courseName.toLowerCase().contains(q)).toList();
    }
    return list;
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () =>
            c.hasRealData ? refreshAcademicData(context, c) : c.init(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Row(
              children: [
                const Text(
                  '成绩',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
                const Spacer(),
                TextButton.icon(
                  icon: const Icon(Icons.calculate_outlined),
                  label: const Text('计算'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => Scaffold(
                        appBar: AppBar(title: const Text('计算')),
                        body: ListenableBuilder(
                          listenable: c,
                          builder: (_, _) => CalculatorScreen(controller: c),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.school_outlined),
              title: const Text('培养方案学分'),
              subtitle: const Text('查看已获学分与培养方案要求'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => CreditPlanScreen(controller: c),
                ),
              ),
            ),
            _filterChips(),
            const SizedBox(height: 8),
            GradeFilterPicker(
              value: _filter,
              onChanged: (m) => setState(() => _filter = m),
            ),
            const SizedBox(height: 12),
            _searchField(context),
            const SizedBox(height: 12),
            _summary(context),
            const SizedBox(height: 16),
            if (_filtered.isEmpty)
              const EmptyState(text: '该学期暂无成绩记录')
            else
              ..._groupedList(context),
          ],
        ),
      ),
    );
  }

  Widget _searchField(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TextField(
      controller: _searchCtl,
      onChanged: (v) => setState(() => _query = v),
      decoration: InputDecoration(
        hintText: '搜索课程名称',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.clear),
                onPressed: () {
                  _searchCtl.clear();
                  setState(() => _query = '');
                },
              ),
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _filterChips() {
    final chips = <Widget>[
      _chip('全部', null),
      for (final s in c.semesters) _chip(s.label, s.id),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: chips),
    );
  }

  Widget _chip(String label, String? id) {
    final selected = _semesterId == id;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => setState(() => _semesterId = id),
      ),
    );
  }

  Widget _summary(BuildContext context) {
    final included = GradeCalculator.effective(_filtered);
    final res = GradeCalculator.summarize(_filtered);
    final credit = GradeCalculator.earnedCredits(_filtered);
    final failed = GradeCalculator.failedCount(_filtered);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                // Android scales text nonlinearly. Measure at the value's font size.
                final cellWidth =
                    MediaQuery.textScalerOf(context).scale(20) * 4;
                final count = constraints.maxWidth >= 4 * cellWidth
                    ? 4
                    : constraints.maxWidth >= 2 * cellWidth
                    ? 2
                    : 1;
                return Wrap(
                  runSpacing: 12,
                  children: [
                    for (final stat in [
                      _stat(
                        '加权绩点',
                        included.isEmpty ? '—' : formatGpa(res.gpa),
                        scheme.primary,
                      ),
                      _stat(
                        '加权均分',
                        included.isEmpty
                            ? '—'
                            : formatScore2(res.weightedScore),
                        scheme.tertiary,
                      ),
                      _stat(
                        '通过学分',
                        credit.toStringAsFixed(1),
                        scheme.secondary,
                      ),
                      _stat(
                        '挂科',
                        '$failed 门',
                        failed > 0 ? scheme.error : scheme.onSurfaceVariant,
                      ),
                    ])
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          minWidth: constraints.maxWidth / count,
                        ),
                        child: stat,
                      ),
                  ],
                );
              },
            ),
            const Divider(height: 24),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  '参与课程 ${included.length} 门 · 总学分 ${res.totalCredits.toStringAsFixed(1)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  '简单均分 ${included.isEmpty ? '—' : formatScore2(res.simpleScore)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '统计按同科目最高一次成绩计入',
                style: TextStyle(fontSize: 11, color: scheme.outline),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value, Color color) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  List<Widget> _groupedList(BuildContext context) {
    if (_semesterId != null) {
      return _filtered.map((g) => _gradeCard(context, g)).toList();
    }
    final bySemester = <String, List<Grade>>{};
    for (final g in _filtered) {
      bySemester.putIfAbsent(g.semesterId, () => []).add(g);
    }
    final keys = bySemester.keys.toList()..sort();
    final widgets = <Widget>[];
    for (final key in keys) {
      final list = bySemester[key]!;
      widgets.add(_semesterHeader(list.first.semesterLabel));
      widgets.addAll(list.map((g) => _gradeCard(context, g)));
      widgets.add(const SizedBox(height: 8));
    }
    return widgets;
  }

  Widget _semesterHeader(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(
            Icons.calendar_month_outlined,
            size: 16,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _gradeCard(BuildContext context, Grade g) {
    final scheme = Theme.of(context).colorScheme;
    final color = !g.hasReportedScore
        ? scheme.outline
        : g.pass
        ? (g.nature == CourseNature.retake
              ? AppTheme.warning
              : gradeColor(g.score, dark: scheme.brightness == Brightness.dark))
        : AppTheme.danger;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 54,
                height: 54,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  !g.hasReportedScore
                      ? '待出分'
                      : g.pass
                      ? formatScore(g.score)
                      : '未过',
                  style: TextStyle(
                    fontSize: g.pass ? 18 : 15,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      g.courseName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        SubjectTag(text: g.kind.label, color: scheme.primary),
                        SubjectTag(
                          text: g.nature.label,
                          color: AppTheme.accent,
                        ),
                        SubjectTag(
                          text: '${g.credit.toStringAsFixed(1)} 学分',
                          color: scheme.outline,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '绩点',
                    style: TextStyle(fontSize: 11, color: scheme.outline),
                  ),
                  Text(
                    g.hasReportedScore ? formatGpa(g.gpa) : '—',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
