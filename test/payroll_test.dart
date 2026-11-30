import 'package:flutter_test/flutter_test.dart';
import 'package:knight_shift/core/services/export_service.dart';
import 'package:knight_shift/core/services/payroll_analytics_service.dart';
import 'package:knight_shift/shared/models/shift_model.dart';

void main() {
  group('punched hours only', () {
    test('groups completed punches by person and day', () {
      final daily = PayrollAnalyticsService.dailyHoursFromPunches([
        {
          'user_id': 'a',
          'clock_in': '2026-11-30T09:00:00',
          'clock_out': '2026-11-30T17:30:00',
        },
        {
          'user_id': 'a',
          'clock_in': '2026-12-01T22:00:00',
          'clock_out': '2026-12-02T06:00:00', // overnight -> Dec 1
        },
        {'user_id': 'b', 'clock_in': '2026-11-30T09:00:00', 'clock_out': null},
      ]);
      expect(daily['a']![DateTime(2026, 11, 30)], 8.5);
      expect(daily['a']![DateTime(2026, 12, 1)], 8.0);
      expect(daily.containsKey('b'), isFalse);
      expect(PayrollAnalyticsService.totalsFromDaily(daily)['a'], 16.5);
    });

    test('flags approved past shifts with no punches', () {
      ShiftModel shift(String user, String status) => ShiftModel(
        id: '$user$status',
        companyId: 'c',
        userId: user,
        startTime: DateTime(2026, 11, 30, 9),
        endTime: DateTime(2026, 11, 30, 17),
        status: status,
      );
      final missing = PayrollAnalyticsService.usersMissingPunches(
        shifts: [
          shift('worked', 'approved'),
          shift('forgot', 'approved'),
          shift('rejected', 'rejected'),
        ],
        punchedHours: {'worked': 8},
        start: DateTime(2026, 11, 30),
        end: DateTime(2026, 12, 6, 23, 59),
        now: DateTime(2026, 12, 7),
      );
      expect(missing, {'forgot'});
    });
  });

  test('payroll CSV quotes names with commas', () {
    final csv = ExportService.payrollCsv([
      {
        'name': 'Smith, Pat',
        'hours': 10.0,
        'regular': 8.0,
        'overtime': 2.0,
        'rate': 20.0,
        'total': 220.0,
      },
    ]);
    final lines = csv.trim().split('\n');
    expect(lines.first, startsWith('Employee,Hours'));
    expect(lines[1], '"Smith, Pat",10.00,8.00,2.00,20.00,220.00');
  });
}
