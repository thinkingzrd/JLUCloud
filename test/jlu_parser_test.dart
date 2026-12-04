import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jlu_cloud/data/jlu_parser.dart';
import 'package:jlu_cloud/models/models.dart';

void main() {
  test('考试地点兼容 KSDD_DISPLAY 字段', () {
    final response = jsonEncode({
      'datas': {
        'cxxsksap': {
          'rows': [
            {
              'KCM': '测试课程',
              'KSRQ': '2026-06-30',
              'KSSJMS': '13:00-15:00',
              'KSDD_DISPLAY': '前卫南区逸夫楼101',
              'ZWH_DISPLAY': '12',
            },
          ],
        },
      },
    });

    final exams = JluParser.exams(response);

    expect(exams, hasLength(1));
    expect(exams.single.location, '前卫南区逸夫楼101');
    expect(exams.single.seat, '12');
    expect(exams.single.startsAt, DateTime(2026, 6, 30, 13));
    expect(exams.single.endsAt, DateTime(2026, 6, 30, 15));
  });
  test(
    'an exam starts inclusively and ends exclusively, including overnight',
    () {
      final exam = Exam.fromJson({
        'd': DateTime(2026, 12, 3).millisecondsSinceEpoch,
        't': '23:30–00:30',
      });
      final start = DateTime(2026, 12, 3, 23, 30);
      final end = DateTime(2026, 12, 4, 0, 30);
      const instant = Duration(microseconds: 1);
      expect(exam.inProgressAt(start.subtract(instant)), isFalse);
      expect(exam.inProgressAt(start), isTrue);
      expect(exam.inProgressAt(end.subtract(instant)), isTrue);
      expect(exam.inProgressAt(end), isFalse);
    },
  );

  test('cached date-only exams keep their published time range', () {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    final exam = Exam.fromJson({
      'd': day.millisecondsSinceEpoch,
      't': '${day.toIso8601String().split('T').first} 13：00-00：00(星期一)',
    });
    expect(exam.startsAt, DateTime(day.year, day.month, day.day, 13));
    expect(exam.endsAt, DateTime(day.year, day.month, day.day + 1));
    expect(exam.finished, isFalse);
    final unknown = Exam.fromJson({'d': day.millisecondsSinceEpoch, 't': ''});
    expect(unknown.startsAt, isNull);
    expect(unknown.endsAt, exam.endsAt);
  });
}
