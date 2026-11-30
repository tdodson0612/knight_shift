// lib/core/utils/schedule_utils.dart
//
// Small date/time helpers shared by the schedule screens. Kept free
// of Flutter and Supabase so they can be unit tested.

import '../../shared/models/shift_model.dart';

class ScheduleUtils {
  /// Midnight on the Monday of [day]'s week.
  static DateTime mondayOf(DateTime day) {
    final date = DateTime(day.year, day.month, day.day);
    return date.subtract(Duration(days: date.weekday - DateTime.monday));
  }

  static bool sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Builds a shift's start and end from a date plus two clock times.
  /// An end at or before the start means the shift ends the next day.
  static ({DateTime start, DateTime end}) shiftTimes({
    required DateTime day,
    required int startHour,
    required int startMinute,
    required int endHour,
    required int endMinute,
  }) {
    final start = DateTime(
      day.year,
      day.month,
      day.day,
      startHour,
      startMinute,
    );
    var end = DateTime(day.year, day.month, day.day, endHour, endMinute);
    if (!end.isAfter(start)) end = end.add(const Duration(days: 1));
    return (start: start, end: end);
  }

  /// Shifts that start on [day], earliest first. Rejected and
  /// cancelled shifts are left out unless [includeClosed] is true.
  static List<ShiftModel> shiftsOn(
    List<ShiftModel> shifts,
    DateTime day, {
    bool includeClosed = false,
  }) {
    final list = shifts.where((s) {
      if (!includeClosed && (s.isRejected || s.isCancelled)) return false;
      return sameDay(s.startTime, day);
    }).toList()..sort((a, b) => a.startTime.compareTo(b.startTime));
    return list;
  }

  /// "9:00 AM", "12:30 PM".
  static String time(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final period = d.hour >= 12 ? 'PM' : 'AM';
    return '$h:${d.minute.toString().padLeft(2, '0')} $period';
  }

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// "Mon, Nov 30".
  static String day(DateTime d) =>
      '${_weekdays[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day}';

  /// "Mon, Nov 30 · 9:00 AM – 5:00 PM" (adds "(next day)" for
  /// overnight shifts).
  static String range(DateTime start, DateTime end) {
    final overnight = !sameDay(start, end);
    return '${day(start)} · ${time(start)} – ${time(end)}'
        '${overnight ? ' (next day)' : ''}';
  }

  /// Length in hours, e.g. "8h" or "7.5h".
  static String hours(DateTime start, DateTime end) {
    final h = end.difference(start).inMinutes / 60;
    return h == h.roundToDouble()
        ? '${h.toInt()}h'
        : '${h.toStringAsFixed(1)}h';
  }
}
