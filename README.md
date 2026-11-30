# M-Care Clinic System

**M-Care OB-GYN and Ultrasound Clinic** — Balibago, Angeles City

## Mobile App (Patient-Facing)
- **Framework**: React Native + Expo SDK 54
- **Package**: `com.dandan03.mcare` (Android)
- **Routing**: Expo Router with nested `(tabs)` route groups
- **Screens**:
  - **Auth**: Welcome, Login, OTP, forgot password
  - **Home**: Greeting, upcoming appointment, action shortcuts (Book Appointment, My Clinic Visits, Message Clinic Staff)
  - **Booking**: 4-step wizard — service → date → time → review; rejects weekends, past dates and double-bookings server-side via `book_appointment`
  - **Appointments**: Upcoming/history tabs, realtime status updates, cancel with confirmation, walk-in visit reporting
  - **Records**: Read-only medical records; view opens only after a DPA 2012 audit log RPC succeeds; verified chart badge; RLS-scoped to signed-in patient
  - **Profile**: Personal details, emergency contact, blood type chips, allergies, obstetric history; save and sign-out
  - **Notifications**: Live alerts for appointment confirmations, reschedules, visit reminders; mark all as read
  - **Transactions**: Read-only payment history records; view voided/active transactions; records only, no payments collected
  - **Inquiry**: Messaging channel to clinic staff

- **Timezone**: Asia/Manila; bookings weekdays only; database enforces this
- **Doctor**: Dr. Bernice Paule, OB-GYNE / Sonologist (sole practitioner)
- **Push notifications**: Via Expo push token registration (`push_tokens`); tokens are deleted on sign-out
- **Design tokens**: Shared `shared/theme.ts` — color, typography, spacing, radius

## Web Admin & Staff Dashboard
- **Framework**: Next.js 15 with daisyUI
- **Hosting**: Cloudflare Workers via OpenNext
- **Auth**: Supabase Auth (session protected; do not modify `web/src/lib/supabase`, middleware, env vars, wrangler.jsonc, open-next.config.ts)
- **Screens**:
  - **Dashboard layout**: Fixed, retractable sidebar (collapsed `w-16` / expanded `w-72`); content auto-adjusts
  - **Patients**: Search, paginated table, patient registration via the `create-patient` Edge Function (one-time password returned once)
  - **Staff**: Staff/doctor/nurse account creation via the `create-staff` Edge Function (email invitation, no temp password)
  - **Appointments**: Approval workflow with role checks; calendar views (day/week/month); 23P01 overlap handling; realtime sync; walk-in booking and patient push dispatch
  - **Medical records**: Role-separated editing (nurse: vitals; doctor: diagnosis/Rx; enforced by trigger `trg_enforce_medical_record_role_fields`); audit-logged views; RLS-protected
  - **Inventory**: Stock ledger with consumption records, admin-only RPCs, consumption chart in analytics
  - **Schedules**: Doctor schedule management
  - **Analytics**: Registration trends, appointment trends, status distribution, top services; 7d/30d/90d/all filters
  - **Reports**: Transaction summary CSV export (count, not-voided amount, voided count per date range)

- **RLS**: Enabled on every table; policies enforce role-based access (staff vs patient vs public)
- **Edge Functions**: `create-staff`, `create-patient`, `delete-account`, `dispatch-appointment-notification`, `send-reminders`; RPCs `get_available_slots`, `book_appointment`, `report_walk_in_visit`, `staff_book_walk_in`
- **Timezone**: Asia/Manila for all appointment boundaries

## Shared Types
- **Package**: `@m-care/shared` — color tokens, typography scale, spacing scale, radius values, format utilities (`formatManilaDate`, `formatManilaDateTime`, `formatAmount`)
- **Types**: `AppointmentWithDetails`, `MedicalRecordWithDetails`, `TransactionWithAppointment`, `Notification`, `PatientProfile`, `DoctorProfile`, `Service`

## Database (Supabase)
- **Migrations**: `supabase/migrations/00001` through `00044`. `supabase/full_schema.sql` is a convenience dump that may lag the migration chain — apply migrations, not the dump.
- **Key tables**: `profiles`, `patients`, `doctors`, `services`, `appointments`, `medical_records`, `transactions`, `inventory_items`, `inventory_consumption`, `schedule_exceptions`, `audit_logs`, `notifications`, `push_tokens`
- **RLS policies**: `00007_rls_policies.sql` — patient-scoped selects, staff inserts/updates, void restrictions
- **Audit trigger**: logs every medical record view via `log_medical_record_access` RPC (RA 10173 / DPA 2012 compliance)
- **Constraints**: GiST `no_doctor_double_booking` on appointments; CHECK on transaction void metadata; weekend rejection in `book_appointment`; booking window (24h–90d ahead) in `book_appointment`
- **No payments collected**: Transactions are record-only; amounts stored as PHP (Philippine Peso)

## Testing
- `npm run typecheck` — TypeScript across `shared`, `web`, `mobile`
- `npm run test:unit` — unit tests for shared helpers (`shared/tests/`)
- `npm run test:supabase` — integration tests in `supabase/tests/`; require a local Supabase stack (see `docs/LOCAL_TESTS.md`)
- `npm run lint` — ESLint in `web` and `mobile`
- CI runs on GitHub Actions (`.github/workflows/ci.yml`)

## Development
- Mobile config is injected via environment (`EXPO_PUBLIC_SUPABASE_URL`, `EXPO_PUBLIC_SUPABASE_ANON_KEY`); see `mobile/.env.example`. The app fails closed if they are missing.
- Web env: see `web/.env.example` (placeholders only — never commit real keys).
- See `docs/LOCAL_TESTS.md` for the local test stack, `docs/CLOUDFLARE_DEPLOY.md` for deployment, and `PRODUCTION_RUNBOOK.md` for release procedure.
