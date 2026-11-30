// lib/features/manager/shift_editor_screen.dart
//
// Add or edit one shift: who, which day, start and end time (an end
// before the start means the shift ends the next day), and an
// optional required skill. Warnings (time off, availability,
// overtime, budget, missing skill) are shown before saving but never
// block the manager.

import 'package:flutter/material.dart';

import '../../core/services/session_service.dart';
import '../../core/services/shift_service.dart';
import '../../core/services/labor_budget_service.dart';
import '../../core/services/overtime_service.dart';
import '../../core/services/employee_skill_service.dart';
import '../../core/services/validation_service.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/utils/schedule_utils.dart';
import '../../shared/models/shift_model.dart';
import '../../shared/models/employee_profile.dart';
import '../../shared/models/employee_skill_model.dart';

class ShiftEditorScreen extends StatefulWidget {
  /// The shift being edited, or null to add a new one.
  final ShiftModel? shift;
  final DateTime initialDay;
  final List<EmployeeProfile> employees;
  final List<ShiftModel> allShifts;

  const ShiftEditorScreen({
    super.key,
    this.shift,
    required this.initialDay,
    required this.employees,
    required this.allShifts,
  });

  @override
  State<ShiftEditorScreen> createState() => _ShiftEditorScreenState();
}

class _ShiftEditorScreenState extends State<ShiftEditorScreen> {
  String? userId;
  late DateTime day;
  TimeOfDay start = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay end = const TimeOfDay(hour: 17, minute: 0);
  String? skillId;

  List<EmployeeSkill> skills = [];
  bool saving = false;

  bool get isEditing => widget.shift != null;

  @override
  void initState() {
    super.initState();
    final s = widget.shift;
    if (s != null) {
      userId = s.userId;
      day = DateTime(s.startTime.year, s.startTime.month, s.startTime.day);
      start = TimeOfDay.fromDateTime(s.startTime);
      end = TimeOfDay.fromDateTime(s.endTime);
      skillId = s.requiredSkillId;
    } else {
      day = DateTime(
        widget.initialDay.year,
        widget.initialDay.month,
        widget.initialDay.day,
      );
    }
    _loadSkills();
  }

  Future<void> _loadSkills() async {
    final companyId = SessionService.activeCompanyId;
    if (companyId == null) return;
    try {
      final list = await EmployeeSkillService.getSkills(companyId);
      if (mounted) setState(() => skills = list);
    } catch (_) {
      // Skills are optional — the field just stays hidden.
    }
  }

  ({DateTime start, DateTime end}) get _times => ScheduleUtils.shiftTimes(
    day: day,
    startHour: start.hour,
    startMinute: start.minute,
    endHour: end.hour,
    endMinute: end.minute,
  );

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: day,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
    );
    if (picked != null) setState(() => day = picked);
  }

  Future<void> _pickTime({required bool isStart}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: isStart ? start : end,
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        start = picked;
      } else {
        end = picked;
      }
    });
  }

  // ----------------------------
  // WARNINGS (never block)
  // ----------------------------

  Future<List<String>> _warnings(
    String companyId,
    DateTime startAt,
    DateTime endAt,
  ) async {
    final person = userId;
    if (person == null) return [];
    final warnings = <String>[];

    final others = widget.allShifts
        .where((s) => s.id != widget.shift?.id && s.reservesTimeSlot)
        .toList();

    try {
      final analysis = await ShiftService.analyzeShift(
        companyId: companyId,
        userId: person,
        start: startAt,
        end: endAt,
        ignoreShiftId: widget.shift?.id,
      );
      if (analysis.warning != null) warnings.add(analysis.warning!);
    } catch (_) {
      // Warnings are advice only — skip this one if it can't load.
    }

    try {
      final overtime = await OvertimeService.getSettings(companyId);
      final hours = LaborBudgetService.projectedWeeklyHours(
        shifts: others,
        newStart: startAt,
        newEnd: endAt,
        userId: person,
      );
      if (LaborBudgetService.crossesOvertimeThreshold(
        projectedHours: hours,
        overtime: overtime,
      )) {
        warnings.add(
          'This brings them to ${hours.toStringAsFixed(1)} hours this week '
          '(overtime starts after '
          '${overtime.weeklyThresholdHours.toStringAsFixed(0)})',
        );
      }
    } catch (_) {
      // Warnings are advice only — skip this one if it can't load.
    }

    try {
      final budget = await LaborBudgetService.getSettings(companyId);
      final cost = await LaborBudgetService.projectedWeeklyLaborCost(
        companyId: companyId,
        shifts: others,
        newStart: startAt,
        newEnd: endAt,
        userId: person,
      );
      if (LaborBudgetService.exceedsBudget(
        projectedCost: cost,
        budget: budget,
      )) {
        warnings.add(
          'Projected labor this week: \$${cost.toStringAsFixed(2)} '
          '(budget \$${budget.amount.toStringAsFixed(2)})',
        );
      }
    } catch (_) {
      // Warnings are advice only — skip this one if it can't load.
    }

    final skill = skillId;
    if (skill != null) {
      try {
        final lacks = await EmployeeSkillService.userLacksSkill(
          companyId: companyId,
          userId: person,
          skillId: skill,
        );
        if (lacks) {
          final label = skills
              .where((s) => s.id == skill)
              .map((s) => s.label)
              .firstOrNull;
          warnings.add(
            "This person doesn't have the ${label ?? 'required'} skill",
          );
        }
      } catch (_) {
        // Warnings are advice only — skip this one if it can't load.
      }
    }

    return warnings;
  }

  Future<bool> _confirmWarnings(List<String> warnings) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Heads up'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: warnings
              .map(
                (w) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('• $w'),
                ),
              )
              .toList(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Go back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Save anyway'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  // ----------------------------
  // SAVE
  // ----------------------------

  Future<void> _save() async {
    final companyId = SessionService.activeCompanyId;
    final managerId = SessionService.activeUserId;
    if (companyId == null || managerId == null) return;

    final t = _times;
    final problem = ValidationService.validateShiftTime(t.start, t.end);
    if (problem != null) {
      _showError(problem);
      return;
    }

    setState(() => saving = true);
    try {
      final warnings = await _warnings(companyId, t.start, t.end);
      if (warnings.isNotEmpty) {
        if (!mounted) return;
        final go = await _confirmWarnings(warnings);
        if (!go) return;
      }

      final existing = widget.shift;
      if (existing == null) {
        await ShiftService.createShift(
          companyId: companyId,
          userId: userId,
          start: t.start,
          end: t.end,
          createdBy: managerId,
          status: userId == null ? 'open' : 'approved',
          origin: userId == null ? 'open_posted' : 'manager_scheduled',
          requiredSkillId: skillId,
        );
      } else {
        await ShiftService.updateShift(
          shiftId: existing.id,
          userId: userId,
          start: t.start,
          end: t.end,
          managerId: managerId,
          requiredSkillId: skillId,
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isEditing ? 'Shift updated' : 'Shift added')),
      );
      Navigator.pop(context, true);
    } catch (e) {
      _showError(friendlyError(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
  }

  // ----------------------------
  // UI
  // ----------------------------

  @override
  Widget build(BuildContext context) {
    final t = _times;
    final overnight = !ScheduleUtils.sameDay(t.start, t.end);
    final people = [...widget.employees]
      ..sort(
        (a, b) =>
            a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
      );
    // If the shift belongs to someone no longer on the team, keep the
    // dropdown valid by treating it as unassigned.
    final validUser = userId == null || people.any((p) => p.userId == userId)
        ? userId
        : null;
    final validSkill = skillId == null || skills.any((s) => s.id == skillId)
        ? skillId
        : null;

    return Scaffold(
      appBar: AppBar(title: Text(isEditing ? 'Edit shift' : 'Add shift')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            DropdownButtonFormField<String?>(
              initialValue: validUser,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Who',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Open shift — anyone can claim it'),
                ),
                ...people.map(
                  (p) => DropdownMenuItem<String?>(
                    value: p.userId,
                    child: Text(p.displayName, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ],
              onChanged: saving ? null : (v) => setState(() => userId = v),
            ),
            const SizedBox(height: 16),
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.calendar_today_outlined),
                    title: const Text('Day'),
                    trailing: Text(ScheduleUtils.day(day)),
                    onTap: saving ? null : _pickDay,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.schedule),
                    title: const Text('Starts'),
                    trailing: Text(start.format(context)),
                    onTap: saving ? null : () => _pickTime(isStart: true),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.schedule_outlined),
                    title: const Text('Ends'),
                    trailing: Text(
                      '${end.format(context)}${overnight ? ' (next day)' : ''}',
                    ),
                    onTap: saving ? null : () => _pickTime(isStart: false),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                'Length: ${ScheduleUtils.hours(t.start, t.end)}'
                '${overnight ? ' · ends the next day' : ''}',
                style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
              ),
            ),
            if (skills.isNotEmpty) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                initialValue: validSkill,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Required skill (optional)',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('None'),
                  ),
                  ...skills.map(
                    (s) => DropdownMenuItem<String?>(
                      value: s.id,
                      child: Text(s.label),
                    ),
                  ),
                ],
                onChanged: saving ? null : (v) => setState(() => skillId = v),
              ),
            ],
            const SizedBox(height: 24),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: saving ? null : _save,
                child: saving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(isEditing ? 'Save changes' : 'Add shift'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
