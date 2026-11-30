// lib/features/scheduling/my_shifts_screen.dart
//
// Employee view of the schedule: their upcoming shifts, open shifts
// they can claim, and a way to request a shift. Tapping one of their
// own approved shifts lets them offer it to a coworker (swap).

import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

import '../../core/services/session_service.dart';
import '../../core/services/shift_service.dart';
import '../../core/services/employee_service.dart';
import '../../core/services/validation_service.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/utils/schedule_utils.dart';
import '../../shared/models/shift_model.dart';
import '../../shared/models/employee_profile.dart';
import 'shift_detail_sheet.dart';
import 'swap_requests_screen.dart';

class MyShiftsScreen extends StatefulWidget {
  const MyShiftsScreen({super.key});

  @override
  State<MyShiftsScreen> createState() => _MyShiftsScreenState();
}

class _MyShiftsScreenState extends State<MyShiftsScreen> {
  bool loading = true;
  bool busy = false;
  List<ShiftModel> shifts = [];
  List<EmployeeProfile> employees = [];

  String? get _me => SessionService.activeUserId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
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
    for (final e in employees) {
      if (e.userId == userId) return e.displayName;
    }
    return 'a coworker';
  }

  List<ShiftModel> get _mine {
    final now = DateTime.now();
    return shifts
        .where(
          (s) => s.userId == _me && !s.isCancelled && s.endTime.isAfter(now),
        )
        .toList()
      ..sort((a, b) => a.startTime.compareTo(b.startTime));
  }

  List<ShiftModel> get _open {
    final now = DateTime.now();
    return shifts
        .where((s) => s.isOpen && s.userId == null && s.startTime.isAfter(now))
        .toList()
      ..sort((a, b) => a.startTime.compareTo(b.startTime));
  }

  int get _incomingSwaps => shifts
      .where((s) => s.isSwapRequested && s.swapTargetUserId == _me)
      .length;

  // ----------------------------
  // ACTIONS
  // ----------------------------

  Future<void> _claim(ShiftModel s) async {
    final me = _me;
    if (me == null) return;
    final ok = await _confirm(
      title: 'Ask for this shift?',
      body:
          '${ScheduleUtils.range(s.startTime, s.endTime)}\n\n'
          'Your manager will be asked to approve it.',
      action: 'Ask for it',
    );
    if (!ok) return;

    setState(() => busy = true);
    try {
      await ShiftService.claimOpenShift(shiftId: s.id, claimingUserId: me);
      _showMessage('Sent to your manager for approval');
      await _load();
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _myShiftActions(ShiftModel s) async {
    final canSwap = s.isApproved && s.startTime.isAfter(DateTime.now());
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                ScheduleUtils.range(s.startTime, s.endTime),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(_statusText(s)),
            ),
            const Divider(height: 1),
            if (canSwap)
              ListTile(
                leading: const Icon(Icons.swap_horiz),
                title: const Text('Offer to a coworker (swap)'),
                onTap: () => Navigator.pop(sheetContext, 'swap'),
              ),
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline),
              title: const Text('Comments & checklist'),
              onTap: () => Navigator.pop(sheetContext, 'details'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == null) return;
    if (action == 'swap') {
      await _offerSwap(s);
    } else if (action == 'details') {
      await showShiftDetailSheet(context, s);
    }
  }

  Future<void> _offerSwap(ShiftModel s) async {
    final me = _me;
    if (me == null) return;
    final coworkers = employees.where((e) => e.userId != me).toList()
      ..sort(
        (a, b) =>
            a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
      );
    if (coworkers.isEmpty) {
      _showMessage('There are no coworkers to swap with yet');
      return;
    }

    final targetId = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Who should take this shift?'),
        children: coworkers
            .map(
              (c) => SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, c.userId),
                child: Text(c.displayName),
              ),
            )
            .toList(),
      ),
    );
    if (targetId == null) return;

    setState(() => busy = true);
    try {
      await ShiftService.requestSwap(
        shiftId: s.id,
        requestingUserId: me,
        targetUserId: targetId,
      );
      _showMessage(
        'Sent to ${_nameFor(targetId)}. If they accept, your manager approves it.',
      );
      await _load();
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _requestShift() async {
    final sent = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const _RequestShiftScreen()),
    );
    if (sent == true) await _load();
  }

  Future<bool> _confirm({
    required String title,
    required String body,
    required String action,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  String _statusText(ShiftModel s) {
    if (s.isPending) return 'Waiting for manager approval';
    if (s.isRejected) {
      final note = s.managerNote;
      return note == null || note.isEmpty
          ? 'Not approved'
          : 'Not approved — "$note"';
    }
    if (s.isSwapRequested) {
      return 'Offered to ${_nameFor(s.swapTargetUserId)} — waiting for them';
    }
    if (s.isSwapPending) {
      return '${_nameFor(s.swapTargetUserId)} accepted — waiting for manager';
    }
    return 'Scheduled · ${ScheduleUtils.hours(s.startTime, s.endTime)}';
  }

  Color _statusColor(ShiftModel s) {
    if (s.isPending) return Colors.orange;
    if (s.isRejected) return Colors.grey;
    if (s.isSwapRequested || s.isSwapPending) return Colors.purple;
    return AppColors.blue;
  }

  // ----------------------------
  // UI
  // ----------------------------

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('My Shifts'),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: loading ? null : _load,
            ),
          ],
          bottom: TabBar(
            tabs: [
              const Tab(text: 'My shifts'),
              Tab(
                text: loading ? 'Open shifts' : 'Open shifts (${_open.length})',
              ),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: loading || busy ? null : _requestShift,
          icon: const Icon(Icons.add),
          label: const Text('Request a shift'),
        ),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (busy) const LinearProgressIndicator(),
                  if (_incomingSwaps > 0)
                    Material(
                      color: Colors.purple.shade50,
                      child: ListTile(
                        leading: const Icon(
                          Icons.swap_horiz,
                          color: Colors.purple,
                        ),
                        title: Text(
                          _incomingSwaps == 1
                              ? 'A coworker wants to give you a shift'
                              : '$_incomingSwaps coworkers want to give you shifts',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const SwapRequestsScreen(),
                            ),
                          );
                          await _load();
                        },
                      ),
                    ),
                  Expanded(
                    child: TabBarView(children: [_myList(), _openList()]),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _empty(IconData icon, String text) {
    return ListView(
      children: [
        const SizedBox(height: 80),
        Icon(icon, size: 48, color: Colors.grey.shade300),
        const SizedBox(height: 12),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey.shade600),
        ),
      ],
    );
  }

  Widget _myList() {
    final list = _mine;
    return RefreshIndicator(
      onRefresh: _load,
      child: list.isEmpty
          ? _empty(
              Icons.event_available_outlined,
              'No upcoming shifts.\nTap "Request a shift" or check Open shifts.',
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              itemCount: list.length,
              itemBuilder: (context, i) {
                final s = list[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: Icon(
                      Icons.circle,
                      size: 14,
                      color: _statusColor(s),
                    ),
                    title: Text(
                      ScheduleUtils.range(s.startTime, s.endTime),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(_statusText(s)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: busy ? null : () => _myShiftActions(s),
                  ),
                );
              },
            ),
    );
  }

  Widget _openList() {
    final list = _open;
    return RefreshIndicator(
      onRefresh: _load,
      child: list.isEmpty
          ? _empty(Icons.inbox_outlined, 'No open shifts right now.')
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              itemCount: list.length,
              itemBuilder: (context, i) {
                final s = list[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(
                      ScheduleUtils.range(s.startTime, s.endTime),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(ScheduleUtils.hours(s.startTime, s.endTime)),
                    trailing: FilledButton.tonal(
                      onPressed: busy ? null : () => _claim(s),
                      child: const Text('Ask for it'),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

// ----------------------------
// REQUEST A SHIFT
// ----------------------------

class _RequestShiftScreen extends StatefulWidget {
  const _RequestShiftScreen();

  @override
  State<_RequestShiftScreen> createState() => _RequestShiftScreenState();
}

class _RequestShiftScreenState extends State<_RequestShiftScreen> {
  DateTime day = DateTime.now();
  TimeOfDay start = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay end = const TimeOfDay(hour: 17, minute: 0);
  bool sending = false;

  ({DateTime start, DateTime end}) get _times => ScheduleUtils.shiftTimes(
    day: day,
    startHour: start.hour,
    startMinute: start.minute,
    endHour: end.hour,
    endMinute: end.minute,
  );

  Future<void> _pickDay() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: day,
      firstDate: DateTime(today.year, today.month, today.day),
      lastDate: today.add(const Duration(days: 365)),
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

  Future<void> _send() async {
    final companyId = SessionService.activeCompanyId;
    final me = SessionService.activeUserId;
    if (companyId == null || me == null) return;

    final t = _times;
    final messenger = ScaffoldMessenger.of(context);
    final problem = ValidationService.validateShiftTime(t.start, t.end);
    if (problem != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(problem), backgroundColor: Colors.red),
      );
      return;
    }
    if (t.start.isBefore(DateTime.now())) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Pick a time that has not started yet'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Send this request?'),
        content: Text(
          '${ScheduleUtils.range(t.start, t.end)}\n\n'
          'Your manager will approve or decline it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => sending = true);
    try {
      await ShiftService.createShift(
        companyId: companyId,
        userId: me,
        start: t.start,
        end: t.end,
        createdBy: me,
        status: 'pending',
        origin: 'employee_request',
      );
      messenger.showSnackBar(
        const SnackBar(content: Text('Request sent to your manager')),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(friendlyError(e)), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _times;
    final overnight = !ScheduleUtils.sameDay(t.start, t.end);

    return Scaffold(
      appBar: AppBar(title: const Text('Request a shift')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Ask your manager to add you to the schedule. '
              'They will approve or decline it.',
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
                    onTap: sending ? null : _pickDay,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.schedule),
                    title: const Text('Starts'),
                    trailing: Text(start.format(context)),
                    onTap: sending ? null : () => _pickTime(isStart: true),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.schedule_outlined),
                    title: const Text('Ends'),
                    trailing: Text(
                      '${end.format(context)}${overnight ? ' (next day)' : ''}',
                    ),
                    onTap: sending ? null : () => _pickTime(isStart: false),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                'Length: ${ScheduleUtils.hours(t.start, t.end)}',
                style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: sending ? null : _send,
                child: sending
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Send request'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
