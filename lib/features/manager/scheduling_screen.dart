// lib/features/manager/scheduling_screen.dart
//
// Manager's week schedule: one week at a time, a list per day that
// fits a phone screen. Tap a shift to approve, edit, delete or see
// its comments; tap "Add" on a day (or the + button) to add a shift.

import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

import '../../core/services/session_service.dart';
import '../../core/services/shift_service.dart';
import '../../core/services/employee_service.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/utils/schedule_utils.dart';
import '../../shared/models/shift_model.dart';
import '../../shared/models/employee_profile.dart';
import '../scheduling/shift_detail_sheet.dart';
import 'recurring_shift_screen.dart';
import 'shift_editor_screen.dart';

class ManagerSchedulingScreen extends StatefulWidget {
  const ManagerSchedulingScreen({super.key});

  @override
  State<ManagerSchedulingScreen> createState() =>
      _ManagerSchedulingScreenState();
}

class _ManagerSchedulingScreenState extends State<ManagerSchedulingScreen> {
  bool loading = true;
  bool busy = false;

  List<ShiftModel> shifts = [];
  List<EmployeeProfile> employees = [];
  DateTime weekStart = ScheduleUtils.mondayOf(DateTime.now());

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final companyId = SessionService.activeCompanyId;
    if (companyId == null) {
      setState(() => loading = false);
      return;
    }

    setState(() => loading = true);
    try {
      final results = await Future.wait([
        ShiftService.getCompanyShifts(companyId),
        EmployeeService.getCompanyEmployees(companyId),
      ]);
      shifts = results[0] as List<ShiftModel>;
      employees = results[1] as List<EmployeeProfile>;
    } catch (e) {
      _showError(e);
    }
    if (mounted) setState(() => loading = false);
  }

  // ----------------------------
  // HELPERS
  // ----------------------------

  void _showError(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(friendlyError(e)), backgroundColor: Colors.red),
    );
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String _nameFor(String? userId) {
    if (userId == null) return 'Open shift';
    for (final e in employees) {
      if (e.userId == userId) return e.displayName;
    }
    return 'Former employee';
  }

  List<ShiftModel> get _weekShifts {
    final end = weekStart.add(const Duration(days: 7));
    return shifts
        .where(
          (s) => !s.startTime.isBefore(weekStart) && s.startTime.isBefore(end),
        )
        .toList();
  }

  int get _needsReview =>
      _weekShifts.where((s) => s.isPending || s.isSwapPending).length;

  Color _statusColor(ShiftModel s) {
    if (s.isOpen) return AppColors.blue;
    if (s.isPending) return Colors.orange;
    if (s.isSwapRequested || s.isSwapPending) return Colors.purple;
    if (s.isRejected || s.isCancelled) return Colors.grey;
    return Colors.blue;
  }

  String? _statusLabel(ShiftModel s) {
    if (s.isOpen) return 'Open — anyone can claim';
    if (s.isPending) return 'Request — needs your review';
    if (s.isSwapRequested) return 'Swap offered to a coworker';
    if (s.isSwapPending) {
      return 'Swap to ${_nameFor(s.swapTargetUserId)} — needs your review';
    }
    return null;
  }

  // ----------------------------
  // ADD / EDIT
  // ----------------------------

  Future<void> _openEditor({ShiftModel? shift, DateTime? day}) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ShiftEditorScreen(
          shift: shift,
          initialDay: day ?? _defaultDay(),
          employees: employees,
          allShifts: shifts,
        ),
      ),
    );
    if (saved == true) await load();
  }

  DateTime _defaultDay() {
    final today = DateTime.now();
    final end = weekStart.add(const Duration(days: 7));
    if (!today.isBefore(weekStart) && today.isBefore(end)) return today;
    return weekStart;
  }

  // ----------------------------
  // SHIFT ACTIONS
  // ----------------------------

  Future<void> _shiftActions(ShiftModel s) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                _nameFor(s.userId),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(ScheduleUtils.range(s.startTime, s.endTime)),
            ),
            const Divider(height: 1),
            if (s.isPending) ...[
              _actionTile(
                sheetContext,
                'approve',
                Icons.check_circle_outline,
                'Approve request',
                Colors.green,
              ),
              _actionTile(
                sheetContext,
                'reject',
                Icons.cancel_outlined,
                'Reject request',
                Colors.red,
              ),
            ],
            if (s.isSwapPending) ...[
              _actionTile(
                sheetContext,
                'approve_swap',
                Icons.check_circle_outline,
                'Approve swap',
                Colors.green,
              ),
              _actionTile(
                sheetContext,
                'reject_swap',
                Icons.cancel_outlined,
                'Reject swap',
                Colors.red,
              ),
            ],
            _actionTile(
              sheetContext,
              'edit',
              Icons.edit_outlined,
              'Edit shift',
              null,
            ),
            _actionTile(
              sheetContext,
              'details',
              Icons.chat_bubble_outline,
              'Comments & checklist',
              null,
            ),
            _actionTile(
              sheetContext,
              'delete',
              Icons.delete_outline,
              'Delete shift',
              Colors.red,
            ),
          ],
        ),
      ),
    );

    if (!mounted) return;
    if (action == null) return;
    switch (action) {
      case 'approve':
      case 'reject':
        await _review(s, approve: action == 'approve');
        break;
      case 'approve_swap':
      case 'reject_swap':
        await _reviewSwap(s, approve: action == 'approve_swap');
        break;
      case 'edit':
        await _openEditor(shift: s);
        break;
      case 'details':
        await showShiftDetailSheet(context, s);
        break;
      case 'delete':
        await _delete(s);
        break;
    }
  }

  Widget _actionTile(
    BuildContext sheetContext,
    String value,
    IconData icon,
    String label,
    Color? color,
  ) {
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(label, style: TextStyle(color: color)),
      onTap: () => Navigator.pop(sheetContext, value),
    );
  }

  Future<void> _review(ShiftModel s, {required bool approve}) async {
    final managerId = SessionService.activeUserId;
    if (managerId == null) return;

    String note = '';
    if (!approve) {
      final entered = await _askForNote();
      if (entered == null) return; // cancelled
      note = entered;
    }

    setState(() => busy = true);
    try {
      if (approve) {
        await ShiftService.approveShift(shiftId: s.id, managerId: managerId);
      } else {
        await ShiftService.rejectShift(
          shiftId: s.id,
          managerId: managerId,
          note: note.isEmpty ? null : note,
        );
      }
      _showMessage(approve ? 'Shift approved' : 'Shift rejected');
      await load();
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Returns the note ('' for none), or null if the manager cancelled.
  Future<String?> _askForNote() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reject request?'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Reason (optional)',
            border: OutlineInputBorder(),
          ),
          maxLines: 2,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Reject', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    return result;
  }

  Future<void> _reviewSwap(ShiftModel s, {required bool approve}) async {
    final managerId = SessionService.activeUserId;
    if (managerId == null) return;

    setState(() => busy = true);
    try {
      if (approve) {
        await ShiftService.approveSwap(shiftId: s.id, managerId: managerId);
      } else {
        await ShiftService.rejectSwap(shiftId: s.id, managerId: managerId);
      }
      _showMessage(approve ? 'Swap approved' : 'Swap rejected');
      await load();
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _delete(ShiftModel s) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this shift?'),
        content: Text(
          '${_nameFor(s.userId)}\n${ScheduleUtils.range(s.startTime, s.endTime)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => busy = true);
    try {
      await ShiftService.deleteShift(shiftId: s.id);
      _showMessage('Shift deleted');
      await load();
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // ----------------------------
  // COPY LAST WEEK
  // ----------------------------

  Future<void> _copyLastWeek() async {
    final companyId = SessionService.activeCompanyId;
    final managerId = SessionService.activeUserId;
    if (companyId == null || managerId == null) return;

    final sourceStart = weekStart.subtract(const Duration(days: 7));
    final count = shifts.where((s) {
      final inRange =
          !s.startTime.isBefore(sourceStart) && s.startTime.isBefore(weekStart);
      return inRange && (s.isApproved || (s.isOpen && s.userId == null));
    }).length;

    if (count == 0) {
      _showMessage('Last week has no approved or open shifts to copy');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Copy last week?'),
        content: Text(
          'Copy $count shift${count == 1 ? '' : 's'} from the week of '
          '${ScheduleUtils.day(sourceStart)} into this week. '
          'Shifts that would clash with ones already here are skipped.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Copy'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => busy = true);
    try {
      final almostAWeek =
          const Duration(days: 7) - const Duration(microseconds: 1);
      final copied = await ShiftService.copyShifts(
        companyId: companyId,
        createdBy: managerId,
        sourceStart: sourceStart,
        sourceEnd: sourceStart.add(almostAWeek),
        targetStart: weekStart,
        targetEnd: weekStart.add(almostAWeek),
      );
      final skipped = count - copied;
      _showMessage(
        'Copied $copied shift${copied == 1 ? '' : 's'}'
        '${skipped > 0 ? ' ($skipped skipped — already booked)' : ''}',
      );
      await load();
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // ----------------------------
  // UI
  // ----------------------------

  Future<void> _onMenu(String value) async {
    if (value == 'copy') {
      await _copyLastWeek();
    } else if (value == 'recurring') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const RecurringShiftScreen()),
      );
      await load();
    } else if (value == 'refresh') {
      await load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final weekEnd = weekStart.add(const Duration(days: 6));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Schedule'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: _onMenu,
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'copy',
                child: ListTile(
                  leading: Icon(Icons.content_copy),
                  title: Text('Copy last week'),
                ),
              ),
              PopupMenuItem(
                value: 'recurring',
                child: ListTile(
                  leading: Icon(Icons.repeat),
                  title: Text('Repeating shifts'),
                ),
              ),
              PopupMenuItem(
                value: 'refresh',
                child: ListTile(
                  leading: Icon(Icons.refresh),
                  title: Text('Refresh'),
                ),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: loading || busy ? null : () => _openEditor(),
        icon: const Icon(Icons.add),
        label: const Text('Add shift'),
      ),
      body: Column(
        children: [
          _weekBar(weekEnd),
          if (busy) const LinearProgressIndicator(),
          if (!loading && _needsReview > 0)
            Container(
              width: double.infinity,
              color: Colors.orange.shade50,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                _needsReview == 1
                    ? '1 request this week needs your review.'
                    : '$_needsReview requests this week need your review.',
                style: TextStyle(color: Colors.orange.shade900, fontSize: 13),
              ),
            ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: load,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                      children: List.generate(
                        7,
                        (i) => _daySection(weekStart.add(Duration(days: i))),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _weekBar(DateTime weekEnd) {
    final isThisWeek = ScheduleUtils.sameDay(
      weekStart,
      ScheduleUtils.mondayOf(DateTime.now()),
    );
    return Material(
      color: AppColors.blueTint,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Previous week',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => setState(
                () => weekStart = weekStart.subtract(const Duration(days: 7)),
              ),
            ),
            Expanded(
              child: Column(
                children: [
                  Text(
                    '${ScheduleUtils.day(weekStart)} – ${ScheduleUtils.day(weekEnd)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  if (!isThisWeek)
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => setState(
                        () =>
                            weekStart = ScheduleUtils.mondayOf(DateTime.now()),
                      ),
                      child: const Text('Back to this week'),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Next week',
              icon: const Icon(Icons.chevron_right),
              onPressed: () => setState(
                () => weekStart = weekStart.add(const Duration(days: 7)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _daySection(DateTime day) {
    final dayShifts = ScheduleUtils.shiftsOn(shifts, day);
    final isToday = ScheduleUtils.sameDay(day, DateTime.now());

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                ScheduleUtils.day(day),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: isToday ? AppColors.blueDark : null,
                ),
              ),
              if (isToday)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    'Today',
                    style: TextStyle(color: AppColors.blue, fontSize: 12),
                  ),
                ),
              const Spacer(),
              TextButton.icon(
                onPressed: busy ? null : () => _openEditor(day: day),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add'),
              ),
            ],
          ),
          if (dayShifts.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'No shifts',
                style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
              ),
            )
          else
            ...dayShifts.map(_shiftCard),
          const Divider(),
        ],
      ),
    );
  }

  Widget _shiftCard(ShiftModel s) {
    final color = _statusColor(s);
    final label = _statusLabel(s);
    final overnight = !ScheduleUtils.sameDay(s.startTime, s.endTime);

    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: busy ? null : () => _shiftActions(s),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 4,
                height: label == null ? 36 : 52,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _nameFor(s.userId),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${ScheduleUtils.time(s.startTime)} – '
                      '${ScheduleUtils.time(s.endTime)}'
                      '${overnight ? ' (next day)' : ''}'
                      ' · ${ScheduleUtils.hours(s.startTime, s.endTime)}',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey.shade700,
                      ),
                    ),
                    if (label != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }
}
