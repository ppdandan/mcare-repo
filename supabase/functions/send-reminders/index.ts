// Supabase Edge Function: Send Appointment Reminders via Expo Push Notification API
// Triggered on schedule (e.g. every 15 minutes) via Supabase Cron / pg_cron.
// This function holds the service-role key, so it MUST NOT be callable by
// anonymous clients. Callers must present the service-role key as a Bearer
// token (Cron sends it) or a CRON_SECRET header if configured.

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.0";

const corsHeaders = {
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-cron-secret",
};

interface ExpoPushMessage {
  to: string;
  sound?: "default" | null;
  title: string;
  body: string;
  data?: Record<string, unknown>;
  priority?: "default" | "normal" | "high";
}

function isAuthorized(req: Request): boolean {
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const cronSecret = Deno.env.get("CRON_SECRET") ?? "";
  const auth = req.headers.get("Authorization") ?? "";
  if (serviceKey && auth === `Bearer ${serviceKey}`) return true;
  if (cronSecret && req.headers.get("x-cron-secret") === cronSecret) return true;
  return false;
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
  if (!isAuthorized(req)) {
    return new Response(JSON.stringify({ error: "Unauthorized" }), {
      status: 401,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const supabase = createClient(supabaseUrl, supabaseServiceKey);

    // 1. Run database function to generate 24h & 2h notification records
    const { data: generatedCount, error: rpcError } = await supabase.rpc(
      "dispatch_appointment_reminders"
    );

    if (rpcError) {
      console.error("RPC Error:", rpcError);
    }

    // 2. Query recent unpushed notifications (created in last 30 minutes)
    const thirtyMinsAgo = new Date(Date.now() - 30 * 60 * 1000).toISOString();
    const { data: notifications, error: notifError } = await supabase
      .from("notifications")
      .select(`
        id,
        user_id,
        title,
        body,
        created_at
      `)
      .not("reminder_kind", "is", null)
      .is("push_sent_at", null)
      .gte("created_at", thirtyMinsAgo)
      .order("created_at", { ascending: true })
      .limit(100);

    if (notifError) throw notifError;
    if (!notifications || notifications.length === 0) {
      return new Response(
        JSON.stringify({
          success: true,
          message: "No pending reminders to dispatch.",
          generated: generatedCount || 0,
        }),
        { headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // 3. For each notification, look up ALL of the user's Expo push tokens
    // (a user may have multiple devices; maybeSingle() would error).
    const pushMessages: ExpoPushMessage[] = [];

    for (const notif of notifications) {
      const { data: tokenRows } = await supabase
        .from("push_tokens")
        .select("expo_push_token")
        .eq("user_id", notif.user_id);

      if (tokenRows && tokenRows.length > 0) {
        const { data: claimed, error: claimError } = await supabase.rpc("claim_reminder_push", {
          p_notification_id: notif.id,
        });
        if (claimError) throw claimError;
        if (!claimed) continue;
        for (const row of tokenRows) {
          if (row.expo_push_token) {
            pushMessages.push({
              to: row.expo_push_token,
              sound: "default",
              title: notif.title,
              body: notif.body,
              priority: "high",
              data: { notificationId: notif.id },
            });
          }
        }
      }
    }

    // 4. Send messages in batch to Expo Push Notification Service
    let sentCount = 0;
    if (pushMessages.length > 0) {
      const expoRes = await fetch("https://exp.host/--/api/v2/push/send", {
        method: "POST",
        headers: {
          "Accept": "application/json",
          "Accept-encoding": "gzip, deflate",
          "Content-Type": "application/json",
        },
        body: JSON.stringify(pushMessages),
      });

      const expoData = await expoRes.json();
      if (!expoRes.ok || !Array.isArray(expoData.data)) {
        throw new Error("The push service did not confirm delivery.");
      }
      for (const [index, ticket] of expoData.data.entries()) {
        if (ticket.status === "ok") {
          sentCount++;
        } else if (ticket.status === "error") {
          const { error } = await supabase.from("notifications")
            .update({ push_sent_at: null }).eq("id", pushMessages[index].data?.notificationId);
          if (error) throw error;
        }
      }
    }

    return new Response(
      JSON.stringify({
        success: true,
        generatedReminders: generatedCount || 0,
        pushNotificationsSent: sentCount,
      }),
      { headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : "Unknown error";
    return new Response(JSON.stringify({ error: message }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
