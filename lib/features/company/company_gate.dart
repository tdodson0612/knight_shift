// lib/features/company/company_gate.dart

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/session_service.dart';
import '../../core/services/role_service.dart';
import '../../core/services/invite_service.dart';
import '../../core/utils/friendly_error.dart';
import '../../shared/models/company_invite.dart';
import '../manager/manager_dashboard.dart';
import '../time_clock/home_screen.dart';
import '../accountant/accountant_view_screen.dart';
import 'company_selection_screen.dart';
import '../auth/login_screen.dart';
import '../auth/signup_screen.dart';

class CompanyGate extends StatefulWidget {
  const CompanyGate({super.key});

  @override
  State<CompanyGate> createState() => _CompanyGateState();
}

class _CompanyGateState extends State<CompanyGate> {
  bool loading = true;
  String? acceptingInviteId;

  List<CompanyInvite> pendingInvites = [];

  @override
  void initState() {
    super.initState();
    boot();
  }

  Future<void> boot() async {
    try {
      final user = Supabase.instance.client.auth.currentUser;

      if (user == null) {
        if (mounted) setState(() => loading = false);
        return;
      }

      await SessionService.restoreSession();

      final userId = user.id;

      final companyId = SessionService.activeCompanyId;

      if (companyId == null) {
        await loadInvites();
        if (mounted) setState(() => loading = false);
        return;
      }

      await RoleService.syncRole(
        companyId: companyId,
        userId: userId,
      );

      if (mounted) setState(() => loading = false);
    } catch (e) {
      debugPrint('CompanyGate boot skipped: $e');
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> loadInvites() async {
    pendingInvites = await InviteService.getMyInvites();
  }

  Future<void> acceptInvite(CompanyInvite invite) async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null || acceptingInviteId != null) return;

    setState(() => acceptingInviteId = invite.id);

    try {
      final joined = await InviteService.acceptInvite(invite.id);

      await SessionService.setActiveCompany(
        companyId: joined.companyId,
        companyName: joined.companyName,
        role: joined.role,
        userId: user.id,
      );

      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const CompanyGate()),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => acceptingInviteId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e))),
      );
    }
  }

  // ----------------------------
  // NAVIGATION
  // ----------------------------
  void _openCompanySelection() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const CompanySelectionScreen(),
      ),
    );
  }

  void _openSignup() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SignupScreen()),
    );
  }

  void _openLogin() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => const LoginScreen(),
      ),
    );
    // LoginScreen navigates back to a fresh CompanyGate on success,
    // so this gate re-runs boot() and re-branches correctly once
    // someone's actually signed in.
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    User? user;
    try {
      user = Supabase.instance.client.auth.currentUser;
    } catch (e) {
      debugPrint('CompanyGate build: Supabase not initialized — $e');
      user = null;
    }

    // ----------------------------
    // NOT SIGNED IN — welcome screen with Sign In / Create account.
    // ----------------------------
    if (user == null) {
      return Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Image.asset(
                    'assets/images/logo_full.png',
                    height: 170,
                    semanticLabel: 'Knight Shift',
                  ),
                  const SizedBox(height: 16),
                  Text(
                    "Schedules, time clock and time off for small teams.",
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, color: Colors.grey.shade600),
                  ),
                  const SizedBox(height: 40),
                  SizedBox(
                    height: 50,
                    child: ElevatedButton(
                      onPressed: _openLogin,
                      child: const Text("Sign In"),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 50,
                    child: OutlinedButton(
                      onPressed: _openSignup,
                      child: const Text("Create account"),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    "Invited by your manager? Create an account with the "
                    "same email address they used.",
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final companyId = SessionService.activeCompanyId;

    // ----------------------------
    // NO COMPANY → ONBOARDING STATE
    // ----------------------------
    if (companyId == null) {
      return Scaffold(
        appBar: AppBar(title: const Text("Join a Company")),
        body: pendingInvites.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.mark_email_unread_outlined,
                          size: 56, color: Colors.grey.shade400),
                      const SizedBox(height: 16),
                      const Text(
                        "No invites yet",
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        "Ask your manager to invite the email you signed up "
                        "with, then reopen the app. Running "
                        "the business? Create your company.",
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey.shade700),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        onPressed: _openCompanySelection,
                        child: const Text("Create a Company"),
                      ),
                    ],
                  ),
                ),
              )
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: pendingInvites.length + 1,
                itemBuilder: (context, index) {
                  if (index == pendingInvites.length) {
                    return TextButton(
                      onPressed: _openCompanySelection,
                      child: const Text("Create my own company instead"),
                    );
                  }
                  final invite = pendingInvites[index];
                  final role = invite.role.isEmpty
                      ? 'Employee'
                      : invite.role[0].toUpperCase() + invite.role.substring(1);

                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                    leading: const Icon(Icons.mail_outline),
                    title: Text(invite.companyName ?? 'Company'),
                    subtitle: Text("Invited as $role"),
                    trailing: ElevatedButton(
                      onPressed: acceptingInviteId == null
                          ? () => acceptInvite(invite)
                          : null,
                      child: Text(
                        acceptingInviteId == invite.id ? "Joining..." : "Accept",
                      ),
                    ),
                    ),
                  );
                },
              ),
      );
    }

    // ----------------------------
    // ROLE ROUTING
    // ----------------------------
    final isManager = RoleService.isManager();

    if (isManager) {
      return const ManagerDashboard();
    }

    // Read-only bookkeeper seat — checked before the generic
    // employee fallback. Landing an accountant on HomeScreen would
    // be wrong (clock-in/out and a "Manager Dashboard" button don't
    // apply to them).
    if (RoleService.isAccountant()) {
      return const AccountantViewScreen();
    }

    return const HomeScreen();
  }
}