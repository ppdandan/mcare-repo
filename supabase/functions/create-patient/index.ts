import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.0";

const allowedOrigin = Deno.env.get("WEB_APP_ORIGIN") ?? "";
const headersFor = (origin: string | null) => ({
  ...(origin && allowedOrigin && origin === allowedOrigin
    ? { "Access-Control-Allow-Origin": allowedOrigin, Vary: "Origin" }
    : {}),
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
});

const STAFF_ROLES = ["admin", "doctor", "nurse", "receptionist"];
const SEX_VALUES = ["female", "male", "prefer_not_to_say"];

function randomTempPassword(): string {
  const bytes = new Uint8Array(24);
  crypto.getRandomValues(bytes);
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/[^A-Za-z0-9]/g, "").slice(0, 20) + "Aa1!";
}

serve(async (request) => {
  const headers = headersFor(request.headers.get("origin"));
  if (request.method === "OPTIONS") return new Response("ok", { headers });
  if (request.method !== "POST") {
    return Response.json({ error: "Method not allowed" }, { status: 405, headers });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const authorization = request.headers.get("Authorization");
  if (!supabaseUrl || !anonKey || !serviceKey || !authorization) {
    return Response.json({ error: "Patient registration is not configured" }, { status: 503, headers });
  }

  try {
    const callerClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authorization } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: { user }, error: userError } = await callerClient.auth.getUser();
    if (userError || !user) {
      return Response.json({ error: "Authentication is required" }, { status: 401, headers });
    }

    const { data: callerProfile, error: profileError } = await callerClient
      .from("profiles").select("role").eq("id", user.id).maybeSingle();
    if (profileError || !STAFF_ROLES.includes(callerProfile?.role ?? "")) {
      return Response.json({ error: "Staff access is required" }, { status: 403, headers });
    }

    const body = await request.json();
    const fullName = typeof body.full_name === "string" ? body.full_name.trim() : "";
    const email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
    const phone = typeof body.phone === "string" ? body.phone.trim() : "";
    const sex = body.sex ?? null;
    const dateOfBirth = typeof body.date_of_birth === "string" && body.date_of_birth.trim() ? body.date_of_birth.trim() : null;
    const address = typeof body.address === "string" && body.address.trim() ? body.address.trim() : null;
    const emergencyContactName = typeof body.emergency_contact_name === "string" && body.emergency_contact_name.trim() ? body.emergency_contact_name.trim() : null;
    const emergencyContactPhone = typeof body.emergency_contact_phone === "string" && body.emergency_contact_phone.trim() ? body.emergency_contact_phone.trim() : null;
    const bloodType = typeof body.blood_type === "string" && body.blood_type.trim() ? body.blood_type.trim() : null;
    const allergies = typeof body.allergies === "string" && body.allergies.trim() ? body.allergies.trim() : null;
    const obstetricHistory = typeof body.obstetric_history === "string" && body.obstetric_history.trim() ? body.obstetric_history.trim() : null;

    if (!fullName || !/^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$/.test(email)) {
      return Response.json({ error: "Enter a valid name and email" }, { status: 400, headers });
    }
    if (sex !== null && !SEX_VALUES.includes(sex)) {
      return Response.json({ error: "Invalid sex value" }, { status: 400, headers });
    }
    if (dateOfBirth && !/^\\d{4}-\\d{2}-\\d{2}$/.test(dateOfBirth)) {
      return Response.json({ error: "Date of birth must be YYYY-MM-DD" }, { status: 400, headers });
    }

    const adminClient = createClient(supabaseUrl, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const tempPassword = randomTempPassword();
    const { data: created, error: createError } = await adminClient.auth.admin.createUser({
      email,
      password: tempPassword,
      email_confirm: true,
      user_metadata: {
        full_name: fullName,
        phone: phone || null,
        sex,
        date_of_birth: dateOfBirth,
        address,
        emergency_contact_name: emergencyContactName,
        emergency_contact_phone: emergencyContactPhone,
        blood_type: bloodType,
        allergies,
        obstetric_history: obstetricHistory,
        privacy_consent: true,
        role: "patient",
      },
    });
    if (createError || !created.user) {
      return Response.json({ error: createError?.message ?? "Could not register this patient" }, { status: 400, headers });
    }

    // handle_new_user() trigger creates profiles/patients rows. Ensure role is patient
    // (trigger already forces it) and fill any fields the trigger did not copy.
    await adminClient.from("profiles")
      .update({ role: "patient", full_name: fullName, phone: phone || null, sex, date_of_birth: dateOfBirth, address })
      .eq("id", created.user.id);

    // Return the temp password exactly once so staff can hand it to the patient.
    // Never log it.
    return Response.json({ user_id: created.user.id, email, temp_password: tempPassword }, { status: 201, headers });
  } catch (error) {
    console.error("Patient registration failed", error);
    return Response.json({ error: "Patient registration failed. Try again or contact the administrator." }, { status: 500, headers });
  }
});
