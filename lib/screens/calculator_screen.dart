import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_controller.dart';
import '../models/models.dart';
import '../services/gpa.dart';
import '../services/grade_calculator.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  int _mode = 0; // 0=选课算均分  1=目标反推
  String? _semesterId; // 选课模式的学期过滤
  final Set<String> _selectedKeys = {};
  GradeFilter _filterMode = GradeFilter.all;

  // 目标反推输入
  bool _metricGpa = false; // true=算绩点 false=算均分
  final _curCreditCtl = TextEditingController();
  final _curValueCtl = TextEditingController();
  final _remCreditCtl = TextEditingController();
  final _targetValueCtl = TextEditingController();
  double _savedRemaining = 60;
  double _savedTargetScore = 85;
  double _savedTargetGpa = 3.3;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _targetValueCtl.text = _fmtTarget(_savedTargetScore);
    _remCreditCtl.text = _fmtCredit(_savedRemaining);
    _refreshGoalCurrent();
    _restoreGoalInputs();
  }

  @override
  void dispose() {
    _curCreditCtl.dispose();
    _curValueCtl.dispose();
    _remCreditCtl.dispose();
    _targetValueCtl.dispose();
    super.dispose();
  }

  /// 目标反推的“当前”数据：取全部课程（不再按筛选）。
  void _refreshGoalCurrent() {
    _goalResult = null;
    final res = c.overall;
    _curCreditCtl.text = _fmtCredit(res.totalCredits);
    _curValueCtl.text =
        _metricGpa ? formatGpa(res.gpa) : formatScore(res.weightedScore);
  }

  String _fmtCredit(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  String _fmtTarget(double v) {
    final s = v.toStringAsFixed(2);
    return s.replaceAll(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  /// 读取保存过的目标反推输入并回填。
  Future<void> _restoreGoalInputs() async {
    double? rem, sc, gp;
    try {
      final prefs = await SharedPreferences.getInstance();
      rem = prefs.getDouble('goal_remaining');
      sc = prefs.getDouble('goal_target_score');
      gp = prefs.getDouble('goal_target_gpa');
    } catch (_) {}
    if (rem != null) _savedRemaining = rem;
    if (sc != null) _savedTargetScore = sc;
    if (gp != null) _savedTargetGpa = gp;
    if (!mounted) return;
    _clearGoalResult();
    _remCreditCtl.text = _fmtCredit(_savedRemaining);
    _targetValueCtl.text = _fmtTarget(_metricGpa ? _savedTargetGpa : _savedTargetScore);
  }

  void _saveRemaining(String text) {
    final v = double.tryParse(text);
    if (v == null) return;
    _savedRemaining = v;
    SharedPreferences.getInstance()
        .then((p) => p.setDouble('goal_remaining', v));
  }

  void _saveTarget(String text) {
    final v = double.tryParse(text);
    if (v == null) return;
    final key = _metricGpa ? 'goal_target_gpa' : 'goal_target_score';
    if (_metricGpa) {
      _savedTargetGpa = v;
    } else {
      _savedTargetScore = v;
    }
    SharedPreferences.getInstance().then((p) => p.setDouble(key, v));
  }

  String _key(Grade g) => '${g.semesterId}|${g.courseCode ?? ''}|${g.courseName}|${g.nature.name}';

  List<Grade> get _visibleGrades {
    var list = _semesterId == null
        ? c.effectiveGrades
        : c.gradesForSemester(_semesterId!);
    list = list.where((g) => g.hasReportedScore && _filterMode.test(g)).toList();
    return list;
  }

  List<Grade> get _selectedGrades => _visibleGrades
      .where((g) => _selectedKeys.contains(_key(g)))
      .toList();

  void _toggle(Grade g) {
    setState(() {
      final k = _key(g);
      if (!_selectedKeys.remove(k)) _selectedKeys.add(k);
    });
  }

  void _selectAllVisible() {
    setState(() {
      for (final g in _visibleGrades) {
        _selectedKeys.add(_key(g));
      }
    });
  }

  void _clearSelection() {
    setState(() => _selectedKeys.clear());
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                const Text('计算',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                const Spacer(),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('选课算均分'), icon: Icon(Icons.checklist_rtl)),
                ButtonSegment(value: 1, label: Text('目标反推'), icon: Icon(Icons.flag_outlined)),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() {
                _mode = s.first;
                if (_mode == 1) _refreshGoalCurrent();
              }),
              showSelectedIcon: false,
            ),
          ),
          Expanded(
            child: _mode == 0 ? _buildSelection() : _buildGoal(),
          ),
        ],
      ),
    );
  }

  // ---------------- 选课算均分 ----------------
  Widget _buildSelection() {
    final res = GradeCalculator.summarize(_selectedGrades);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _semesterChips(),
        const SizedBox(height: 8),
        GradeFilterPicker(
          value: _filterMode,
          onChanged: (m) => setState(() => _filterMode = m),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing:8, crossAxisAlignment:WrapCrossAlignment.center,
          children: [
            Text('已选 ${_selectedKeys.length} 门',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            TextButton(onPressed: _selectAllVisible, child: const Text('全选')),
            TextButton(onPressed: _clearSelection, child: const Text('清空')),
          ],
        ),
        const SizedBox(height: 6),
        for (final g in _visibleGrades) _selectionTile(g),
        const SizedBox(height: 12),
        _averagePanel(res),
      ],
    );
  }

  Widget _semesterChips() {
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

  Widget _selectionTile(Grade g) {
    final checked = _selectedKeys.contains(_key(g));
    return Card(
      child: CheckboxListTile(
        value: checked,
        onChanged: (_) => _toggle(g),
        controlAffinity: ListTileControlAffinity.leading,
        activeColor: AppTheme.seed,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(g.courseName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start,children:[
          Text('${g.semesterLabel} · ${g.kind.label} · ${g.nature.label}', style:const TextStyle(fontSize:12)),
          Text('${formatScore(g.score)} 分 · ${g.credit.toStringAsFixed(1)} 学分',
            style:TextStyle(fontSize:12,color:Theme.of(context).colorScheme.primary)),
        ]),
      ),
    );
  }

  Widget _averagePanel(AverageResult res) {
    final scheme = Theme.of(context).colorScheme;
    final hasSelection = _selectedKeys.isNotEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: _stat('加权绩点', hasSelection ? formatGpa(res.gpa) : '--', AppTheme.seed)),
                Expanded(child: _stat('加权均分', hasSelection ? formatScore2(res.weightedScore) : '--', AppTheme.accent)),
                Expanded(child: _stat('简单均分', hasSelection ? formatScore2(res.simpleScore) : '--', AppTheme.warning)),
              ],
            ),
            const Divider(height: 24),
            Wrap(
              spacing:12,alignment: WrapAlignment.spaceBetween,
              children: [
                Text('选中 ${_selectedGrades.length} 门',
                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                Text('学分 ${res.totalCredits.toStringAsFixed(1)}',
                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              ],
            ),
            if (!hasSelection) ...[
              const SizedBox(height: 8),
              Text('勾选任意课程或按学期选择后自动计算',
                  style: TextStyle(fontSize: 12, color: scheme.outline)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value, Color color) {
    return Column(
      children: [
        Text(value,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  // ---------------- 目标反推 ----------------
  Widget _buildGoal() {
    final maxVal = _metricGpa ? 4.0 : 100.0;
    final unit = _metricGpa ? '绩点' : '均分';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _goalMetricToggle(),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _goalField('当前已修学分', _curCreditCtl),
                _goalField('当前$unit', _curValueCtl),
                _goalField('剩余待修学分', _remCreditCtl, onChanged: _saveRemaining),
                _goalField('目标总$unit', _targetValueCtl, onChanged: _saveTarget),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _runGoal,
                    icon: const Icon(Icons.calculate_outlined),
                    label: const Text('计算'),
                  ),
                ),
              ],
            ),
          ),
        ),
        _goalResultPanel(maxVal),
      ],
    );
  }

  Widget _goalMetricToggle() {
    return SegmentedButton<bool>(
      segments: const [
        ButtonSegment(value: false, label: Text('按均分')),
        ButtonSegment(value: true, label: Text('按绩点')),
      ],
      selected: {_metricGpa},
      onSelectionChanged: (s) => setState(() {
        _metricGpa = s.first;
        _targetValueCtl.text = _fmtTarget(_metricGpa ? _savedTargetGpa : _savedTargetScore);
        _refreshGoalCurrent();
      }),
      showSelectedIcon: false,
    );
  }

  Widget _goalField(String label, TextEditingController ctl,
      {ValueChanged<String>? onChanged}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: ctl,
        onChanged: (text) {
          _clearGoalResult();
          onChanged?.call(text);
        },
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
        ],
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      ),
    );
  }

  GoalResult? _goalResult;

  void _clearGoalResult() {
    if (_goalResult != null) setState(() => _goalResult = null);
  }

  void _runGoal() {
    final curCredits = double.tryParse(_curCreditCtl.text);
    final curValue = double.tryParse(_curValueCtl.text);
    final remCredits = double.tryParse(_remCreditCtl.text);
    final target = double.tryParse(_targetValueCtl.text);
    if (curCredits == null || curValue == null || remCredits == null || target == null) {
      showSnack('请填写完整的数值');
      return;
    }
    final res = GradeCalculator.requiredForGoal(
      currentCredits: curCredits,
      currentValue: curValue,
      remainingCredits: remCredits,
      targetValue: target,
      maxValue: _metricGpa ? 4.0 : 100.0,
    );
    setState(() => _goalResult = res);
  }

  Widget _goalResultPanel(double maxVal) {
    final r = _goalResult;
    if (r == null) {
      return const SizedBox.shrink();
    }
    final unit = _metricGpa ? '绩点' : '均分';
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(top: 14),
      color: r.possible
          ? AppTheme.accent.withValues(alpha: 0.10)
          : AppTheme.danger.withValues(alpha: 0.10),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  r.possible ? Icons.check_circle_outline : Icons.error_outline,
                  color: r.possible ? AppTheme.accent : AppTheme.danger,
                ),
                const SizedBox(width: 8),
                Text(
                  r.possible ? '结论' : '无法达成',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: r.possible ? AppTheme.accent : AppTheme.danger),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Text('剩余学分需达 ',
                    style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14)),
                Text(
                  r.possible ? _fmt(r.requiredValue!, maxVal) : '--',
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    color: r.possible ? AppTheme.accent : AppTheme.danger,
                  ),
                ),
                if (r.possible) ...[
                  const SizedBox(width: 4),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(unit,
                        style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Text(r.message ?? '', style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }

  String _fmt(double v, double maxVal) {
    if (maxVal >= 10) {
      return v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
    }
    return v.toStringAsFixed(2);
  }

  void showSnack(String msg) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }
}
