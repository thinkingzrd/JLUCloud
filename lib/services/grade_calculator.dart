import '../models/models.dart';
import 'gpa.dart';

/// 一组课程的平均结果。
class AverageResult {
  /// 学分加权平均绩点
  final double gpa;

  /// 学分加权平均分
  final double weightedScore;

  /// 简单算术平均分（不按学分）
  final double simpleScore;

  /// 参与统计的总学分
  final double totalCredits;

  const AverageResult({
    required this.gpa,
    required this.weightedScore,
    required this.simpleScore,
    required this.totalCredits,
  });
}

/// 目标均分反推的结果。
class GoalResult {
  final bool possible;

  /// 剩余学分（或剩余课程）需要达到的平均值。
  /// 当 [possible] 为 false 时，该值可能为 null 或超出上限。
  final double? requiredValue;

  /// 相对当前均分还需要提升的分数（可为负，表示当前已达标）。
  final double? neededGain;

  /// 附加说明文案。
  final String? message;

  const GoalResult({
    required this.possible,
    this.requiredValue,
    this.neededGain,
    this.message,
  });
}

class GradeCalculator {
  const GradeCalculator._();

  /// 计算用的“有效成绩”：同一门课若存在重修记录（初修+重修/多次重修），
  /// 只保留该科目最高一次的成绩，避免重复计学分与拉低加权分。
  /// 非重修的重名课程（如每学期同名通识课）保留全部记录，不误合并。
  static List<Grade> effective(List<Grade> grades) {
    final codesByName = <String, Set<String>>{};
    for (final grade in grades) {
      final code = grade.courseCode?.trim();
      if (code != null && code.isNotEmpty) {
        (codesByName[grade.courseName.trim()] ??= {}).add(code);
      }
    }
    final groups = <Object, List<Grade>>{};
    for (final grade in grades.where((g) => g.hasReportedScore)) {
      final name = grade.courseName.trim();
      final code = grade.courseCode?.trim();
      final known = codesByName[name];
      final Object key;
      if (code != null && code.isNotEmpty) {
        key = ('code', code);
      } else if (known == null) {
        key = ('name', name);
      } else {
        key = known.length == 1 ? ('code', known.single) : grade;
      }
      (groups[key] ??= []).add(grade);
    }
    final out = <Grade>[];
    for (final list in groups.values) {
      if (list.length == 1) {
        out.add(list.first);
        continue;
      }
      final hasRetake = list.any((g) => g.nature == CourseNature.retake);
      if (!hasRetake) {
        out.addAll(list);
        continue;
      }
      Grade best = list.first;
      for (final g in list) {
        if (g.score > best.score) best = g;
      }
      out.add(best);
    }
    return out;
  }

  /// 总绩点 / 平均分 / 学分统计。
  static AverageResult summarize(List<Grade> grades) {
    grades = effective(grades);
    var weightSum = 0.0;
    var scoreWeighted = 0.0;
    var gpaWeighted = 0.0;
    var simpleSum = 0.0;

    for (final g in grades) {
      weightSum += g.credit;
      scoreWeighted += g.score * g.credit;
      gpaWeighted += g.gpa * g.credit;
      simpleSum += g.score;
    }

    if (weightSum == 0) {
      return const AverageResult(
        gpa: 0,
        weightedScore: 0,
        simpleScore: 0,
        totalCredits: 0,
      );
    }

    return AverageResult(
      gpa: gpaWeighted / weightSum,
      weightedScore: scoreWeighted / weightSum,
      simpleScore: grades.isEmpty ? 0 : simpleSum / grades.length,
      totalCredits: weightSum,
    );
  }

  /// 已通过课程的总学分。
  static double earnedCredits(List<Grade> grades) =>
      effective(grades).where((g) => g.pass).fold(0.0, (a, g) => a + g.credit);

  /// 挂科门数。
  static int failedCount(List<Grade> grades) =>
      effective(grades).where((g) => !g.pass).length;

  /// 目标反推：当前累积学分 X 均分，剩余学分需达到多少均分，才能让【总学分】均分达到 [target]。
  ///
  /// [currentValue]：当前均分（或绩点）
  /// [currentCredits]：当前已修学分
  /// [remainingCredits]：剩余待修学分
  /// [targetValue]：目标总均分（或绩点）
  /// [maxValue]：该指标上限（均分=100，绩点=4.0）
  static GoalResult requiredForGoal({
    required double currentCredits,
    required double currentValue,
    required double remainingCredits,
    required double targetValue,
    required double maxValue,
  }) {
    if (remainingCredits <= 0) {
      return const GoalResult(possible: false, message: '没有剩余学分可调整了');
    }

    final totalCredits = currentCredits + remainingCredits;
    final required =
        (targetValue * totalCredits - currentValue * currentCredits) /
        remainingCredits;

    if (required > maxValue + 1e-9) {
      return GoalResult(
        possible: false,
        requiredValue: required,
        neededGain: required - currentValue,
        message: '目标超出上限（$maxValue），无法达成',
      );
    }

    final gain = required - currentValue;
    String message;
    if (gain <= 0) {
      message = '当前均分就已达标，剩余学分无压力';
    } else {
      message = '剩余学分需要达到（相对当前提升 ${gain.toStringAsFixed(2)}）';
    }

    return GoalResult(
      possible: true,
      requiredValue: required,
      neededGain: gain,
      message: message,
    );
  }

  /// 兼容性占位：保留与 gpa 模块的关联，避免误删导入。
  static double gpaOf(double score) => gradePoint(score);
}
