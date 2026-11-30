// lib/features/auth/forgot_password_screen.dart
//
// Two steps on one screen: (1) email a reset code, (2) enter the code
// and a new password. Uses a code instead of a link so it works on any
// device without deep links.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/utils/friendly_error.dart';
import '../company/company_gate.dart';

class ForgotPasswordScreen extends StatefulWidget {
  final String initialEmail;

  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final TextEditingController emailController;
  final codeController = TextEditingController();
  final passwordController = TextEditingController();

  bool codeSent = false;
  bool working = false;
  bool showPassword = false;

  @override
  void initState() {
    super.initState();
    emailController = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    emailController.dispose();
    codeController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  String get _email => emailController.text.trim().toLowerCase();

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  Future<void> _sendCode() async {
    if (!_email.contains('@')) {
      _message("Enter the email you signed up with");
      return;
    }

    setState(() => working = true);

    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(_email);
      if (!mounted) return;
      setState(() => codeSent = true);
      _message("If an account exists for $_email, a code is on its way.");
    } catch (e) {
      if (!mounted) return;
      _message(friendlyError(e));
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _resetPassword() async {
    final code = codeController.text.replaceAll(RegExp(r'\s'), '');
    final password = passwordController.text;

    if (code.length < 6) {
      _message("Enter the code from the email");
      return;
    }
    if (password.length < 8) {
      _message("Use at least 8 characters for your new password");
      return;
    }

    setState(() => working = true);

    try {
      final auth = Supabase.instance.client.auth;
      await auth.verifyOTP(
        type: OtpType.recovery,
        email: _email,
        token: code,
      );
      await auth.updateUser(UserAttributes(password: password));

      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const CompanyGate()),
        (route) => false,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => working = false);
      _message(friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Reset password")),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  codeSent
                      ? "Enter the code we emailed you and choose a new password."
                      : "Enter your email and we'll send you a code to reset your password.",
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: emailController,
                  enabled: !codeSent,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: "Email",
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                ),
                if (codeSent) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: codeController,
                    keyboardType: TextInputType.number,
                    maxLength: 10,
                    decoration: const InputDecoration(
                      labelText: "Code from the email",
                      border: OutlineInputBorder(),
                      counterText: "",
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: passwordController,
                    obscureText: !showPassword,
                    decoration: InputDecoration(
                      labelText: "New password (8+ characters)",
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        tooltip: showPassword ? "Hide password" : "Show password",
                        icon: Icon(
                          showPassword ? Icons.visibility_off : Icons.visibility,
                        ),
                        onPressed: () =>
                            setState(() => showPassword = !showPassword),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                SizedBox(
                  height: 50,
                  child: ElevatedButton(
                    onPressed: working
                        ? null
                        : (codeSent ? _resetPassword : _sendCode),
                    child: Text(
                      working
                          ? "Please wait..."
                          : (codeSent ? "Save new password" : "Send code"),
                    ),
                  ),
                ),
                if (codeSent) ...[
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: working ? null : _sendCode,
                    child: const Text("Send a new code"),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
