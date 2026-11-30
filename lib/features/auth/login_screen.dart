// lib/features/auth/login_screen.dart

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/utils/friendly_error.dart';
import '../company/company_gate.dart';
import 'forgot_password_screen.dart';
import 'signup_screen.dart';
import 'verify_email_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();

  bool loading = false;

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> login() async {
    final email = emailController.text.trim().toLowerCase();
    setState(() => loading = true);

    try {
      await Supabase.instance.client.auth.signInWithPassword(
        email: email,
        password: passwordController.text.trim(),
      );

      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const CompanyGate()),
      );
    } catch (e) {
      if (!mounted) return;
      final notConfirmed = e is AuthException &&
          e.message.toLowerCase().contains('not confirmed');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            notConfirmed
                ? "Login failed: please confirm your email first."
                : "Login failed: ${friendlyError(e)}",
          ),
          action: notConfirmed
              ? SnackBarAction(
                  label: "Enter code",
                  onPressed: () => _openVerify(email),
                )
              : null,
        ),
      );
    }

    if (mounted) setState(() => loading = false);
  }

  void _openVerify(String email) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => VerifyEmailScreen(email: email)),
    );
  }

  void _openForgotPassword() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ForgotPasswordScreen(
          initialEmail: emailController.text.trim().toLowerCase(),
        ),
      ),
    );
  }

  void _openSignup() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SignupScreen()),
    );
    // SignupScreen navigates to a fresh CompanyGate itself on success
    // (pushAndRemoveUntil), so nothing to do on return here.
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Image.asset(
                  'assets/images/knightshiftlogo.png',
                  height: 100,
                ),
                const SizedBox(height: 24),
                const Text(
                  "Knight Shift",
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  "Workforce management platform",
                  style: TextStyle(
                    fontSize: 15,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 36),

                TextField(
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: "Email",
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                ),
                const SizedBox(height: 16),

                TextField(
                  controller: passwordController,
                  obscureText: true,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: "Password",
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                ),
                const SizedBox(height: 24),

              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: loading ? null : login,
                  child: Text(
                    loading ? "Loading..." : "Login",
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ),

                const SizedBox(height: 12),

                TextButton(
                  onPressed: loading ? null : _openForgotPassword,
                  child: const Text("Forgot password?"),
                ),
                TextButton(
                  onPressed: loading ? null : _openSignup,
                  child: const Text("Create account"),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}