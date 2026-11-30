// lib/features/legal/privacy_terms_screen.dart
//
// Plain-language privacy policy and terms of use, shown from sign-up
// and Settings. Only describes what the app actually does.

import 'package:flutter/material.dart';

const String supportEmail = 'terrydodsondev@gmail.com';

class PrivacyTermsScreen extends StatelessWidget {
  const PrivacyTermsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy & Terms')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: const [
            _Heading('Privacy Policy'),
            _Body('Last updated: November 30, 2026'),
            _Body(
              'Knight Shift helps small teams schedule shifts and track '
              'hours. This explains what the app stores and why.',
            ),
            _Sub('What we store'),
            _Bullet(
              'Your name and email address, so you can sign in and '
              'your team can see who is working.',
            ),
            _Bullet(
              'The teams you belong to and your role (employee, '
              'manager, admin or accountant).',
            ),
            _Bullet(
              'Your shifts, shift requests, swaps, time-off requests '
              'and availability.',
            ),
            _Bullet(
              'Your clock-in and clock-out times, and pay rates and '
              'payroll totals your manager enters.',
            ),
            _Bullet(
              'A photo when you clock in, only if your team turns '
              'that on.',
            ),
            _Bullet('Comments, checklists and incident reports you write.'),
            _Sub('Location'),
            _Body(
              'If your team requires it, the app checks your location when '
              'you clock in to confirm you are at the job site. The location '
              'is only used for that check and is not saved.',
            ),
            _Sub('Who can see it'),
            _Body(
              'Managers and admins on your team can see the team schedule, '
              'time cards and payroll. Accountants on your team can see '
              'payroll. Coworkers can see the schedule and names. We do not '
              'sell your information or use it for ads.',
            ),
            _Sub('Where it is kept'),
            _Body(
              'Data is stored with Supabase, our database and sign-in '
              'provider. If your company pays for a subscription, payments '
              'are handled by Stripe; the app never sees card numbers.',
            ),
            _Sub('Deleting your account'),
            _Body(
              'You can delete your account any time in Settings → Delete my '
              'account. This removes your sign-in, profile and comments. '
              'Work records your employer must keep (past shifts, punches '
              'and payroll) stay with your employer.',
            ),
            _Sub('Contact'),
            _Body('Questions or requests: $supportEmail'),
            SizedBox(height: 24),
            Divider(),
            SizedBox(height: 16),
            _Heading('Terms of Use'),
            _Body('Last updated: November 30, 2026'),
            _Bullet(
              'Use Knight Shift only for real work scheduling and time '
              'tracking for your team.',
            ),
            _Bullet(
              'Keep your password private. You are responsible for '
              'what happens under your account.',
            ),
            _Bullet(
              'Managers are responsible for checking hours and pay '
              'before paying anyone. Knight Shift does the math, but it '
              'is not a payroll service, accountant or lawyer.',
            ),
            _Bullet(
              'The Legal Reference screen is general information, '
              'not legal advice.',
            ),
            _Bullet(
              'The app is provided as is. We work to keep it running '
              'and your data safe, but we can\'t promise it will never '
              'have errors or downtime.',
            ),
            _Bullet(
              'We may update these terms. If we make a big change, '
              'we will tell you in the app.',
            ),
            _Body('Questions: $supportEmail'),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;
  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );
}

class _Sub extends StatelessWidget {
  final String text;
  const _Sub(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 4),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
    ),
  );
}

class _Body extends StatelessWidget {
  final String text;
  const _Body(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(text, style: const TextStyle(height: 1.4)),
  );
}

class _Bullet extends StatelessWidget {
  final String text;
  const _Bullet(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('•  '),
        Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
      ],
    ),
  );
}
