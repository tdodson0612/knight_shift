// lib/features/auth/verify_email_screen.dart
//
// After sign-up, Supabase emails a short code. The person types it here
// to confirm their email. A code (instead of a link) works on any
// device and doesn't depend on deep links.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/utils/friendly_error.dart';
import '../company/company_gate.dart';

class VerifyEmailScreen extends StatefulWidget {
  final String email;

  const VerifyEmailScreen({super.key, required this.email});

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  final codeController = TextEditingController();
  bool verifying = false;
  bool resending = false;

  @override
  void dispose() {
    codeController.dispose();
    super.dispose();
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  Future<void> _verify() async {
    final code = codeController.text.replaceAll(RegExp(r'\s'), '');
    if (code.length < 6) {
      _message("Enter the code from the email");
      return;
    }

    setState(() => verifying = true);

    try {
      await Supabase.instance.client.auth.verifyOTP(
        type: OtpType.email,
        email: widget.email,
        token: code,
      );

      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const CompanyGate()),
        (route) => false,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => verifying = false);
      _message(friendlyError(e));
    }
  }

  Future<void> _resend() async {
    setState(() => resending = true);

    try {
      await Supabase.instance.client.auth.resend(
        type: OtpType.signup,
        email: widget.email,
      );
      if (!mounted) return;
      _message("New code sent to ${widget.email}");
    } catch (e) {
      if (!mounted) return;
      _message(friendlyError(e));
    } finally {
      if (mounted) setState(() => resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Confirm your email")),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.mark_email_read_outlined, size: 56),
                const SizedBox(height: 16),
                const Text(
                  "Check your email",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  "We sent a code to ${widget.email}. Enter it below to "
                  "finish creating your account. It can take a minute to "
                  "arrive; check your spam folder too.",
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: codeController,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  maxLength: 10,
                  onSubmitted: (_) {
                    if (!verifying) _verify();
                  },
                  decoration: const InputDecoration(
                    labelText: "Code from the email",
                    border: OutlineInputBorder(),
                    counterText: "",
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 50,
                  child: ElevatedButton(
                    onPressed: verifying ? null : _verify,
                    child: Text(verifying ? "Checking..." : "Confirm"),
                  ),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: resending ? null : _resend,
                  child: Text(resending ? "Sending..." : "Send a new code"),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
