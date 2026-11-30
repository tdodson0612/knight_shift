import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:knight_shift/core/services/invite_service.dart';
import 'package:knight_shift/core/services/validation_service.dart';
import 'package:knight_shift/core/utils/friendly_error.dart';
import 'package:knight_shift/features/auth/forgot_password_screen.dart';
import 'package:knight_shift/features/auth/signup_screen.dart';
import 'package:knight_shift/main.dart';

void main() {
  group('ValidationService.validateSignup', () {
    test('requires a name', () {
      expect(
        ValidationService.validateSignup(
            name: '  ', email: 'a@b.com', password: 'longenough'),
        'Enter your name',
      );
    });

    test('requires a valid email', () {
      expect(
        ValidationService.validateSignup(
            name: 'Pat', email: 'not-an-email', password: 'longenough'),
        'Invalid email format',
      );
    });

    test('requires 8+ character password', () {
      expect(
        ValidationService.validateSignup(
            name: 'Pat', email: 'a@b.com', password: 'short'),
        'Use at least 8 characters for your password',
      );
    });

    test('accepts a complete form', () {
      expect(
        ValidationService.validateSignup(
            name: 'Pat Lee', email: 'pat@b.com', password: 'longenough'),
        isNull,
      );
    });
  });

  group('friendlyError', () {
    test('shows server messages as-is', () {
      expect(
        friendlyError(const PostgrestException(message: 'You are already clocked in')),
        'You are already clocked in',
      );
    });

    test('drops the "Exception:" prefix', () {
      expect(friendlyError(Exception('Enter a company name')), 'Enter a company name');
    });
  });

  test('invite message names the company and email', () {
    final message = InviteService.inviteMessage(
      companyName: 'Rogue Diner',
      email: 'pat@example.com',
    );
    expect(message, contains('Rogue Diner'));
    expect(message, contains('pat@example.com'));
  });

  testWidgets('signed-out users see the welcome screen', (tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    expect(find.text('Sign In'), findsOneWidget);
    expect(find.text('Create account'), findsOneWidget);
  });

  testWidgets('sign-up asks for a name before contacting the server',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SignupScreen()));

    await tester.tap(find.text('Create Account'));
    await tester.pump();

    expect(find.text('Enter your name'), findsOneWidget);
  });

  testWidgets('forgot password starts by asking for an email', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ForgotPasswordScreen(initialEmail: 'pat@b.com')),
    );

    expect(find.text('Send code'), findsOneWidget);
    expect(find.text('pat@b.com'), findsOneWidget);
  });
}
