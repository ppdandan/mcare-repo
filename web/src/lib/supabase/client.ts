import { createBrowserClient } from "@supabase/ssr";

/**
 * Creates a Supabase client for use in Client Components (browser).
 * This client runs in the browser and is used for real-time subscriptions,
 * client-side queries, and auth state management.
 *
 * Environment variables are read at build time by Next.js and
 * injected into the client bundle (NEXT_PUBLIC_ prefix).
 *
 * A single shared instance is reused across renders and components: creating
 * a new browser client on every render re-initializes the auth session and
 * can trigger redundant token refreshes and re-subscriptions.
 */
let browserClient: ReturnType<typeof createBrowserClient> | null = null;

export function createClient() {
  if (!browserClient) {
    browserClient = createBrowserClient(
      process.env.NEXT_PUBLIC_SUPABASE_URL!,
      process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!
    );
  }
  return browserClient;
}
