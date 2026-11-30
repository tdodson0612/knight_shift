import 'package:flutter_test/flutter_test.dart';
import 'package:knight_shift/core/services/validation_service.dart';
import 'package:knight_shift/core/utils/schedule_utils.dart';
import 'package:knight_shift/shared/models/shift_model.dart';

ShiftModel _shift(
  String id,
  DateTime start,
  DateTime end, {
  String status = 'approved',
  String? userId = 'u1',
}) => ShiftModel(
  id: id,
  companyId: 'c1',
  userId: userId,
  startTime: start,
  endTime: end,
  status: status,
);

void main() {
  group('ScheduleUtils', () {
    test('mondayOf finds the Monday of the week', () {
      expect(
        ScheduleUtils.mondayOf(DateTime(2026, 12, 3, 15)),
        DateTime(2026, 11, 30),
      );
      expect(
        ScheduleUtils.mondayOf(DateTime(2026, 11, 30)),
        DateTime(2026, 11, 30),
      );
      expect(
        ScheduleUtils.mondayOf(DateTime(2026, 12, 6)),
        DateTime(2026, 11, 30),
      );
    });

    test('overnight shifts end the next day', () {
      final t = ScheduleUtils.shiftTimes(
        day: DateTime(2026, 12, 1),
        startHour: 22,
        startMinute: 0,
        endHour: 6,
        endMinute: 0,
      );
      expect(t.start, DateTime(2026, 12, 1, 22));
      expect(t.end, DateTime(2026, 12, 2, 6));
    });

    test('same-day shifts stay on the same day', () {
      final t = ScheduleUtils.shiftTimes(
        day: DateTime(2026, 12, 1),
        startHour: 9,
        startMinute: 0,
        endHour: 17,
        endMinute: 30,
      );
      expect(t.end, DateTime(2026, 12, 1, 17, 30));
    });

    test('shiftsOn hides rejected and cancelled shifts and sorts', () {
      final day = DateTime(2026, 12, 1);
      final shifts = [
        _shift('b', DateTime(2026, 12, 1, 13), DateTime(2026, 12, 1, 17)),
        _shift('a', DateTime(2026, 12, 1, 8), DateTime(2026, 12, 1, 12)),
        _shift(
          'x',
          DateTime(2026, 12, 1, 9),
          DateTime(2026, 12, 1, 10),
          status: 'rejected',
        ),
        _shift('y', DateTime(2026, 12, 2, 9), DateTime(2026, 12, 2, 10)),
      ];
      expect(ScheduleUtils.shiftsOn(shifts, day).map((s) => s.id), ['a', 'b']);
    });

    test('formats times and ranges', () {
      expect(ScheduleUtils.time(DateTime(2026, 1, 1, 0, 5)), '12:05 AM');
      expect(ScheduleUtils.time(DateTime(2026, 1, 1, 12)), '12:00 PM');
      expect(ScheduleUtils.time(DateTime(2026, 1, 1, 17, 30)), '5:30 PM');
      expect(
        ScheduleUtils.range(
          DateTime(2026, 11, 30, 22),
          DateTime(2026, 12, 1, 6),
        ),
        'Mon, Nov 30 · 10:00 PM – 6:00 AM (next day)',
      );
      expect(
        ScheduleUtils.hours(
          DateTime(2026, 1, 1, 9),
          DateTime(2026, 1, 1, 16, 30),
        ),
        '7.5h',
      );
    });
  });

  group('validateShiftTime', () {
    test('accepts short and overnight shifts', () {
      expect(
        ValidationService.validateShiftTime(
          DateTime(2026, 1, 1, 9),
          DateTime(2026, 1, 1, 9, 30),
        ),
        isNull,
      );
      expect(
        ValidationService.validateShiftTime(
          DateTime(2026, 1, 1, 22),
          DateTime(2026, 1, 2, 6),
        ),
        isNull,
      );
    });

    test('rejects backwards, tiny and over-long shifts', () {
      expect(
        ValidationService.validateShiftTime(
          DateTime(2026, 1, 1, 9),
          DateTime(2026, 1, 1, 8),
        ),
        isNotNull,
      );
      expect(
        ValidationService.validateShiftTime(
          DateTime(2026, 1, 1, 9),
          DateTime(2026, 1, 1, 9, 10),
        ),
        isNotNull,
      );
      expect(
        ValidationService.validateShiftTime(
          DateTime(2026, 1, 1, 9),
          DateTime(2026, 1, 2, 10),
        ),
        isNotNull,
      );
    });
  });
}
