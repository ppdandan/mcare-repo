# Mobile redesign review

This branch keeps the clinic's existing Supabase authentication, appointment RPCs,
patient-scoped data queries and record-access logging. The mobile interface uses
the existing M-Care logo and shared rose/plum design tokens. No generated media,
new runtime dependencies, database migrations or web-admin changes are required.

## Local verification

From the repository root, with the test environment configured and an Android
emulator or test device ready:

```sh
npm ci
npm exec --workspace=mobile -- tsc --noEmit -p tsconfig.json
npm run dev:mobile
```

Use a staging Supabase environment and fictional patient accounts only. Do not
use live clinic patient data in screenshots, test recordings or shared reports.

## Device acceptance checklist

- [ ] Auth: welcome, sign-in, email OTP, invalid credentials, reset request.
- [ ] Registration: back/continue retains inputs; invalid dates, mismatched
  passwords and missing consent block submit; unknown blood type stays unset.
- [ ] Home: loading, failed fetch, no appointment, pending and confirmed visits.
- [ ] Book: choose service, date and live slot; confirm request, check conflict
  recovery and rescheduled/cancelled states.
- [ ] Visits: upcoming/history, cancellation confirmation, contact clinic.
- [ ] Records: loading/error/empty/search/results; authorized detail access
  and audit logging checked using a test account.
- [ ] Inquiries: new message, pending/replied/closed status and failed-send retry.
- [ ] Notifications: all/unread, mark one and mark all; failed update does not
  falsely mark anything as read.
- [ ] Payments: all/recorded/voided filters, totals exclude voided records,
  currencies not combined, no online checkout.
- [ ] Profile and privacy: editable details, optional health fields, sign out,
  clinic-reviewed privacy policy and separate account deletion testing.
- [ ] Layout: compact Android display, large font setting, keyboard visibility,
  screen reader labels, reduced motion, scrolling, safe-area and tab navigation.

## Current checks

Source parsing and critical emit diagnostics passed using a locally available
TypeScript 7 compiler with full semantic checks disabled. Targeted Biome lint
checks, static navigation-target checks, registration date/email validation
cases and payment-filter/total assertions passed. These are not a substitute
for the project-pinned TypeScript/Expo build, real backend integration tests or
device and accessibility review. The draft branch has not been deployed.

## Expo web preview (December 25, 2026)

- Installed the locked mobile and shared workspace dependencies; the project's
  pinned TypeScript compiler passed with `--noEmit -p mobile/tsconfig.json`.
- Expo web export passed with a loopback-only Supabase fixture endpoint. SPA
  output avoids the observed static HTML hydration mismatch; native output
  is unchanged.
- Moved Supabase profile queries outside its authentication-state callback
  to avoid holding the auth session lock during database requests; profile
  writes to React state are guarded by the current user ID.
- Rendered at 390 × 844 CSS pixels in Chromium: welcome, login, home, visits,
  booking service step, records, alerts, payments, inquiries and profile.
- Fixture-based browser tests passed: password sign-in, session restoration,
  records search/no-result state, voided payment filtering and mark-all-read
  with unread filtering. All displayed accounts and records were fictional.

The fixture API does not implement Supabase Realtime or actual clinical data
persistence. Real authentication, booking submission, authorization/RLS,
email delivery, push notifications, Android/iOS behavior and the full device
acceptance checklist still require separate staging/device verification.
