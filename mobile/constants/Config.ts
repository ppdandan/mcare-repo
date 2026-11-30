/**
 * M-Care App Configuration
 *
 * Central place for app-wide configuration constants.
 * Supabase URL and anon key MUST be set via EXPO_PUBLIC_* environment
 * variables (local .env or EAS environment). There are intentionally
 * no hardcoded fallbacks: silently pointing a production build at the
 * dev project would leak patient data into the wrong database.
 */

import Constants from 'expo-constants';

// ── Supabase Configuration ──────────────────────────────────
// In Expo, variables prefixed with EXPO_PUBLIC_ are automatically inlined.
function requiredEnv(name: string, value: string | undefined): string {
  if (!value) {
    throw new Error(
      `Missing ${name}. Set it in mobile/.env for local dev or in the EAS environment for builds. ` +
      `See mobile/.env.example.`
    );
  }
  return value;
}

export const SUPABASE_URL: string = requiredEnv(
  'EXPO_PUBLIC_SUPABASE_URL',
  process.env.EXPO_PUBLIC_SUPABASE_URL ??
    (Constants.expoConfig?.extra?.supabaseUrl as string | undefined)
);

export const SUPABASE_ANON_KEY: string = requiredEnv(
  'EXPO_PUBLIC_SUPABASE_ANON_KEY',
  process.env.EXPO_PUBLIC_SUPABASE_ANON_KEY ??
    (Constants.expoConfig?.extra?.supabaseAnonKey as string | undefined)
);

// ── App Info ────────────────────────────────────────────────
export const APP_NAME = 'M-Care';
export const APP_VERSION = Constants.expoConfig?.version ?? '1.0.0';
export const APP_DESCRIPTION = 'OB-GYN Patient Care Management';

// ── Pagination ──────────────────────────────────────────────
export const DEFAULT_PAGE_SIZE = 20;
export const APPOINTMENTS_PAGE_SIZE = 10;
export const RECORDS_PAGE_SIZE = 10;

// ── Date/Time Formatting ────────────────────────────────────
export const DATE_FORMAT = 'MMM dd, yyyy';          // e.g. "Oct 21, 2026"
export const TIME_FORMAT = 'hh:mm a';               // e.g. "02:30 PM"
export const DATETIME_FORMAT = 'MMM dd, yyyy hh:mm a';

// ── Appointment Constraints ─────────────────────────────────
// Enforced server-side by book_appointment (migration 00043); mirrored
// here for client-side hints only.
export const MIN_BOOKING_HOURS_AHEAD = 24;  // Must book at least 24h in advance
export const MAX_BOOKING_DAYS_AHEAD = 90;   // Can book up to 90 days ahead
export const APPOINTMENT_SLOT_MINUTES = 30; // Each slot is 30 minutes

// ── Allowed Roles ───────────────────────────────────────────
// Only patients can use this mobile app
export const ALLOWED_ROLES = ['patient'] as const;
