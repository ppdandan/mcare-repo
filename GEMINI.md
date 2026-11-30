<!-- GSD:project-start source:PROJECT.md -->

## Project

**M-Care Clinic System**

M-Care is a clinic management system for M-Care OB-GYN and Ultrasound Clinic in Balibago, Angeles City. It has two clients over one Supabase/Postgres backend: a React Native (Expo) patient mobile app and a Next.js staff/admin web dashboard, with a shared TypeScript types/theme package (`@m-care/shared`). Patients register, book appointments, track the booking lifecycle in real time, view medical records and payment records; staff manage patients, appointments, medical records, inventory, schedules, and analytics.

**Core Value:** Patients self-serve discovery, booking, and status tracking without receptionist phone triage, while the database enforces double-booking constraints and the clinic keeps full DPA 2012 (RA 10173) audit coverage of clinical record access.

### Constraints

- **Tech Stack**: React Native (Expo SDK 54, TypeScript) for mobile; Next.js 15 on Cloudflare Workers (OpenNext) for web; Supabase (Postgres + RLS + Realtime + Edge Functions) for backend.
- **Database**: Single Supabase Postgres database, migrated via `supabase/migrations/` (00001–00044). RLS is enabled on every table; all access goes through Postgres functions/RPCs and RLS policies, not direct client table writes.
- **Execution Mode**: Monorepo (npm workspaces `mobile`, `web`, `shared`); production-grade implementation.
- **Reliability**: Server-side validation in `book_appointment`, `report_walk_in_visit`, and workflow RPCs; client-side values are never trusted for booking rules.

<!-- GSD:project-end -->

<!-- GSD:stack-start source:STACK.md -->

## Technology Stack

- **Mobile**: React Native 0.81.5, Expo SDK 54, expo-router, Expo Push (notifications), SecureStore
- **Web**: Next.js 15.5, React 19, daisyUI, recharts, `@supabase/ssr`
- **Backend**: Supabase — Postgres 15, Row Level Security, Realtime, PostgREST RPCs, Edge Functions (Deno)
- **Shared**: `@m-care/shared` — TypeScript types, design tokens, Manila-time formatting helpers
- **Tooling**: TypeScript strict, ESLint, Node's built-in test runner (`node --test`), GitHub Actions CI

<!-- GSD:stack-end -->

<!-- GSD:conventions-start source:CONVENTIONS.md -->

## Conventions

- **Single source of truth**: all booking, workflow, and clinical rules are enforced in Postgres (SECURITY DEFINER functions + RLS), never only in UI code.
- **Manila time**: all date/time logic uses `Asia/Manila` via `@m-care/shared` helpers; weekday-only bookings.
- **Audit everything clinical**: medical record views and writes are audit-logged (`audit_logs`, `log_medical_record_access`).
- **Fail closed**: mobile client fails closed if Supabase env vars are missing; record views fail closed if the audit RPC fails.
- **No secrets in repo**: env placeholders only (`.env.example`); the mobile app takes `EXPO_PUBLIC_SUPABASE_*` at build time; Edge Functions authenticate callers.

<!-- GSD:conventions-end -->

<!-- GSD:architecture-start source:ARCHITECTURE.md -->

## Architecture

```
Patient (Expo RN) ─┐
                  ├─→ Supabase (Postgres + RLS + Realtime)
Staff (Next.js) ─┘        ├─ PostgREST RPCs: book_appointment, get_available_slots,
                          │  report_walk_in_visit, staff_book_walk_in, workflow
                          ├─ Edge Functions: create-staff, create-patient,
                          │  delete-account, dispatch-appointment-notification,
                          │  send-reminders
                          └─ Realtime channels (appointments, records, notifications)
```

Web is deployed as a Cloudflare Worker (`web/wrangler.jsonc`); mobile is distributed via EAS builds. See `README.md`, `docs/DESIGN.md`, and `PRODUCTION_RUNBOOK.md` for details.

<!-- GSD:architecture-end -->

<!-- GSD:skills-start source:skills/ -->

## Project Skills

None defined. Use `docs/LOCAL_TESTS.md` (local test stack) and `docs/CLOUDFLARE_DEPLOY.md` (web deploy) as operational references.

<!-- GSD:skills-end -->

<!-- GSD:workflow-start source:GSD defaults -->

## GSD Workflow Enforcement

None configured for this session; see `README.md` for the contribution workflow and `.github/workflows/ci.yml` for automated checks.

<!-- GSD:workflow-end -->

<!-- GSD:profile-start -->

## Developer Profile

Workspace-managed; no separate profile configured.

<!-- GSD:profile-end -->
