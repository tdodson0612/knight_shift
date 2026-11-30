// lib/features/payroll/payroll_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/services/session_service.dart';
import '../../core/services/shift_service.dart';
import '../../core/services/employee_service.dart';
import '../../core/services/payroll_service.dart';
import '../../core/services/payroll_analytics_service.dart';
import '../../core/services/overtime_service.dart';
import '../../core/services/export_service.dart';

import '../../shared/models/shift_model.dart';
import '../../shared/models/employee_profile.dart';
import '../../shared/models/overtime_settings_model.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/utils/schedule_utils.dart';

class PayrollScreen extends StatefulWidget {
  const PayrollScreen({super.key});

  @override
  State<PayrollScreen> createState() => _PayrollScreenState();
}

class _PayrollScreenState extends State<PayrollScreen> {
  bool loading = true;
  bool generating = false;
  bool exporting = false;

  List<ShiftModel> shifts = [];
  List<EmployeeProfile> employees = [];

  OvertimeSettings overtimeSettings = OvertimeSettings.defaults;

  // Populated either way, for display purposes — the flat hours
  // total per user, regardless of whether overtime is enabled.
  final Map<String, double> hoursByUser = {};

  // Only populated when overtimeSettings.anyThresholdEnabled — the
  // per-user regular/overtime split used both for display and for
  // payroll generation.
  final Map<String, OvertimeBreakdown> breakdownByUser = {};

  final Map<String, double> hourlyRates = {}; // sourced from EmployeeProfile.hourlyRate

  // People with approved shifts in the period but no punches.
  Set<String> missingPunches = {};

  // Default period: last full week, Monday 12:00 AM to Sunday 11:59 PM.
  DateTime start = ScheduleUtils.mondayOf(DateTime.now())
      .subtract(const Duration(days: 7));
  DateTime end = ScheduleUtils.mondayOf(DateTime.now())
      .subtract(const Duration(microseconds: 1));

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final companyId = SessionService.activeCompanyId;
    if (companyId == null) return;

    setState(() => loading = true);

    try {
      final results = await Future.wait([
        ShiftService.getCompanyShifts(companyId),
        EmployeeService.getCompanyEmployees(companyId),
        OvertimeService.getSettings(companyId),
      ]);

      shifts = results[0] as List<ShiftModel>;
      employees = results[1] as List<EmployeeProfile>;
      overtimeSettings = results[2] as OvertimeSettings;

      final filtered = shifts.where((s) {
        if (!s.isApproved) return false;
        final t = s.startTime;
        return (t.isAfter(start) || t.isAtSameMomentAs(start)) &&
               (t.isBefore(end) || t.isAtSameMomentAs(end));
      }).toList();

      hourlyRates.clear();
      for (final e in employees) {
        hourlyRates[e.userId] = e.hourlyRate;
      }

      hoursByUser.clear();
      breakdownByUser.clear();

      if (overtimeSettings.anyThresholdEnabled) {
        final daily = await PayrollAnalyticsService.calculateDailyHoursByUser(
          companyId: companyId,
          shifts: filtered,
          start: start,
          end: end,
        );

        for (final entry in daily.entries) {
          final userId = entry.key;
          final rate = hourlyRates[userId] ?? 20.0;

          final breakdown = OvertimeService.splitHours(
            dailyHours: entry.value,
            hourlyRate: rate,
            settings: overtimeSettings,
          );

          breakdownByUser[userId] = breakdown;
          hoursByUser[userId] = breakdown.totalHours;
        }
      } else {
        final hours = await PayrollAnalyticsService.calculateHoursByUser(
          companyId: companyId,
          shifts: filtered,
          start: start,
          end: end,
        );

        hoursByUser
          ..clear()
          ..addAll(hours);
      }

      missingPunches = PayrollAnalyticsService.usersMissingPunches(
        shifts: filtered,
        punchedHours: hoursByUser,
        start: start,
        end: end,
      );

      if (mounted) setState(() => loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e)), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _pickPeriod() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 365 * 3)),
      lastDate: DateTime.now().add(const Duration(days: 31)),
      initialDateRange: DateTimeRange(
        start: start,
        end: DateTime(end.year, end.month, end.day),
      ),
      helpText: 'Pay period',
    );
    if (picked == null) return;
    setState(() {
      start = DateTime(picked.start.year, picked.start.month, picked.start.day);
      end = DateTime(picked.end.year, picked.end.month, picked.end.day)
          .add(const Duration(days: 1))
          .subtract(const Duration(microseconds: 1));
    });
    await load();
  }

  String get _periodLabel =>
      '${_formatDate(start)} – ${_formatDate(end)}';

  Future<void> generatePayroll() async {
    final companyId = SessionService.activeCompanyId;
    final userId = SessionService.activeUserId;

    if (companyId == null || userId == null) return;

    if (hoursByUser.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("No punched hours in this period")),
      );
      return;
    }

    final people = hoursByUser.length == 1 ? '1 person' : '${hoursByUser.length} people';
    var message =
        "Saves pay for $people for $_periodLabel, using punched hours.";
    if (missingPunches.isNotEmpty) {
      final missing = missingPunches.length == 1
          ? '1 person has'
          : '${missingPunches.length} people have';
      message += "\n\n$missing shifts but no punches and will get no pay. "
          "Fix their time cards first if they worked.";
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text("Save this payroll?"),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text("Cancel"),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text("Save payroll"),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => generating = true);

    try {
      final runId = await PayrollService.createPayrollRun(
        companyId: companyId,
        start: start,
        end: end,
        createdBy: userId,
      );

      if (overtimeSettings.anyThresholdEnabled) {
        await PayrollService.addEntriesWithOvertime(
          payrollRunId: runId,
          breakdownByUser: breakdownByUser,
          hourlyRateByUser: hourlyRates,
        );
      } else {
        final entries = hoursByUser.entries.map((e) {
          return {
            'userId': e.key,
            'hours': e.value,
            'rate': hourlyRates[e.key] ?? 20.0,
          };
        }).toList();

        await PayrollService.addEntries(
          payrollRunId: runId,
          entries: entries,
        );
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Payroll saved")),
      );
    } catch (e) {
      // Catches subscription-lock and any other service exception —
      // e.g. "Payroll generation is disabled — your trial has ended."
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e)), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) {
        setState(() => generating = false);
      }
    }
  }

  // ----------------------------
  // EXPORT — copies a CSV to the clipboard (paste into an email or
  // spreadsheet) and also saves payroll.csv in the app's files.
  // ----------------------------
  Future<void> exportPayroll() async {
    if (hoursByUser.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Nothing to export")),
      );
      return;
    }

    setState(() => exporting = true);

    try {
      final rows = hoursByUser.entries.map((e) {
        final rate = hourlyRates[e.key] ?? 20.0;
        final hours = e.value;
        final breakdown = breakdownByUser[e.key];
        return {
          'name': name(e.key),
          'hours': hours,
          'regular': breakdown?.regularHours ?? hours,
          'overtime': breakdown?.overtimeHours ?? 0.0,
          'rate': rate,
          'total': breakdown?.totalPay ?? (hours * rate),
        };
      }).toList()
        ..sort((a, b) => a['name'].toString().compareTo(b['name'].toString()));

      final csv = ExportService.payrollCsv(rows, periodLabel: _periodLabel);
      await Clipboard.setData(ClipboardData(text: csv));
      try {
        await ExportService.saveCsv(csv);
      } catch (_) {
        // The clipboard copy is what people use; the file is a bonus.
      }

      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text("Payroll copied"),
          content: const Text(
            "The payroll spreadsheet (CSV) is copied. Paste it into an "
            "email to your accountant, or into Google Sheets or Excel.",
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text("OK"),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Export failed: ${friendlyError(e)}")),
      );
    } finally {
      if (mounted) {
        setState(() => exporting = false);
      }
    }
  }

  String name(String userId) {
    return employees
        .firstWhere(
          (e) => e.userId == userId,
          orElse: () => EmployeeProfile(
            userId: userId,
            companyId: '',
            displayName: 'Unknown',
            email: '',
            role: 'employee',
          ),
        )
        .displayName;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Payroll"),
        actions: [
          IconButton(
            icon: const Icon(Icons.date_range_outlined),
            tooltip: "Change period",
            onPressed: loading ? null : _pickPeriod,
          ),
          IconButton(
            icon: const Icon(Icons.file_download_outlined),
            tooltip: "Copy payroll (CSV)",
            onPressed: exporting ? null : exportPayroll,
          ),
          IconButton(
            icon: const Icon(Icons.save_outlined),
            tooltip: "Save payroll",
            onPressed: generating ? null : generatePayroll,
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_today_outlined, size: 18, color: Colors.grey),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          "Period: $_periodLabel",
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: Colors.grey.shade800,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _pickPeriod,
                        child: const Text("Change"),
                      ),
                    ],
                  ),
                ),
                if (overtimeSettings.anyThresholdEnabled) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _overtimeModeChip(),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  "Pay is based on punched hours (clock in / clock out).",
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
                if (missingPunches.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.orange.shade200),
                    ),
                    child: Text(
                      "Shifts but no punches: "
                      "${missingPunches.map(name).join(', ')}. "
                      "They get no pay for this period until a manager adds "
                      "their hours in Time Entries.",
                      style: TextStyle(
                          fontSize: 13, color: Colors.orange.shade900),
                    ),
                  ),
                ],
                if (hoursByUser.isEmpty) ...[
                  const SizedBox(height: 40),
                  Text(
                    "No punched hours in this period.",
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ],
                const SizedBox(height: 20),
                ...hoursByUser.entries.map((e) {
                  final breakdown = breakdownByUser[e.key];

                  if (breakdown == null) {
                    final rate = hourlyRates[e.key] ?? 20.0;
                    final pay = e.value * rate;

                    return Card(
                      elevation: 0,
                      color: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: Colors.grey.shade200),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        leading: CircleAvatar(
                          radius: 20,
                          backgroundColor: Colors.grey.shade100,
                          child: Text(
                            name(e.key).substring(0, 1).toUpperCase(),
                            style: TextStyle(
                              color: Colors.grey.shade700,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        title: Text(
                          name(e.key),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          "${e.value.toStringAsFixed(2)} hrs × \$${rate.toStringAsFixed(2)}",
                          style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                        ),
                        trailing: Text(
                          "\$${pay.toStringAsFixed(2)}",
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    );
                  }

                  final hasOT = breakdown.overtimeHours > 0;

                  return Card(
                    elevation: 0,
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: Colors.grey.shade200),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 20,
                                backgroundColor: hasOT
                                    ? Colors.orange.shade50
                                    : Colors.grey.shade100,
                                child: Icon(
                                  Icons.person_outline,
                                  color: hasOT
                                      ? Colors.orange.shade700
                                      : Colors.grey.shade600,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  name(e.key),
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (hasOT)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.orange.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    "OT",
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.orange.shade700,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _payStat(
                                  label: "Regular",
                                  hours: breakdown.regularHours,
                                  rate: hourlyRates[e.key] ?? 20.0,
                                  color: Colors.grey.shade700,
                                ),
                              ),
                              if (hasOT) ...[
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _payStat(
                                    label: "Overtime",
                                    hours: breakdown.overtimeHours,
                                    rate: (hourlyRates[e.key] ?? 20.0) *
                                        overtimeSettings.multiplier,
                                    color: Colors.orange.shade700,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 12),
                          const Divider(height: 1),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                "Total pay",
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.grey.shade700,
                                ),
                              ),
                              Text(
                                "\$${breakdown.totalPay.toStringAsFixed(2)}",
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: hasOT
                                      ? Colors.orange.shade800
                                      : Colors.grey.shade900,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
    );
  }

  Widget _payStat({
    required String label,
    required double hours,
    required double rate,
    required Color color,
  }) {
    final pay = hours * rate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: Colors.grey.shade600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          "${hours.toStringAsFixed(2)} hrs",
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Colors.grey.shade800,
          ),
        ),
        Text(
          "\$${pay.toStringAsFixed(2)}",
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }

  String _formatDate(DateTime d) {
    return "${d.month}/${d.day}/${d.year}";
  }

  Widget _overtimeModeChip() {
    final label = overtimeSettings.calculatesPay
        ? "Overtime pay enabled (${overtimeSettings.multiplier}×)"
        : "Overtime hours tracked (straight pay)";

    return Chip(
      avatar: const Icon(Icons.schedule, size: 16),
      label: Text(label, style: const TextStyle(fontSize: 12)),
      backgroundColor: Colors.orange.withValues(alpha: 0.12),
      visualDensity: VisualDensity.compact,
    );
  }
}