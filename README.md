# Knight Shift

Scheduling, time clock and payroll for small teams. Managers build the
week's schedule, employees see their shifts, swap and pick up open
shifts, and clock in and out. Payroll is worked out from punched hours,
with daily and weekly overtime.

Built with Flutter (iOS and Android) and Supabase (database, sign-in,
Edge Functions). Billing uses Stripe.

## Features

- **Schedule** — week view, open shifts, shift requests, swaps between
  coworkers (manager approves), repeating shifts, copy last week.
- **Time clock** — clock in and out, with optional photo and job-site
  location check.
- **Payroll** — pay from punched hours only; flags people with shifts
  but no punches; overtime counts each hour once; CSV export.
- **Team** — email invites, roles (employee, manager, admin,
  accountant), time off, availability, skills, incident reports.
- **Account** — email codes for sign-up and password reset, delete my
  account, privacy policy and terms in the app.

## Plans

Every plan has every feature; price depends on team size. New companies
get a 30-day free trial.

| Plan     | Price  | People |
|----------|--------|--------|
| Small    | $15/mo | up to 10 |
| Team     | $35/mo | up to 30 |
| Business | $69/mo | up to 75 |

## Project layout

```
lib/
  core/services/   Supabase calls and business rules (shifts, payroll, overtime…)
  core/utils/      Small helpers (dates, friendly error messages)
  core/theme/      Brand colors and app theme
  features/        One folder per screen area (auth, manager, scheduling, payroll…)
  shared/models/   Data classes
supabase/
  migrations/      Database changes, oldest first
  functions/       Edge Functions (Stripe checkout/portal/webhook, push)
test/              Unit and widget tests
docs/              Setup guides and the public privacy policy page
```

## Running it

Requires Flutter 3.47 or newer.

```
flutter pub get
flutter run
flutter analyze
flutter test
```

The app connects to the Supabase project named in
`lib/core/services/supabase_service.dart`. That file holds only the
public (anon) key, which is safe in the app.

## Secrets

The app contains no secrets. Stripe and Firebase keys live only in
Supabase Edge Function secrets — see [`.env.example`](.env.example) for
the full list. Never commit real values.

Android release signing reads `android/key.properties` (not in Git).
Without it, release builds fall back to the debug key.

## Database changes

New database changes go in `supabase/migrations/` as a dated `.sql`
file. Each one is written to be safe to run twice and ends with check
rows showing it worked. Run it in Supabase → SQL Editor.

## Checks

GitHub runs `flutter analyze` and `flutter test` on every push
(`.github/workflows/checks.yml`).

## Contact

terrydodsondev@gmail.com
