// lib/core/services/payroll_analytics_service.dart

import 'supabase_service.dart';
import '../../shared/models/shift_model.dart';

/// Works out hours worked for payroll.
///
/// Rule (Terry's decision, Oct 2026): pay **punched hours only**.
/// Scheduled shifts are never used as a stand-in for hours worked.
/// Instead, anyone who had an approved shift in the period but no
/// completed punches is flagged so the manager can fix their time
/// card before paying them.
///
/// Punches are bucketed by the day they started; an overnight punch
/// counts entirely toward the day it began.
class PayrollAnalyticsService {
  static final _db = SupabaseService.client;

  /// Total punched hours per user for [companyId] in [start]..[end].
  /// [shifts] is no longer used for hours; it is kept so existing
  /// callers don't change.
  static Future<Map<String, double>> calculateHoursByUser({
    required String companyId,
    required List<ShiftModel> shifts,
    required DateTime start,
    required DateTime end,
  }) async {
    final daily = await calculateDailyHoursByUser(
      companyId: companyId,
      shifts: shifts,
      start: start,
      end: end,
    );
    return totalsFromDaily(daily);
  }

  /// Punched hours per user per day (date-only keys), used by the
  /// daily overtime rule.
  static Future<Map<String, Map<DateTime, double>>> calculateDailyHoursByUser({
    required String companyId,
    required List<ShiftModel> shifts,
    required DateTime start,
    required DateTime end,
  }) async {
    final rows = await _db
        .from('time_entries')
        .select('user_id, clock_in, clock_out')
        .eq('company_id', companyId)
        .not('clock_out', 'is', null)
        .gte('clock_in', start.toIso8601String())
        .lte('clock_in', end.toIso8601String());

    return dailyHoursFromPunches(List<Map<String, dynamic>>.from(rows));
  }

  /// Pure helper: groups completed punches into hours per user per day.
  static Map<String, Map<DateTime, double>> dailyHoursFromPunches(
    List<Map<String, dynamic>> rows,
  ) {
    final Map<String, Map<DateTime, double>> result = {};
    for (final row in rows) {
      final userId = row['user_id']?.toString();
      final clockIn = DateTime.tryParse(row['clock_in']?.toString() ?? '');
      final clockOut = DateTime.tryParse(row['clock_out']?.toString() ?? '');
      if (userId == null || clockIn == null || clockOut == null) continue;
      if (!clockOut.isAfter(clockIn)) continue;

      final day = DateTime(clockIn.year, clockIn.month, clockIn.day);
      final hours = clockOut.difference(clockIn).inMinutes / 60.0;
      final userMap = result.putIfAbsent(userId, () => {});
      userMap[day] = (userMap[day] ?? 0) + hours;
    }
    return result;
  }

  static Map<String, double> totalsFromDaily(
    Map<String, Map<DateTime, double>> daily,
  ) {
    return daily.map(
      (userId, days) =>
          MapEntry(userId, days.values.fold<double>(0, (a, b) => a + b)),
    );
  }

  /// People who had an approved shift that has already ended in
  /// [start]..[end] but have no punched hours in that period —
  /// most likely a forgotten clock-in. They get no pay until a
  /// manager fixes their time card.
  static Set<String> usersMissingPunches({
    required List<ShiftModel> shifts,
    required Map<String, double> punchedHours,
    required DateTime start,
    required DateTime end,
    DateTime? now,
  }) {
    final cutoff = now ?? DateTime.now();
    final missing = <String>{};
    for (final s in shifts) {
      final userId = s.userId;
      if (userId == null || !s.isApproved) continue;
      if (s.startTime.isBefore(start) || s.startTime.isAfter(end)) continue;
      if (s.endTime.isAfter(cutoff)) continue;
      if ((punchedHours[userId] ?? 0) > 0) continue;
      missing.add(userId);
    }
    return missing;
  }
}
