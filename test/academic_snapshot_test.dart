import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jlu_cloud/data/academic_snapshot.dart';
import 'package:jlu_cloud/data/app_controller.dart';
import 'package:jlu_cloud/data/data_source.dart';
import 'package:jlu_cloud/data/jlu_parser.dart';
import 'package:jlu_cloud/models/models.dart';
import 'package:jlu_cloud/models/credit_plan.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('HTTP 200 with an error body does not become week one', () {
    expect(
      () => JluParser.currentWeek('{"code":"#E2140600091"}'),
      throwsFormatException,
    );
  });

  test(
    'partial refresh retains failed terms and clears confirmed empty exams',
    () {
      SharedPreferences.setMockInitialValues({});
      final app = AppController(DemoDataSource());
      addTearDown(app.dispose);
      const old = Semester('2025-2026-2', '上学期');
      const current = Semester('2026-2027-1', '本学期');
      final exam = Exam.fromJson({'d': DateTime.now().millisecondsSinceEpoch});
      app.applyAllRealData(
        grades: [],
        ownerKey: CreditPlan.accountKey('sample-A'),
        allSemesters: [old, current],
        current: old,
        examsBySemester: {
          old.id: [exam],
          current.id: [exam],
        },
      );
      final initial = app.lastRefreshTime;
      final snapshot = AcademicSnapshot({'schMap': {}});
      final data = {
        'exMap': {
          old.id: {'s': 0},
          current.id: {
            's': 200,
            't': jsonEncode({
              'datas': {
                'cxxsksap': {'rows': []},
              },
            }),
          },
        },
      };
      final missing = snapshot.apply(
        app,
        [],
        [old, current],
        current,
        data,
        sameSession: true,
        gradeOwner: 'sample-A',
      );
      expect(missing, contains('考试'));
      expect(app.savedExams[old.id], [exam]);
      expect(app.savedExams[current.id], isEmpty);
      expect(app.lastRefreshTime, initial);
      expect(app.currentSemester?.id, old.id);
      expect(
        () => snapshot.apply(
          app,
          [],
          [old, current],
          current,
          data,
          sameSession: false,
        ),
        throwsFormatException,
      );
    },
  );
}
