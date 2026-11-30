// lib/features/time_clock/home_screen.dart

import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/session_service.dart';
import '../../core/services/role_service.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/subscription_service.dart';
import '../../shared/models/subscription_model.dart';
import 'history_screen.dart';
import '../manager/manager_dashboard.dart';
import '../settings/settings_screen.dart';
import '../availability/availability_screen.dart';
import '../time_off/time_off_screen.dart';
import '../notifications/notifications_screen.dart';
import '../scheduling/swap_requests_screen.dart';
import '../scheduling/my_shifts_screen.dart';
import '../../core/services/shift_service.dart';
import '../../core/utils/schedule_utils.dart';
import '../../shared/models/shift_model.dart';
import '../incident_reports/incident_report_submit_screen.dart';
import '../../core/services/geofence_service.dart';
import '../../shared/models/geofence_settings_model.dart';
import 'package:geolocator/geolocator.dart';
import '../../core/services/clock_in_photo_service.dart';
import '../../core/services/time_entry_service.dart';
import '../../core/utils/friendly_error.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool loading = true;

  bool clockedIn = false;
  String? activeShiftId;
  int unreadCount = 0;
  CompanySubscription? subscription;
  ShiftModel? nextShift;

  @override
  void initState() {
    super.initState();
    init();
  }

  Future<void> init() async {
    try {
      await _loadShiftState();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't load your clock status: ${friendlyError(e)}")),
        );
      }
    }
    await _loadUnreadCount();
    await _loadSubscription();
    await _loadNextShift();

    if (!mounted) return;
    setState(() => loading = false);
  }

  /// The signed-in person's current or next approved shift, shown
  /// under the clock button.
  Future<void> _loadNextShift() async {
    final companyId = SessionService.activeCompanyId;
    final userId = SessionService.activeUserId;
    if (companyId == null || userId == null) return;
    try {
      final now = DateTime.now();
      final shifts = await ShiftService.getCompanyShifts(companyId);
      final upcoming = shifts
          .where((s) =>
              s.userId == userId &&
              (s.isApproved || s.isSwapRequested || s.isSwapPending) &&
              s.endTime.isAfter(now))
          .toList()
        ..sort((a, b) => a.startTime.compareTo(b.startTime));
      nextShift = upcoming.isEmpty ? null : upcoming.first;
    } catch (_) {
      nextShift = null;
    }
  }

  String get _nextShiftText {
    final s = nextShift;
    if (s == null) return 'No upcoming shifts';
    final now = DateTime.now();
    if (!s.startTime.isAfter(now)) {
      return 'Current shift: ${ScheduleUtils.time(s.startTime)} – '
          '${ScheduleUtils.time(s.endTime)}';
    }
    if (ScheduleUtils.sameDay(s.startTime, now)) {
      return 'Today: ${ScheduleUtils.time(s.startTime)} – '
          '${ScheduleUtils.time(s.endTime)}';
    }
    return 'Next shift: ${ScheduleUtils.range(s.startTime, s.endTime)}';
  }

  Future<void> _openMyShifts() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const MyShiftsScreen()),
    );
    await _loadNextShift();
    if (mounted) setState(() {});
  }

  void _openFromMenu(String value) {
    final Widget screen;
    switch (value) {
      case 'swaps':
        screen = const SwapRequestsScreen();
        break;
      case 'availability':
        screen = const AvailabilityScreen();
        break;
      case 'time_off':
        screen = const TimeOffScreen();
        break;
      case 'incident':
        screen = const IncidentReportSubmitScreen();
        break;
      case 'history':
        screen = const HistoryScreen();
        break;
      default:
        screen = const SettingsScreen();
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  Future<void> _loadSubscription() async {
    final companyId = SessionService.activeCompanyId;
    if (companyId == null) return;

    try {
      subscription = await SubscriptionService.getSubscription(companyId);
    } catch (_) {
      subscription = null;
    }
  }

  Future<void> _loadUnreadCount() async {
    final companyId = SessionService.activeCompanyId;
    final userId = SessionService.activeUserId;
    if (companyId == null || userId == null) return;

    try {
      unreadCount = await NotificationService.getUnreadCount(
        companyId: companyId,
        userId: userId,
      );
    } catch (_) {
      unreadCount = 0;
    }
  }

  Future<void> _openNotifications() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const NotificationsScreen()),
    );
    await _loadUnreadCount();
    if (mounted) setState(() {});
  }

  Future<void> _loadShiftState() async {
    final user = Supabase.instance.client.auth.currentUser;
    final companyId = SessionService.activeCompanyId;
    if (user == null || companyId == null) return;

    final openEntry = await TimeEntryService.getOpenEntry(
      companyId: companyId,
      userId: user.id,
    );

    if (!mounted) return;

    clockedIn = openEntry != null;
    activeShiftId = openEntry?.id;
  }

  Future<bool> _passesGeofenceCheck(String companyId) async {
    GeofenceSettings settings;
    try {
      settings = await GeofenceService.getSettings(companyId);
    } catch (_) {
      return true; // fails open — can't check, don't block clock-in
    }

    if (!settings.enabled || !settings.hasLocationSet) return true;

    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                "This company requires location to clock in — enable location access",
              ),
            ),
          );
        }
        return false;
      }

      final position = await Geolocator.getCurrentPosition();
      final within = GeofenceService.isWithinGeofence(
        settings: settings,
        currentLat: position.latitude,
        currentLng: position.longitude,
      );

      if (!within && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("You're too far from the job site to clock in"),
          ),
        );
      }

      return within;
    } catch (_) {
      // Location unavailable for some other reason (GPS off, etc.)
      // — fail open rather than lock someone out of clocking in.
      return true;
    }
  }

  Future<void> _toggleClock() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return;

    final companyId = SessionService.activeCompanyId;

    if (companyId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("No company selected")),
      );
      return;
    }

    setState(() => loading = true);

    try {
      if (!clockedIn) {
        final allowed = await _passesGeofenceCheck(companyId);
        if (!allowed) {
          if (mounted) setState(() => loading = false);
          return;
        }

        String? photoPath;
        bool photoRequired = false;
        try {
          photoRequired = await ClockInPhotoService.isRequired(companyId);
        } catch (_) {
          photoRequired = false; // can't check — don't block clock-in
        }

        if (photoRequired) {
          try {
            photoPath = await ClockInPhotoService.captureAndUpload(
              companyId: companyId,
              userId: user.id,
            );
          } catch (e) {
            if (mounted) {
              setState(() => loading = false);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text("Couldn't upload photo: ${friendlyError(e)}"), backgroundColor: Colors.red),
              );
            }
            return;
          }

          if (photoPath == null) {
            // Cancelled the camera — required means required, don't
            // silently let them through.
            if (mounted) {
              setState(() => loading = false);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text("This company requires a photo to clock in"),
                ),
              );
            }
            return;
          }
        }

        final entry = await TimeEntryService.clockIn(
          companyId: companyId,
          photoPath: photoPath,
        );

        clockedIn = true;
        activeShiftId = entry.id;
      } else {
        await TimeEntryService.clockOut(companyId: companyId);

        clockedIn = false;
        activeShiftId = null;
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e))),
      );
      // The server is the source of truth: re-read the real status so
      // the button never shows the wrong state after an error.
      try {
        await _loadShiftState();
      } catch (_) {
        // Still offline or failing — keep the current button state.
      }
    }

    if (!mounted) return;
    setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final role = SessionService.activeRole ?? 'employee';
    final companyName = SessionService.activeCompanyName ?? 'No Company';
    final isManager = RoleService.isManager();

    return Scaffold(
      appBar: AppBar(
        title: Text(companyName),
        actions: [
          IconButton(
            icon: Badge(
              label: Text(unreadCount.toString()),
              isLabelVisible: unreadCount > 0,
              child: const Icon(Icons.notifications),
            ),
            tooltip: "Notifications",
            onPressed: _openNotifications,
          ),
          IconButton(
            icon: const Icon(Icons.calendar_month_outlined),
            tooltip: "My Shifts",
            onPressed: _openMyShifts,
          ),
          PopupMenuButton<String>(
            tooltip: "More",
            onSelected: _openFromMenu,
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'swaps',
                child: ListTile(
                  leading: Icon(Icons.swap_horiz),
                  title: Text('Swap requests'),
                ),
              ),
              PopupMenuItem(
                value: 'availability',
                child: ListTile(
                  leading: Icon(Icons.event_available),
                  title: Text('My availability'),
                ),
              ),
              PopupMenuItem(
                value: 'time_off',
                child: ListTile(
                  leading: Icon(Icons.beach_access),
                  title: Text('Time off'),
                ),
              ),
              PopupMenuItem(
                value: 'history',
                child: ListTile(
                  leading: Icon(Icons.history),
                  title: Text('My hours'),
                ),
              ),
              PopupMenuItem(
                value: 'incident',
                child: ListTile(
                  leading: Icon(Icons.report_outlined),
                  title: Text('Report an incident'),
                ),
              ),
              PopupMenuItem(
                value: 'settings',
                child: ListTile(
                  leading: Icon(Icons.settings),
                  title: Text('Settings'),
                ),
              ),
            ],
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (subscription != null && subscription!.isLocked)
                  _lockedBanner(),
                 Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              "Role: ${role.isEmpty ? role : role[0].toUpperCase() + role.substring(1)}",
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey.shade700,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),

                          Text(
                            clockedIn ? "ON SHIFT" : "OFF SHIFT",
                            style: TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                              color: clockedIn
                                  ? Colors.green.shade700
                                  : Colors.grey.shade700,
                              letterSpacing: 1,
                            ),
                          ),

                          const SizedBox(height: 8),

                          Text(
                            activeShiftId != null
                                ? "Shift in progress"
                                : "Ready to clock in",
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey.shade600,
                            ),
                          ),

                          const SizedBox(height: 6),

                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Text(
                              _nextShiftText,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.blueDark,
                              ),
                            ),
                          ),

                          const SizedBox(height: 32),

                          SizedBox(
                            width: 260,
                            height: 64,
                            child: ElevatedButton(
                              onPressed: _toggleClock,
                              style: ButtonStyle(
                                backgroundColor: WidgetStateProperty.all(
                                  clockedIn ? Colors.red.shade600 : AppColors.blue,
                                ),
                                foregroundColor: WidgetStateProperty.all(Colors.white),
                                overlayColor: WidgetStateProperty.resolveWith(
                                  (states) => states.contains(WidgetState.pressed)
                                      ? Colors.black.withValues(alpha: 0.1)
                                      : null,
                                ),
                                elevation: WidgetStateProperty.all(2),
                                shape: WidgetStateProperty.all(
                                  RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                              child: Text(
                                clockedIn ? "Clock Out" : "Clock In",
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ),

                          const SizedBox(height: 24),

                          SizedBox(
                            width: 260,
                            height: 48,
                            child: FilledButton.tonalIcon(
                              onPressed: _openMyShifts,
                              icon: const Icon(Icons.calendar_month_outlined),
                              label: const Text("My Shifts"),
                            ),
                          ),

                          const SizedBox(height: 16),

                          if (isManager)
                            OutlinedButton.icon(
                              onPressed: () {
                                // Opened from the dashboard? Go back to it
                                // instead of stacking a second copy.
                                final navigator = Navigator.of(context);
                                if (navigator.canPop()) {
                                  navigator.pop();
                                  return;
                                }
                                navigator.push(
                                  MaterialPageRoute(
                                    builder: (_) => const ManagerDashboard(),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.dashboard_outlined, size: 20),
                              label: const Text("Manager Dashboard"),
                              style: ButtonStyle(
                                padding: WidgetStateProperty.all(
                                  const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 12,
                                  ),
                                ),
                                shape: WidgetStateProperty.all(
                                  RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                side: WidgetStateProperty.all(
                                  BorderSide(color: Colors.grey.shade300),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _lockedBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      color: Colors.red.withValues(alpha: 0.1),
      child: const Text(
        "This company's trial has ended. Clocking in/out still works, "
        "but new shift requests are temporarily disabled until a "
        "manager upgrades.",
        style: TextStyle(color: Colors.red, fontSize: 13),
        textAlign: TextAlign.center,
      ),
    );
  }
}