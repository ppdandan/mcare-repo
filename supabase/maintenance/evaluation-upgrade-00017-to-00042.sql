-- M-Care guarded upgrade from 00017 through 00042.
-- Run the entire script, not selected lines. Default mode is ROLLBACK for rehearsal.
-- Only change the final ROLLBACK to COMMIT after successful rehearsal.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = public, extensions, pg_temp;
DO $guard$
BEGIN
  IF (SELECT count(*) FROM supabase_migrations.schema_migrations) <> 17
     OR (SELECT max(version) FROM supabase_migrations.schema_migrations) <> '00017' THEN
    RAISE EXCEPTION 'Unexpected migration history; stop and recheck';
  END IF;
END
$guard$;
LOCK TABLE public.patients, public.profiles, public.appointments, public.medical_records, auth.users IN SHARE ROW EXCLUSIVE MODE;
CREATE TEMP TABLE mcare_guard_patients ON COMMIT DROP AS SELECT id, md5(to_jsonb(p)::text) AS fingerprint FROM public.patients p;
CREATE TEMP TABLE mcare_guard_profiles ON COMMIT DROP AS SELECT id, md5(to_jsonb(p)::text) AS fingerprint FROM public.profiles p;
CREATE TEMP TABLE mcare_guard_users ON COMMIT DROP AS SELECT id, md5(to_jsonb(u)::text) AS fingerprint FROM auth.users u;
CREATE TEMP TABLE mcare_guard_appointments ON COMMIT DROP AS SELECT id FROM public.appointments;
CREATE TEMP TABLE mcare_guard_records ON COMMIT DROP AS SELECT id FROM public.medical_records;

-- === 00018_production_access_hardening ===
-- Restrict patient appointment changes to an explicit cancellation operation.
-- Staff retain their existing update workflow; RLS remains enabled.
DROP POLICY IF EXISTS "appointments_update_policy" ON appointments;

CREATE POLICY "appointments_update_policy"
  ON appointments FOR UPDATE
  TO authenticated
  USING (
    doctor_id = current_doctor_id()
    OR is_receptionist()
    OR is_admin()
  )
  WITH CHECK (
    doctor_id = current_doctor_id()
    OR is_receptionist()
    OR is_admin()
  );

CREATE OR REPLACE FUNCTION protect_doctor_appointment_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF current_user_role() = 'doctor' AND (
    NEW.patient_id IS DISTINCT FROM OLD.patient_id
    OR NEW.doctor_id IS DISTINCT FROM OLD.doctor_id
    OR NEW.service_id IS DISTINCT FROM OLD.service_id
    OR NEW.start_time IS DISTINCT FROM OLD.start_time
    OR NEW.end_time IS DISTINCT FROM OLD.end_time
    OR (NEW.status IS DISTINCT FROM OLD.status AND NEW.status <> 'completed')
  ) THEN
    RAISE EXCEPTION 'Doctors may update notes or mark an appointment completed only'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_doctor_appointment_fields ON appointments;
CREATE TRIGGER trg_protect_doctor_appointment_fields
  BEFORE UPDATE ON appointments
  FOR EACH ROW
  EXECUTE FUNCTION protect_doctor_appointment_fields();

CREATE OR REPLACE FUNCTION cancel_my_appointment(p_appointment_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  UPDATE appointments
     SET status = 'cancelled', updated_at = now()
   WHERE id = p_appointment_id
     AND patient_id = current_patient_id()
     AND status IN ('pending', 'approved', 'rescheduled');

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Appointment was not found or can no longer be cancelled'
      USING ERRCODE = 'P0001';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION cancel_my_appointment(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION cancel_my_appointment(uuid) TO authenticated;

-- Public signups must never be able to self-assign privileged roles via user
-- metadata. Staff roles are provisioned separately by a trusted administrator.
CREATE OR REPLACE FUNCTION handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_dob date;
  v_consent boolean;
BEGIN
  IF NEW.raw_user_meta_data->>'date_of_birth' IS NOT NULL
     AND NEW.raw_user_meta_data->>'date_of_birth' <> '' THEN
    BEGIN
      v_dob := (NEW.raw_user_meta_data->>'date_of_birth')::date;
    EXCEPTION WHEN OTHERS THEN
      v_dob := NULL;
    END;
  END IF;
  v_consent := COALESCE((NEW.raw_user_meta_data->>'privacy_consent')::boolean, true);

  INSERT INTO public.profiles (id, role, full_name, phone, date_of_birth, address, created_at)
  VALUES (
    NEW.id,
    'patient',
    COALESCE(NEW.raw_user_meta_data->>'full_name', split_part(NEW.email, '@', 1)),
    NEW.raw_user_meta_data->>'phone',
    v_dob,
    NEW.raw_user_meta_data->>'address',
    now()
  )
  ON CONFLICT (id) DO UPDATE SET
    full_name = EXCLUDED.full_name,
    phone = COALESCE(EXCLUDED.phone, profiles.phone);

  INSERT INTO public.patients (
    profile_id, emergency_contact_name, emergency_contact_phone, blood_type,
    allergies, obstetric_history, privacy_consent, privacy_consent_at
  ) VALUES (
    NEW.id,
    NEW.raw_user_meta_data->>'emergency_contact_name',
    NEW.raw_user_meta_data->>'emergency_contact_phone',
    NEW.raw_user_meta_data->>'blood_type',
    NEW.raw_user_meta_data->>'allergies',
    NEW.raw_user_meta_data->>'obstetric_history',
    v_consent,
    CASE WHEN v_consent THEN now() ELSE NULL END
  ) ON CONFLICT (profile_id) DO NOTHING;

  RETURN NEW;
END;
$$;

-- Audit inserts must be attributable only to the authenticated caller.
DROP POLICY IF EXISTS "audit_logs_insert_policy" ON audit_logs;
CREATE POLICY "audit_logs_insert_policy"
  ON audit_logs FOR INSERT
  TO authenticated
  WITH CHECK (user_id = auth.uid());


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00018','production_access_hardening', ARRAY[$mcare_sql$-- Restrict patient appointment changes to an explicit cancellation operation.
-- Staff retain their existing update workflow; RLS remains enabled.
DROP POLICY IF EXISTS "appointments_update_policy" ON appointments;

CREATE POLICY "appointments_update_policy"
  ON appointments FOR UPDATE
  TO authenticated
  USING (
    doctor_id = current_doctor_id()
    OR is_receptionist()
    OR is_admin()
  )
  WITH CHECK (
    doctor_id = current_doctor_id()
    OR is_receptionist()
    OR is_admin()
  );

CREATE OR REPLACE FUNCTION protect_doctor_appointment_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF current_user_role() = 'doctor' AND (
    NEW.patient_id IS DISTINCT FROM OLD.patient_id
    OR NEW.doctor_id IS DISTINCT FROM OLD.doctor_id
    OR NEW.service_id IS DISTINCT FROM OLD.service_id
    OR NEW.start_time IS DISTINCT FROM OLD.start_time
    OR NEW.end_time IS DISTINCT FROM OLD.end_time
    OR (NEW.status IS DISTINCT FROM OLD.status AND NEW.status <> 'completed')
  ) THEN
    RAISE EXCEPTION 'Doctors may update notes or mark an appointment completed only'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_doctor_appointment_fields ON appointments;
CREATE TRIGGER trg_protect_doctor_appointment_fields
  BEFORE UPDATE ON appointments
  FOR EACH ROW
  EXECUTE FUNCTION protect_doctor_appointment_fields();

CREATE OR REPLACE FUNCTION cancel_my_appointment(p_appointment_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  UPDATE appointments
     SET status = 'cancelled', updated_at = now()
   WHERE id = p_appointment_id
     AND patient_id = current_patient_id()
     AND status IN ('pending', 'approved', 'rescheduled');

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Appointment was not found or can no longer be cancelled'
      USING ERRCODE = 'P0001';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION cancel_my_appointment(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION cancel_my_appointment(uuid) TO authenticated;

-- Public signups must never be able to self-assign privileged roles via user
-- metadata. Staff roles are provisioned separately by a trusted administrator.
CREATE OR REPLACE FUNCTION handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_dob date;
  v_consent boolean;
BEGIN
  IF NEW.raw_user_meta_data->>'date_of_birth' IS NOT NULL
     AND NEW.raw_user_meta_data->>'date_of_birth' <> '' THEN
    BEGIN
      v_dob := (NEW.raw_user_meta_data->>'date_of_birth')::date;
    EXCEPTION WHEN OTHERS THEN
      v_dob := NULL;
    END;
  END IF;
  v_consent := COALESCE((NEW.raw_user_meta_data->>'privacy_consent')::boolean, true);

  INSERT INTO public.profiles (id, role, full_name, phone, date_of_birth, address, created_at)
  VALUES (
    NEW.id,
    'patient',
    COALESCE(NEW.raw_user_meta_data->>'full_name', split_part(NEW.email, '@', 1)),
    NEW.raw_user_meta_data->>'phone',
    v_dob,
    NEW.raw_user_meta_data->>'address',
    now()
  )
  ON CONFLICT (id) DO UPDATE SET
    full_name = EXCLUDED.full_name,
    phone = COALESCE(EXCLUDED.phone, profiles.phone);

  INSERT INTO public.patients (
    profile_id, emergency_contact_name, emergency_contact_phone, blood_type,
    allergies, obstetric_history, privacy_consent, privacy_consent_at
  ) VALUES (
    NEW.id,
    NEW.raw_user_meta_data->>'emergency_contact_name',
    NEW.raw_user_meta_data->>'emergency_contact_phone',
    NEW.raw_user_meta_data->>'blood_type',
    NEW.raw_user_meta_data->>'allergies',
    NEW.raw_user_meta_data->>'obstetric_history',
    v_consent,
    CASE WHEN v_consent THEN now() ELSE NULL END
  ) ON CONFLICT (profile_id) DO NOTHING;

  RETURN NEW;
END;
$$;

-- Audit inserts must be attributable only to the authenticated caller.
DROP POLICY IF EXISTS "audit_logs_insert_policy" ON audit_logs;
CREATE POLICY "audit_logs_insert_policy"
  ON audit_logs FOR INSERT
  TO authenticated
  WITH CHECK (user_id = auth.uid());
$mcare_sql$]);

-- === 00019_server_validated_booking_and_audit ===
-- Enforce patient booking constraints at the database boundary. Patients must
-- use book_appointment(); trusted staff retain direct inserts through RLS.
DROP POLICY IF EXISTS "appointments_insert_policy" ON public.appointments;
CREATE POLICY "appointments_insert_policy"
  ON public.appointments FOR INSERT
  TO authenticated
  WITH CHECK (is_staff());

CREATE OR REPLACE FUNCTION public.book_appointment(
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_patient_id uuid;
  v_duration integer;
  v_end_time timestamptz;
  v_appointment_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  v_patient_id := current_patient_id();
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'Patient access is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  SELECT s.duration_minutes INTO v_duration
  FROM public.services s
  WHERE s.id = p_service_id AND s.is_active = true;
  IF v_duration IS NULL OR v_duration < 1 THEN
    RAISE EXCEPTION 'The selected service is unavailable'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.doctors d WHERE d.id = p_doctor_id) THEN
    RAISE EXCEPTION 'The selected doctor is unavailable'
      USING ERRCODE = '22023';
  END IF;

  v_end_time := p_start_time + make_interval(mins => v_duration);

  IF NOT EXISTS (
    SELECT 1
    FROM public.get_available_slots(
      p_doctor_id,
      (p_start_time AT TIME ZONE 'Asia/Manila')::date,
      v_duration,
      'Asia/Manila'
    ) AS slot
    WHERE slot.slot_start = p_start_time
      AND slot.slot_end = v_end_time
  ) THEN
    RAISE EXCEPTION 'That appointment time is unavailable; choose another slot'
      USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.appointments (
    patient_id, doctor_id, service_id, start_time, end_time, status, notes
  ) VALUES (
    v_patient_id, p_doctor_id, p_service_id, p_start_time, v_end_time,
    'pending', NULLIF(btrim(p_notes), '')
  )
  RETURNING id INTO v_appointment_id;

  RETURN v_appointment_id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time was just taken; choose another slot'
    USING ERRCODE = '23P01';
END;
$$;

REVOKE ALL ON FUNCTION public.book_appointment(uuid, uuid, timestamptz, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.book_appointment(uuid, uuid, timestamptz, text)
  TO authenticated;

-- Patients may submit an inquiry and read replies, but only staff can edit the
-- reply or status fields.
DROP POLICY IF EXISTS "inquiries_update_policy" ON public.inquiries;
CREATE POLICY "inquiries_update_policy"
  ON public.inquiries FOR UPDATE
  TO authenticated
  USING (is_staff())
  WITH CHECK (is_staff());

-- Audit records are written only by SECURITY DEFINER audit triggers/RPCs.
DROP POLICY IF EXISTS "audit_logs_insert_policy" ON public.audit_logs;

CREATE OR REPLACE FUNCTION public.log_medical_record_access(
  p_record_id uuid,
  p_action text DEFAULT 'VIEW'
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL OR upper(coalesce(p_action, '')) <> 'VIEW' THEN
    RAISE EXCEPTION 'Invalid medical-record access log request'
      USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.medical_records mr
    WHERE mr.id = p_record_id
      AND (
        mr.patient_id = current_patient_id()
        OR is_clinical_staff()
      )
  ) THEN
    RAISE EXCEPTION 'Medical record not found or access is not permitted'
      USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.audit_logs (user_id, action, table_name, record_id, old_data, new_data)
  VALUES (
    auth.uid(), 'VIEW', 'medical_records', p_record_id, NULL,
    jsonb_build_object(
      'accessed_at', now(),
      'access_role', (SELECT p.role FROM public.profiles p WHERE p.id = auth.uid())
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.log_medical_record_access(uuid, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.log_medical_record_access(uuid, text)
  TO authenticated;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00019','server_validated_booking_and_audit', ARRAY[$mcare_sql$-- Enforce patient booking constraints at the database boundary. Patients must
-- use book_appointment(); trusted staff retain direct inserts through RLS.
DROP POLICY IF EXISTS "appointments_insert_policy" ON public.appointments;
CREATE POLICY "appointments_insert_policy"
  ON public.appointments FOR INSERT
  TO authenticated
  WITH CHECK (is_staff());

CREATE OR REPLACE FUNCTION public.book_appointment(
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_patient_id uuid;
  v_duration integer;
  v_end_time timestamptz;
  v_appointment_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  v_patient_id := current_patient_id();
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'Patient access is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  SELECT s.duration_minutes INTO v_duration
  FROM public.services s
  WHERE s.id = p_service_id AND s.is_active = true;
  IF v_duration IS NULL OR v_duration < 1 THEN
    RAISE EXCEPTION 'The selected service is unavailable'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.doctors d WHERE d.id = p_doctor_id) THEN
    RAISE EXCEPTION 'The selected doctor is unavailable'
      USING ERRCODE = '22023';
  END IF;

  v_end_time := p_start_time + make_interval(mins => v_duration);

  IF NOT EXISTS (
    SELECT 1
    FROM public.get_available_slots(
      p_doctor_id,
      (p_start_time AT TIME ZONE 'Asia/Manila')::date,
      v_duration,
      'Asia/Manila'
    ) AS slot
    WHERE slot.slot_start = p_start_time
      AND slot.slot_end = v_end_time
  ) THEN
    RAISE EXCEPTION 'That appointment time is unavailable; choose another slot'
      USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.appointments (
    patient_id, doctor_id, service_id, start_time, end_time, status, notes
  ) VALUES (
    v_patient_id, p_doctor_id, p_service_id, p_start_time, v_end_time,
    'pending', NULLIF(btrim(p_notes), '')
  )
  RETURNING id INTO v_appointment_id;

  RETURN v_appointment_id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time was just taken; choose another slot'
    USING ERRCODE = '23P01';
END;
$$;

REVOKE ALL ON FUNCTION public.book_appointment(uuid, uuid, timestamptz, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.book_appointment(uuid, uuid, timestamptz, text)
  TO authenticated;

-- Patients may submit an inquiry and read replies, but only staff can edit the
-- reply or status fields.
DROP POLICY IF EXISTS "inquiries_update_policy" ON public.inquiries;
CREATE POLICY "inquiries_update_policy"
  ON public.inquiries FOR UPDATE
  TO authenticated
  USING (is_staff())
  WITH CHECK (is_staff());

-- Audit records are written only by SECURITY DEFINER audit triggers/RPCs.
DROP POLICY IF EXISTS "audit_logs_insert_policy" ON public.audit_logs;

CREATE OR REPLACE FUNCTION public.log_medical_record_access(
  p_record_id uuid,
  p_action text DEFAULT 'VIEW'
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL OR upper(coalesce(p_action, '')) <> 'VIEW' THEN
    RAISE EXCEPTION 'Invalid medical-record access log request'
      USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.medical_records mr
    WHERE mr.id = p_record_id
      AND (
        mr.patient_id = current_patient_id()
        OR is_clinical_staff()
      )
  ) THEN
    RAISE EXCEPTION 'Medical record not found or access is not permitted'
      USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.audit_logs (user_id, action, table_name, record_id, old_data, new_data)
  VALUES (
    auth.uid(), 'VIEW', 'medical_records', p_record_id, NULL,
    jsonb_build_object(
      'accessed_at', now(),
      'access_role', (SELECT p.role FROM public.profiles p WHERE p.id = auth.uid())
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.log_medical_record_access(uuid, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.log_medical_record_access(uuid, text)
  TO authenticated;
$mcare_sql$]);

-- === 00020_idempotent_reminder_delivery ===
-- Give each appointment reminder a stable identity so concurrent or repeated
-- scheduler calls cannot create duplicate reminders. RLS remains enabled.
ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS appointment_id uuid REFERENCES public.appointments(id) ON DELETE CASCADE,
  ADD COLUMN IF NOT EXISTS reminder_kind text,
  ADD COLUMN IF NOT EXISTS push_sent_at timestamptz;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'notifications_reminder_kind_check'
      AND conrelid = 'public.notifications'::regclass
  ) THEN
    ALTER TABLE public.notifications
      ADD CONSTRAINT notifications_reminder_kind_check
      CHECK (reminder_kind IS NULL OR reminder_kind IN ('24h', '2h'));
  END IF;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS notifications_appointment_reminder_unique
  ON public.notifications (appointment_id, reminder_kind)
  WHERE appointment_id IS NOT NULL AND reminder_kind IS NOT NULL;

CREATE OR REPLACE FUNCTION public.dispatch_appointment_reminders()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_count integer := 0;
  v_inserted integer := 0;
  r record;
BEGIN
  FOR r IN
    SELECT a.id AS appt_id, p.profile_id AS user_id, pr.full_name AS doctor_name,
           s.name AS service_name, a.start_time
    FROM public.appointments a
    JOIN public.patients p ON p.id = a.patient_id
    JOIN public.doctors d ON d.id = a.doctor_id
    JOIN public.profiles pr ON pr.id = d.profile_id
    JOIN public.services s ON s.id = a.service_id
    WHERE a.status = 'approved'
      AND a.start_time BETWEEN now() + interval '23 hours 50 minutes'
                           AND now() + interval '24 hours 10 minutes'
  LOOP
    INSERT INTO public.notifications (user_id, title, body, appointment_id, reminder_kind)
    VALUES (r.user_id, '24-Hour Appointment Reminder',
      format('Friendly reminder: You have an upcoming %s appointment tomorrow at %s with %s.',
        r.service_name, to_char(r.start_time AT TIME ZONE 'Asia/Manila', 'HH12:MI AM'), r.doctor_name),
      r.appt_id, '24h')
    ON CONFLICT (appointment_id, reminder_kind)
      WHERE appointment_id IS NOT NULL AND reminder_kind IS NOT NULL DO NOTHING;
    GET DIAGNOSTICS v_inserted = ROW_COUNT;
    v_count := v_count + v_inserted;
  END LOOP;

  FOR r IN
    SELECT a.id AS appt_id, p.profile_id AS user_id, pr.full_name AS doctor_name,
           s.name AS service_name, a.start_time
    FROM public.appointments a
    JOIN public.patients p ON p.id = a.patient_id
    JOIN public.doctors d ON d.id = a.doctor_id
    JOIN public.profiles pr ON pr.id = d.profile_id
    JOIN public.services s ON s.id = a.service_id
    WHERE a.status = 'approved'
      AND a.start_time BETWEEN now() + interval '1 hour 50 minutes'
                           AND now() + interval '2 hours 10 minutes'
  LOOP
    INSERT INTO public.notifications (user_id, title, body, appointment_id, reminder_kind)
    VALUES (r.user_id, '2-Hour Appointment Reminder',
      format('Reminder: Your %s appointment with %s is starting in 2 hours at %s. Please arrive 15 minutes before your time.',
        r.service_name, r.doctor_name, to_char(r.start_time AT TIME ZONE 'Asia/Manila', 'HH12:MI AM')),
      r.appt_id, '2h')
    ON CONFLICT (appointment_id, reminder_kind)
      WHERE appointment_id IS NOT NULL AND reminder_kind IS NOT NULL DO NOTHING;
    GET DIAGNOSTICS v_inserted = ROW_COUNT;
    v_count := v_count + v_inserted;
  END LOOP;

  RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.dispatch_appointment_reminders() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.dispatch_appointment_reminders() TO service_role;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00020','idempotent_reminder_delivery', ARRAY[$mcare_sql$-- Give each appointment reminder a stable identity so concurrent or repeated
-- scheduler calls cannot create duplicate reminders. RLS remains enabled.
ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS appointment_id uuid REFERENCES public.appointments(id) ON DELETE CASCADE,
  ADD COLUMN IF NOT EXISTS reminder_kind text,
  ADD COLUMN IF NOT EXISTS push_sent_at timestamptz;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'notifications_reminder_kind_check'
      AND conrelid = 'public.notifications'::regclass
  ) THEN
    ALTER TABLE public.notifications
      ADD CONSTRAINT notifications_reminder_kind_check
      CHECK (reminder_kind IS NULL OR reminder_kind IN ('24h', '2h'));
  END IF;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS notifications_appointment_reminder_unique
  ON public.notifications (appointment_id, reminder_kind)
  WHERE appointment_id IS NOT NULL AND reminder_kind IS NOT NULL;

CREATE OR REPLACE FUNCTION public.dispatch_appointment_reminders()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_count integer := 0;
  v_inserted integer := 0;
  r record;
BEGIN
  FOR r IN
    SELECT a.id AS appt_id, p.profile_id AS user_id, pr.full_name AS doctor_name,
           s.name AS service_name, a.start_time
    FROM public.appointments a
    JOIN public.patients p ON p.id = a.patient_id
    JOIN public.doctors d ON d.id = a.doctor_id
    JOIN public.profiles pr ON pr.id = d.profile_id
    JOIN public.services s ON s.id = a.service_id
    WHERE a.status = 'approved'
      AND a.start_time BETWEEN now() + interval '23 hours 50 minutes'
                           AND now() + interval '24 hours 10 minutes'
  LOOP
    INSERT INTO public.notifications (user_id, title, body, appointment_id, reminder_kind)
    VALUES (r.user_id, '24-Hour Appointment Reminder',
      format('Friendly reminder: You have an upcoming %s appointment tomorrow at %s with %s.',
        r.service_name, to_char(r.start_time AT TIME ZONE 'Asia/Manila', 'HH12:MI AM'), r.doctor_name),
      r.appt_id, '24h')
    ON CONFLICT (appointment_id, reminder_kind)
      WHERE appointment_id IS NOT NULL AND reminder_kind IS NOT NULL DO NOTHING;
    GET DIAGNOSTICS v_inserted = ROW_COUNT;
    v_count := v_count + v_inserted;
  END LOOP;

  FOR r IN
    SELECT a.id AS appt_id, p.profile_id AS user_id, pr.full_name AS doctor_name,
           s.name AS service_name, a.start_time
    FROM public.appointments a
    JOIN public.patients p ON p.id = a.patient_id
    JOIN public.doctors d ON d.id = a.doctor_id
    JOIN public.profiles pr ON pr.id = d.profile_id
    JOIN public.services s ON s.id = a.service_id
    WHERE a.status = 'approved'
      AND a.start_time BETWEEN now() + interval '1 hour 50 minutes'
                           AND now() + interval '2 hours 10 minutes'
  LOOP
    INSERT INTO public.notifications (user_id, title, body, appointment_id, reminder_kind)
    VALUES (r.user_id, '2-Hour Appointment Reminder',
      format('Reminder: Your %s appointment with %s is starting in 2 hours at %s. Please arrive 15 minutes before your time.',
        r.service_name, r.doctor_name, to_char(r.start_time AT TIME ZONE 'Asia/Manila', 'HH12:MI AM')),
      r.appt_id, '2h')
    ON CONFLICT (appointment_id, reminder_kind)
      WHERE appointment_id IS NOT NULL AND reminder_kind IS NOT NULL DO NOTHING;
    GET DIAGNOSTICS v_inserted = ROW_COUNT;
    v_count := v_count + v_inserted;
  END LOOP;

  RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.dispatch_appointment_reminders() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.dispatch_appointment_reminders() TO service_role;
$mcare_sql$]);

-- === 00021_repair_canonical_doctor_identity ===
-- Migration 00015 can create the canonical doctor auth row directly when no
-- auth user exists. Add the email identity Supabase Auth expects so its Admin
-- API can manage that account. This is safe to run more than once.
INSERT INTO auth.identities (
  provider_id,
  user_id,
  identity_data,
  provider,
  created_at,
  updated_at
)
SELECT
  u.id::text,
  u.id,
  jsonb_build_object(
    'sub', u.id::text,
    'email', u.email,
    'email_verified', true,
    'phone_verified', false
  ),
  'email',
  now(),
  now()
FROM auth.users AS u
JOIN public.profiles AS p ON p.id = u.id
WHERE lower(u.email) = 'bernice.paule@mcare.clinic'
  AND p.full_name = 'Dr. Bernice Paule'
  AND p.role = 'doctor'
  AND NOT EXISTS (
    SELECT 1
    FROM auth.identities AS i
    WHERE i.provider = 'email'
      AND i.provider_id = u.id::text
  );


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00021','repair_canonical_doctor_identity', ARRAY[$mcare_sql$-- Migration 00015 can create the canonical doctor auth row directly when no
-- auth user exists. Add the email identity Supabase Auth expects so its Admin
-- API can manage that account. This is safe to run more than once.
INSERT INTO auth.identities (
  provider_id,
  user_id,
  identity_data,
  provider,
  created_at,
  updated_at
)
SELECT
  u.id::text,
  u.id,
  jsonb_build_object(
    'sub', u.id::text,
    'email', u.email,
    'email_verified', true,
    'phone_verified', false
  ),
  'email',
  now(),
  now()
FROM auth.users AS u
JOIN public.profiles AS p ON p.id = u.id
WHERE lower(u.email) = 'bernice.paule@mcare.clinic'
  AND p.full_name = 'Dr. Bernice Paule'
  AND p.role = 'doctor'
  AND NOT EXISTS (
    SELECT 1
    FROM auth.identities AS i
    WHERE i.provider = 'email'
      AND i.provider_id = u.id::text
  );
$mcare_sql$]);

-- === 00022_privacy_deletion_retention ===
-- Preserve profile and clinical rows after deleting an auth login.
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS auth_user_id uuid;

UPDATE public.profiles AS p
SET auth_user_id = p.id
WHERE p.auth_user_id IS NULL
  AND EXISTS (SELECT 1 FROM auth.users AS u WHERE u.id = p.id);

DO $$
DECLARE fk record;
BEGIN
  FOR fk IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.profiles'::regclass
      AND confrelid = 'auth.users'::regclass
      AND contype = 'f'
  LOOP
    EXECUTE format('ALTER TABLE public.profiles DROP CONSTRAINT %I', fk.conname);
  END LOOP;
END;
$$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.profiles'::regclass
      AND conname = 'profiles_auth_user_id_fkey'
  ) THEN
    ALTER TABLE public.profiles
      ADD CONSTRAINT profiles_auth_user_id_fkey
      FOREIGN KEY (auth_user_id) REFERENCES auth.users(id) ON DELETE SET NULL;
  END IF;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS profiles_auth_user_id_uidx
  ON public.profiles(auth_user_id) WHERE auth_user_id IS NOT NULL;

ALTER TABLE public.patients
  ADD COLUMN IF NOT EXISTS deleted_at timestamptz;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_dob date;
  v_consent boolean;
BEGIN
  IF NEW.raw_user_meta_data->>'date_of_birth' IS NOT NULL
     AND NEW.raw_user_meta_data->>'date_of_birth' <> '' THEN
    BEGIN
      v_dob := (NEW.raw_user_meta_data->>'date_of_birth')::date;
    EXCEPTION WHEN OTHERS THEN
      v_dob := NULL;
    END;
  END IF;
  v_consent := COALESCE((NEW.raw_user_meta_data->>'privacy_consent')::boolean, true);

  INSERT INTO public.profiles (id, auth_user_id, role, full_name, phone, date_of_birth, address, created_at)
  VALUES (
    NEW.id,
    NEW.id,
    'patient',
    COALESCE(NEW.raw_user_meta_data->>'full_name', split_part(NEW.email, '@', 1)),
    NEW.raw_user_meta_data->>'phone',
    v_dob,
    NEW.raw_user_meta_data->>'address',
    now()
  )
  ON CONFLICT (id) DO UPDATE SET
    auth_user_id = EXCLUDED.auth_user_id,
    full_name = EXCLUDED.full_name,
    phone = COALESCE(EXCLUDED.phone, profiles.phone);

  INSERT INTO public.patients (
    profile_id, emergency_contact_name, emergency_contact_phone, blood_type,
    allergies, obstetric_history, privacy_consent, privacy_consent_at
  ) VALUES (
    NEW.id,
    NEW.raw_user_meta_data->>'emergency_contact_name',
    NEW.raw_user_meta_data->>'emergency_contact_phone',
    NEW.raw_user_meta_data->>'blood_type',
    NEW.raw_user_meta_data->>'allergies',
    NEW.raw_user_meta_data->>'obstetric_history',
    v_consent,
    CASE WHEN v_consent THEN now() ELSE NULL END
  ) ON CONFLICT (profile_id) DO NOTHING;

  RETURN NEW;
END;
$$;

COMMENT ON FUNCTION public.handle_new_user() IS
  'Creates a patient profile for new auth users. The nullable auth_user_id link allows later account deletion without cascading clinical records.';

-- Document-only helper for a future retention purge. Deliberately not scheduled.
CREATE OR REPLACE FUNCTION public.purge_deleted_patient_records(p_before timestamptz)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_deleted integer;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Administrator access is required' USING ERRCODE = '42501';
  END IF;
  DELETE FROM public.patients
  WHERE deleted_at IS NOT NULL AND deleted_at < p_before;
  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  RETURN v_deleted;
END;
$$;

REVOKE ALL ON FUNCTION public.purge_deleted_patient_records(timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.purge_deleted_patient_records(timestamptz) TO authenticated;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00022','privacy_deletion_retention', ARRAY[$mcare_sql$-- Preserve profile and clinical rows after deleting an auth login.
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS auth_user_id uuid;

UPDATE public.profiles AS p
SET auth_user_id = p.id
WHERE p.auth_user_id IS NULL
  AND EXISTS (SELECT 1 FROM auth.users AS u WHERE u.id = p.id);

DO $$
DECLARE fk record;
BEGIN
  FOR fk IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.profiles'::regclass
      AND confrelid = 'auth.users'::regclass
      AND contype = 'f'
  LOOP
    EXECUTE format('ALTER TABLE public.profiles DROP CONSTRAINT %I', fk.conname);
  END LOOP;
END;
$$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.profiles'::regclass
      AND conname = 'profiles_auth_user_id_fkey'
  ) THEN
    ALTER TABLE public.profiles
      ADD CONSTRAINT profiles_auth_user_id_fkey
      FOREIGN KEY (auth_user_id) REFERENCES auth.users(id) ON DELETE SET NULL;
  END IF;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS profiles_auth_user_id_uidx
  ON public.profiles(auth_user_id) WHERE auth_user_id IS NOT NULL;

ALTER TABLE public.patients
  ADD COLUMN IF NOT EXISTS deleted_at timestamptz;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_dob date;
  v_consent boolean;
BEGIN
  IF NEW.raw_user_meta_data->>'date_of_birth' IS NOT NULL
     AND NEW.raw_user_meta_data->>'date_of_birth' <> '' THEN
    BEGIN
      v_dob := (NEW.raw_user_meta_data->>'date_of_birth')::date;
    EXCEPTION WHEN OTHERS THEN
      v_dob := NULL;
    END;
  END IF;
  v_consent := COALESCE((NEW.raw_user_meta_data->>'privacy_consent')::boolean, true);

  INSERT INTO public.profiles (id, auth_user_id, role, full_name, phone, date_of_birth, address, created_at)
  VALUES (
    NEW.id,
    NEW.id,
    'patient',
    COALESCE(NEW.raw_user_meta_data->>'full_name', split_part(NEW.email, '@', 1)),
    NEW.raw_user_meta_data->>'phone',
    v_dob,
    NEW.raw_user_meta_data->>'address',
    now()
  )
  ON CONFLICT (id) DO UPDATE SET
    auth_user_id = EXCLUDED.auth_user_id,
    full_name = EXCLUDED.full_name,
    phone = COALESCE(EXCLUDED.phone, profiles.phone);

  INSERT INTO public.patients (
    profile_id, emergency_contact_name, emergency_contact_phone, blood_type,
    allergies, obstetric_history, privacy_consent, privacy_consent_at
  ) VALUES (
    NEW.id,
    NEW.raw_user_meta_data->>'emergency_contact_name',
    NEW.raw_user_meta_data->>'emergency_contact_phone',
    NEW.raw_user_meta_data->>'blood_type',
    NEW.raw_user_meta_data->>'allergies',
    NEW.raw_user_meta_data->>'obstetric_history',
    v_consent,
    CASE WHEN v_consent THEN now() ELSE NULL END
  ) ON CONFLICT (profile_id) DO NOTHING;

  RETURN NEW;
END;
$$;

COMMENT ON FUNCTION public.handle_new_user() IS
  'Creates a patient profile for new auth users. The nullable auth_user_id link allows later account deletion without cascading clinical records.';

-- Document-only helper for a future retention purge. Deliberately not scheduled.
CREATE OR REPLACE FUNCTION public.purge_deleted_patient_records(p_before timestamptz)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_deleted integer;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Administrator access is required' USING ERRCODE = '42501';
  END IF;
  DELETE FROM public.patients
  WHERE deleted_at IS NOT NULL AND deleted_at < p_before;
  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  RETURN v_deleted;
END;
$$;

REVOKE ALL ON FUNCTION public.purge_deleted_patient_records(timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.purge_deleted_patient_records(timestamptz) TO authenticated;
$mcare_sql$]);

-- === 00023_ensure_canonical_ob_doctor ===
-- Keep Dr. Bernice Paule's clinic entry canonical on every environment.
-- Migration 00015 creates the profile and safely consolidates legacy doctor
-- records before this migration runs; this upsert is safe to reapply.
DO $$
DECLARE
  v_profile_id uuid;
BEGIN
  SELECT p.id INTO v_profile_id
  FROM public.profiles AS p
  WHERE p.role = 'doctor'
    AND p.full_name = 'Dr. Bernice Paule'
  ORDER BY p.id
  LIMIT 1;

  IF v_profile_id IS NULL THEN
    RAISE EXCEPTION 'Canonical doctor profile for Dr. Bernice Paule is missing';
  END IF;

  INSERT INTO public.doctors (profile_id, specialty, room)
  VALUES (v_profile_id, 'OB-GYNE / Sonologist', 'Consultation Room')
  ON CONFLICT (profile_id) DO UPDATE
    SET specialty = EXCLUDED.specialty,
        room = COALESCE(public.doctors.room, EXCLUDED.room);

  IF EXISTS (
    SELECT 1
    FROM public.doctors AS d
    WHERE d.profile_id <> v_profile_id
  ) THEN
    RAISE EXCEPTION 'Unexpected additional doctor records remain after canonical doctor migration';
  END IF;
END;
$$;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00023','ensure_canonical_ob_doctor', ARRAY[$mcare_sql$-- Keep Dr. Bernice Paule's clinic entry canonical on every environment.
-- Migration 00015 creates the profile and safely consolidates legacy doctor
-- records before this migration runs; this upsert is safe to reapply.
DO $$
DECLARE
  v_profile_id uuid;
BEGIN
  SELECT p.id INTO v_profile_id
  FROM public.profiles AS p
  WHERE p.role = 'doctor'
    AND p.full_name = 'Dr. Bernice Paule'
  ORDER BY p.id
  LIMIT 1;

  IF v_profile_id IS NULL THEN
    RAISE EXCEPTION 'Canonical doctor profile for Dr. Bernice Paule is missing';
  END IF;

  INSERT INTO public.doctors (profile_id, specialty, room)
  VALUES (v_profile_id, 'OB-GYNE / Sonologist', 'Consultation Room')
  ON CONFLICT (profile_id) DO UPDATE
    SET specialty = EXCLUDED.specialty,
        room = COALESCE(public.doctors.room, EXCLUDED.room);

  IF EXISTS (
    SELECT 1
    FROM public.doctors AS d
    WHERE d.profile_id <> v_profile_id
  ) THEN
    RAISE EXCEPTION 'Unexpected additional doctor records remain after canonical doctor migration';
  END IF;
END;
$$;
$mcare_sql$]);

-- === 00024_reject_weekend_appointments ===
-- Reject Saturday and Sunday appointments in clinic local time, even when a
-- client bypasses the booking UI or calls the database function directly.
CREATE OR REPLACE FUNCTION public.reject_weekend_appointment()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF EXTRACT(DOW FROM NEW.start_time AT TIME ZONE 'Asia/Manila') IN (0, 6) THEN
    RAISE EXCEPTION 'Weekend appointment bookings are not allowed'
      USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_reject_weekend_appointment ON public.appointments;
CREATE TRIGGER trg_reject_weekend_appointment
  BEFORE INSERT OR UPDATE OF start_time ON public.appointments
  FOR EACH ROW
  EXECUTE FUNCTION public.reject_weekend_appointment();

-- Keep the patient RPC's error explicit, before slot lookup or insertion.
CREATE OR REPLACE FUNCTION public.book_appointment(
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_patient_id uuid;
  v_duration integer;
  v_end_time timestamptz;
  v_appointment_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  v_patient_id := current_patient_id();
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'Patient access is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  IF EXTRACT(DOW FROM p_start_time AT TIME ZONE 'Asia/Manila') IN (0, 6) THEN
    RAISE EXCEPTION 'Weekend appointment bookings are not allowed'
      USING ERRCODE = '22023';
  END IF;

  SELECT s.duration_minutes INTO v_duration
  FROM public.services AS s
  WHERE s.id = p_service_id AND s.is_active = true;
  IF v_duration IS NULL OR v_duration < 1 THEN
    RAISE EXCEPTION 'The selected service is unavailable'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.doctors AS d WHERE d.id = p_doctor_id) THEN
    RAISE EXCEPTION 'The selected doctor is unavailable'
      USING ERRCODE = '22023';
  END IF;

  v_end_time := p_start_time + make_interval(mins => v_duration);

  IF NOT EXISTS (
    SELECT 1
    FROM public.get_available_slots(
      p_doctor_id,
      (p_start_time AT TIME ZONE 'Asia/Manila')::date,
      v_duration,
      'Asia/Manila'
    ) AS slot
    WHERE slot.slot_start = p_start_time
      AND slot.slot_end = v_end_time
  ) THEN
    RAISE EXCEPTION 'That appointment time is unavailable; choose another slot'
      USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.appointments (
    patient_id, doctor_id, service_id, start_time, end_time, status, notes
  ) VALUES (
    v_patient_id, p_doctor_id, p_service_id, p_start_time, v_end_time,
    'pending', NULLIF(btrim(p_notes), '')
  )
  RETURNING id INTO v_appointment_id;

  RETURN v_appointment_id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time was just taken; choose another slot'
    USING ERRCODE = '23P01';
END;
$$;

REVOKE ALL ON FUNCTION public.book_appointment(uuid, uuid, timestamptz, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.book_appointment(uuid, uuid, timestamptz, text)
  TO authenticated;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00024','reject_weekend_appointments', ARRAY[$mcare_sql$-- Reject Saturday and Sunday appointments in clinic local time, even when a
-- client bypasses the booking UI or calls the database function directly.
CREATE OR REPLACE FUNCTION public.reject_weekend_appointment()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF EXTRACT(DOW FROM NEW.start_time AT TIME ZONE 'Asia/Manila') IN (0, 6) THEN
    RAISE EXCEPTION 'Weekend appointment bookings are not allowed'
      USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_reject_weekend_appointment ON public.appointments;
CREATE TRIGGER trg_reject_weekend_appointment
  BEFORE INSERT OR UPDATE OF start_time ON public.appointments
  FOR EACH ROW
  EXECUTE FUNCTION public.reject_weekend_appointment();

-- Keep the patient RPC's error explicit, before slot lookup or insertion.
CREATE OR REPLACE FUNCTION public.book_appointment(
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_patient_id uuid;
  v_duration integer;
  v_end_time timestamptz;
  v_appointment_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  v_patient_id := current_patient_id();
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'Patient access is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  IF EXTRACT(DOW FROM p_start_time AT TIME ZONE 'Asia/Manila') IN (0, 6) THEN
    RAISE EXCEPTION 'Weekend appointment bookings are not allowed'
      USING ERRCODE = '22023';
  END IF;

  SELECT s.duration_minutes INTO v_duration
  FROM public.services AS s
  WHERE s.id = p_service_id AND s.is_active = true;
  IF v_duration IS NULL OR v_duration < 1 THEN
    RAISE EXCEPTION 'The selected service is unavailable'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.doctors AS d WHERE d.id = p_doctor_id) THEN
    RAISE EXCEPTION 'The selected doctor is unavailable'
      USING ERRCODE = '22023';
  END IF;

  v_end_time := p_start_time + make_interval(mins => v_duration);

  IF NOT EXISTS (
    SELECT 1
    FROM public.get_available_slots(
      p_doctor_id,
      (p_start_time AT TIME ZONE 'Asia/Manila')::date,
      v_duration,
      'Asia/Manila'
    ) AS slot
    WHERE slot.slot_start = p_start_time
      AND slot.slot_end = v_end_time
  ) THEN
    RAISE EXCEPTION 'That appointment time is unavailable; choose another slot'
      USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.appointments (
    patient_id, doctor_id, service_id, start_time, end_time, status, notes
  ) VALUES (
    v_patient_id, p_doctor_id, p_service_id, p_start_time, v_end_time,
    'pending', NULLIF(btrim(p_notes), '')
  )
  RETURNING id INTO v_appointment_id;

  RETURN v_appointment_id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time was just taken; choose another slot'
    USING ERRCODE = '23P01';
END;
$$;

REVOKE ALL ON FUNCTION public.book_appointment(uuid, uuid, timestamptz, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.book_appointment(uuid, uuid, timestamptz, text)
  TO authenticated;
$mcare_sql$]);

-- === 00025_transaction_history ===
-- Transactions are records of in-person payments after completed services.
-- This migration adds no checkout flow or payment-provider integration.
CREATE TABLE IF NOT EXISTS public.transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  appointment_id uuid NOT NULL UNIQUE REFERENCES public.appointments(id) ON DELETE RESTRICT,
  amount numeric(12, 2) NOT NULL CHECK (amount >= 0),
  currency text NOT NULL DEFAULT 'PHP' CHECK (currency ~ '^[A-Z]{3}$'),
  payment_method text NOT NULL CHECK (length(btrim(payment_method)) BETWEEN 1 AND 40),
  notes text,
  recorded_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  voided_at timestamptz,
  voided_by uuid REFERENCES public.profiles(id) ON DELETE RESTRICT,
  void_reason text,
  CONSTRAINT transactions_void_metadata_consistent CHECK (
    (voided_at IS NULL AND voided_by IS NULL AND void_reason IS NULL)
    OR (
      voided_at IS NOT NULL
      AND voided_by IS NOT NULL
      AND length(btrim(coalesce(void_reason, ''))) > 0
    )
  )
);

CREATE INDEX IF NOT EXISTS idx_transactions_user_created_at
  ON public.transactions(user_id, created_at DESC);

ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS transactions_select_policy ON public.transactions;
CREATE POLICY transactions_select_policy
  ON public.transactions FOR SELECT
  TO authenticated
  USING (
    (user_id = auth.uid() AND public.current_user_role() = 'patient')
    OR public.current_user_role() IN ('doctor', 'admin')
  );

-- Patient and staff clients may read through RLS. All writes are done through
-- narrowly scoped SECURITY DEFINER functions below.
REVOKE ALL ON TABLE public.transactions FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.transactions TO authenticated;

CREATE OR REPLACE FUNCTION public.audit_transaction_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.audit_logs (user_id, action, table_name, record_id, old_data, new_data)
  VALUES (
    auth.uid(),
    CASE WHEN NEW.voided_at IS NOT NULL AND OLD.voided_at IS NULL THEN 'VOID' ELSE 'UPDATE' END,
    'transactions',
    NEW.id,
    jsonb_build_object(
      'amount', OLD.amount,
      'currency', OLD.currency,
      'payment_method', OLD.payment_method,
      'notes', OLD.notes,
      'voided_at', OLD.voided_at,
      'voided_by', OLD.voided_by,
      'void_reason', OLD.void_reason
    ),
    jsonb_build_object(
      'amount', NEW.amount,
      'currency', NEW.currency,
      'payment_method', NEW.payment_method,
      'notes', NEW.notes,
      'voided_at', NEW.voided_at,
      'voided_by', NEW.voided_by,
      'void_reason', NEW.void_reason
    )
  );
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_transaction_change ON public.transactions;
CREATE TRIGGER trg_audit_transaction_change
  AFTER UPDATE OF amount, currency, payment_method, notes, voided_at, voided_by, void_reason
  ON public.transactions
  FOR EACH ROW
  EXECUTE FUNCTION public.audit_transaction_change();

CREATE OR REPLACE FUNCTION public.record_appointment_transaction(
  p_appointment_id uuid,
  p_amount numeric,
  p_payment_method text,
  p_currency text DEFAULT 'PHP',
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role;
  v_patient_profile_id uuid;
  v_appointment_doctor_id uuid;
  v_appointment_status public.appointment_status;
  v_transaction_id uuid;
  v_currency text := upper(btrim(coalesce(p_currency, 'PHP')));
  v_payment_method text := btrim(coalesce(p_payment_method, ''));
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in is required to record a transaction'
      USING ERRCODE = '42501';
  END IF;

  SELECT p.role INTO v_role
  FROM public.profiles AS p
  WHERE p.id = auth.uid();

  IF v_role IS NULL OR v_role NOT IN ('doctor', 'admin') THEN
    RAISE EXCEPTION 'Doctor or clinic admin access is required to record a transaction'
      USING ERRCODE = '42501';
  END IF;

  IF p_amount IS NULL OR p_amount < 0 THEN
    RAISE EXCEPTION 'Amount must be zero or greater'
      USING ERRCODE = '22023';
  END IF;
  IF v_payment_method = '' OR length(v_payment_method) > 40 THEN
    RAISE EXCEPTION 'Enter a payment method label, up to 40 characters'
      USING ERRCODE = '22023';
  END IF;
  IF v_currency !~ '^[A-Z]{3}$' THEN
    RAISE EXCEPTION 'Currency must be a three-letter code'
      USING ERRCODE = '22023';
  END IF;

  SELECT a.status, a.doctor_id, pa.profile_id
    INTO v_appointment_status, v_appointment_doctor_id, v_patient_profile_id
  FROM public.appointments AS a
  JOIN public.patients AS pa ON pa.id = a.patient_id
  WHERE a.id = p_appointment_id
  FOR UPDATE OF a;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Appointment not found'
      USING ERRCODE = 'P0002';
  END IF;
  IF v_appointment_status <> 'completed' THEN
    RAISE EXCEPTION 'A transaction can only be recorded for a completed appointment'
      USING ERRCODE = '22023';
  END IF;
  IF v_role = 'doctor' AND public.current_doctor_id() IS DISTINCT FROM v_appointment_doctor_id THEN
    RAISE EXCEPTION 'Doctors may record transactions only for their own appointments'
      USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.transactions (
    user_id, appointment_id, amount, currency, payment_method, notes, recorded_by
  ) VALUES (
    v_patient_profile_id,
    p_appointment_id,
    p_amount,
    v_currency,
    v_payment_method,
    NULLIF(btrim(p_notes), ''),
    auth.uid()
  )
  RETURNING id INTO v_transaction_id;

  RETURN v_transaction_id;
EXCEPTION WHEN unique_violation THEN
  RAISE EXCEPTION 'A transaction is already recorded for this appointment'
    USING ERRCODE = '23505';
END;
$$;

CREATE OR REPLACE FUNCTION public.correct_appointment_transaction(
  p_transaction_id uuid,
  p_amount numeric,
  p_payment_method text,
  p_currency text DEFAULT 'PHP',
  p_notes text DEFAULT NULL,
  p_reason text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_currency text := upper(btrim(coalesce(p_currency, 'PHP')));
  v_payment_method text := btrim(coalesce(p_payment_method, ''));
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Clinic admin access is required to correct a transaction'
      USING ERRCODE = '42501';
  END IF;
  IF p_amount IS NULL OR p_amount < 0 OR v_payment_method = ''
     OR length(v_payment_method) > 40 OR v_currency !~ '^[A-Z]{3}$'
     OR length(btrim(coalesce(p_reason, ''))) = 0 THEN
    RAISE EXCEPTION 'Provide a valid amount, payment method, currency, and correction reason'
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.transactions
  SET amount = p_amount,
      currency = v_currency,
      payment_method = v_payment_method,
      notes = NULLIF(btrim(p_notes), '')
  WHERE id = p_transaction_id AND voided_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active transaction not found'
      USING ERRCODE = 'P0002';
  END IF;

  -- Keep the reason alongside the immutable old/new values in audit_logs.
  UPDATE public.audit_logs
  SET new_data = new_data || jsonb_build_object('correction_reason', btrim(p_reason))
  WHERE id = (
    SELECT al.id
    FROM public.audit_logs AS al
    WHERE al.table_name = 'transactions'
      AND al.action = 'UPDATE'
      AND al.record_id = p_transaction_id
      AND al.user_id = auth.uid()
    ORDER BY al.created_at DESC, al.id DESC
    LIMIT 1
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.void_appointment_transaction(
  p_transaction_id uuid,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Clinic admin access is required to void a transaction'
      USING ERRCODE = '42501';
  END IF;
  IF length(btrim(coalesce(p_reason, ''))) = 0 THEN
    RAISE EXCEPTION 'A reason is required to void a transaction'
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.transactions
  SET voided_at = now(),
      voided_by = auth.uid(),
      void_reason = btrim(p_reason)
  WHERE id = p_transaction_id AND voided_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active transaction not found'
      USING ERRCODE = 'P0002';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.audit_transaction_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.record_appointment_transaction(uuid, numeric, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.correct_appointment_transaction(uuid, numeric, text, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.void_appointment_transaction(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_appointment_transaction(uuid, numeric, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.correct_appointment_transaction(uuid, numeric, text, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.void_appointment_transaction(uuid, text) TO authenticated;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00025','transaction_history', ARRAY[$mcare_sql$-- Transactions are records of in-person payments after completed services.
-- This migration adds no checkout flow or payment-provider integration.
CREATE TABLE IF NOT EXISTS public.transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  appointment_id uuid NOT NULL UNIQUE REFERENCES public.appointments(id) ON DELETE RESTRICT,
  amount numeric(12, 2) NOT NULL CHECK (amount >= 0),
  currency text NOT NULL DEFAULT 'PHP' CHECK (currency ~ '^[A-Z]{3}$'),
  payment_method text NOT NULL CHECK (length(btrim(payment_method)) BETWEEN 1 AND 40),
  notes text,
  recorded_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  voided_at timestamptz,
  voided_by uuid REFERENCES public.profiles(id) ON DELETE RESTRICT,
  void_reason text,
  CONSTRAINT transactions_void_metadata_consistent CHECK (
    (voided_at IS NULL AND voided_by IS NULL AND void_reason IS NULL)
    OR (
      voided_at IS NOT NULL
      AND voided_by IS NOT NULL
      AND length(btrim(coalesce(void_reason, ''))) > 0
    )
  )
);

CREATE INDEX IF NOT EXISTS idx_transactions_user_created_at
  ON public.transactions(user_id, created_at DESC);

ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS transactions_select_policy ON public.transactions;
CREATE POLICY transactions_select_policy
  ON public.transactions FOR SELECT
  TO authenticated
  USING (
    (user_id = auth.uid() AND public.current_user_role() = 'patient')
    OR public.current_user_role() IN ('doctor', 'admin')
  );

-- Patient and staff clients may read through RLS. All writes are done through
-- narrowly scoped SECURITY DEFINER functions below.
REVOKE ALL ON TABLE public.transactions FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.transactions TO authenticated;

CREATE OR REPLACE FUNCTION public.audit_transaction_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.audit_logs (user_id, action, table_name, record_id, old_data, new_data)
  VALUES (
    auth.uid(),
    CASE WHEN NEW.voided_at IS NOT NULL AND OLD.voided_at IS NULL THEN 'VOID' ELSE 'UPDATE' END,
    'transactions',
    NEW.id,
    jsonb_build_object(
      'amount', OLD.amount,
      'currency', OLD.currency,
      'payment_method', OLD.payment_method,
      'notes', OLD.notes,
      'voided_at', OLD.voided_at,
      'voided_by', OLD.voided_by,
      'void_reason', OLD.void_reason
    ),
    jsonb_build_object(
      'amount', NEW.amount,
      'currency', NEW.currency,
      'payment_method', NEW.payment_method,
      'notes', NEW.notes,
      'voided_at', NEW.voided_at,
      'voided_by', NEW.voided_by,
      'void_reason', NEW.void_reason
    )
  );
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_transaction_change ON public.transactions;
CREATE TRIGGER trg_audit_transaction_change
  AFTER UPDATE OF amount, currency, payment_method, notes, voided_at, voided_by, void_reason
  ON public.transactions
  FOR EACH ROW
  EXECUTE FUNCTION public.audit_transaction_change();

CREATE OR REPLACE FUNCTION public.record_appointment_transaction(
  p_appointment_id uuid,
  p_amount numeric,
  p_payment_method text,
  p_currency text DEFAULT 'PHP',
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role;
  v_patient_profile_id uuid;
  v_appointment_doctor_id uuid;
  v_appointment_status public.appointment_status;
  v_transaction_id uuid;
  v_currency text := upper(btrim(coalesce(p_currency, 'PHP')));
  v_payment_method text := btrim(coalesce(p_payment_method, ''));
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in is required to record a transaction'
      USING ERRCODE = '42501';
  END IF;

  SELECT p.role INTO v_role
  FROM public.profiles AS p
  WHERE p.id = auth.uid();

  IF v_role IS NULL OR v_role NOT IN ('doctor', 'admin') THEN
    RAISE EXCEPTION 'Doctor or clinic admin access is required to record a transaction'
      USING ERRCODE = '42501';
  END IF;

  IF p_amount IS NULL OR p_amount < 0 THEN
    RAISE EXCEPTION 'Amount must be zero or greater'
      USING ERRCODE = '22023';
  END IF;
  IF v_payment_method = '' OR length(v_payment_method) > 40 THEN
    RAISE EXCEPTION 'Enter a payment method label, up to 40 characters'
      USING ERRCODE = '22023';
  END IF;
  IF v_currency !~ '^[A-Z]{3}$' THEN
    RAISE EXCEPTION 'Currency must be a three-letter code'
      USING ERRCODE = '22023';
  END IF;

  SELECT a.status, a.doctor_id, pa.profile_id
    INTO v_appointment_status, v_appointment_doctor_id, v_patient_profile_id
  FROM public.appointments AS a
  JOIN public.patients AS pa ON pa.id = a.patient_id
  WHERE a.id = p_appointment_id
  FOR UPDATE OF a;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Appointment not found'
      USING ERRCODE = 'P0002';
  END IF;
  IF v_appointment_status <> 'completed' THEN
    RAISE EXCEPTION 'A transaction can only be recorded for a completed appointment'
      USING ERRCODE = '22023';
  END IF;
  IF v_role = 'doctor' AND public.current_doctor_id() IS DISTINCT FROM v_appointment_doctor_id THEN
    RAISE EXCEPTION 'Doctors may record transactions only for their own appointments'
      USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.transactions (
    user_id, appointment_id, amount, currency, payment_method, notes, recorded_by
  ) VALUES (
    v_patient_profile_id,
    p_appointment_id,
    p_amount,
    v_currency,
    v_payment_method,
    NULLIF(btrim(p_notes), ''),
    auth.uid()
  )
  RETURNING id INTO v_transaction_id;

  RETURN v_transaction_id;
EXCEPTION WHEN unique_violation THEN
  RAISE EXCEPTION 'A transaction is already recorded for this appointment'
    USING ERRCODE = '23505';
END;
$$;

CREATE OR REPLACE FUNCTION public.correct_appointment_transaction(
  p_transaction_id uuid,
  p_amount numeric,
  p_payment_method text,
  p_currency text DEFAULT 'PHP',
  p_notes text DEFAULT NULL,
  p_reason text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_currency text := upper(btrim(coalesce(p_currency, 'PHP')));
  v_payment_method text := btrim(coalesce(p_payment_method, ''));
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Clinic admin access is required to correct a transaction'
      USING ERRCODE = '42501';
  END IF;
  IF p_amount IS NULL OR p_amount < 0 OR v_payment_method = ''
     OR length(v_payment_method) > 40 OR v_currency !~ '^[A-Z]{3}$'
     OR length(btrim(coalesce(p_reason, ''))) = 0 THEN
    RAISE EXCEPTION 'Provide a valid amount, payment method, currency, and correction reason'
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.transactions
  SET amount = p_amount,
      currency = v_currency,
      payment_method = v_payment_method,
      notes = NULLIF(btrim(p_notes), '')
  WHERE id = p_transaction_id AND voided_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active transaction not found'
      USING ERRCODE = 'P0002';
  END IF;

  -- Keep the reason alongside the immutable old/new values in audit_logs.
  UPDATE public.audit_logs
  SET new_data = new_data || jsonb_build_object('correction_reason', btrim(p_reason))
  WHERE id = (
    SELECT al.id
    FROM public.audit_logs AS al
    WHERE al.table_name = 'transactions'
      AND al.action = 'UPDATE'
      AND al.record_id = p_transaction_id
      AND al.user_id = auth.uid()
    ORDER BY al.created_at DESC, al.id DESC
    LIMIT 1
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.void_appointment_transaction(
  p_transaction_id uuid,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Clinic admin access is required to void a transaction'
      USING ERRCODE = '42501';
  END IF;
  IF length(btrim(coalesce(p_reason, ''))) = 0 THEN
    RAISE EXCEPTION 'A reason is required to void a transaction'
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.transactions
  SET voided_at = now(),
      voided_by = auth.uid(),
      void_reason = btrim(p_reason)
  WHERE id = p_transaction_id AND voided_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active transaction not found'
      USING ERRCODE = 'P0002';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.audit_transaction_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.record_appointment_transaction(uuid, numeric, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.correct_appointment_transaction(uuid, numeric, text, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.void_appointment_transaction(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_appointment_transaction(uuid, numeric, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.correct_appointment_transaction(uuid, numeric, text, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.void_appointment_transaction(uuid, text) TO authenticated;
$mcare_sql$]);

-- === 00026_appointment_workflow ===
-- Role-checked RPCs own appointment status/time changes.
ALTER TABLE public.appointments ADD COLUMN IF NOT EXISTS cancellation_reason text;

CREATE OR REPLACE FUNCTION public.require_appointment_workflow()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND (
    NEW.status IS DISTINCT FROM OLD.status OR
    NEW.start_time IS DISTINCT FROM OLD.start_time OR
    NEW.end_time IS DISTINCT FROM OLD.end_time OR
    NEW.cancellation_reason IS DISTINCT FROM OLD.cancellation_reason
  ) AND coalesce(current_setting('mcare.appointment_action', true), '') NOT IN
    ('approve', 'reschedule', 'cancel', 'decline', 'complete') THEN
    RAISE EXCEPTION 'Use an appointment workflow action to change status or time' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_require_appointment_workflow ON public.appointments;
CREATE TRIGGER trg_require_appointment_workflow BEFORE UPDATE ON public.appointments
FOR EACH ROW EXECUTE FUNCTION public.require_appointment_workflow();

CREATE OR REPLACE FUNCTION public.approve_appointment(p_appointment_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_status public.appointment_status;
BEGIN
  IF coalesce(public.current_user_role()::text, '') NOT IN ('admin', 'receptionist') THEN
    RAISE EXCEPTION 'Admin or receptionist access is required' USING ERRCODE = '42501';
  END IF;
  SELECT status INTO v_status FROM public.appointments WHERE id = p_appointment_id FOR UPDATE;
  IF NOT FOUND OR v_status <> 'pending' THEN
    RAISE EXCEPTION 'Only pending appointments can be approved' USING ERRCODE = 'P0001';
  END IF;
  PERFORM set_config('mcare.appointment_action', 'approve', true);
  UPDATE public.appointments SET status = 'approved', cancellation_reason = NULL, updated_at = now()
  WHERE id = p_appointment_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.reschedule_appointment(p_appointment_id uuid, p_start_time timestamptz)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_appointment public.appointments%ROWTYPE;
  v_duration integer;
  v_local_start timestamp;
  v_weekday integer;
  v_end_time timestamptz;
BEGIN
  IF coalesce(public.current_user_role()::text, '') NOT IN ('admin', 'receptionist') THEN
    RAISE EXCEPTION 'Admin or receptionist access is required' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_appointment FROM public.appointments WHERE id = p_appointment_id FOR UPDATE;
  IF NOT FOUND OR v_appointment.status NOT IN ('pending', 'approved', 'rescheduled') THEN
    RAISE EXCEPTION 'This appointment can no longer be rescheduled' USING ERRCODE = 'P0001';
  END IF;
  IF p_start_time IS NULL OR p_start_time <= now() THEN
    RAISE EXCEPTION 'Choose a future appointment time' USING ERRCODE = '22023';
  END IF;
  SELECT duration_minutes INTO v_duration FROM public.services
  WHERE id = v_appointment.service_id AND is_active = true;
  IF v_duration IS NULL OR v_duration < 1 THEN
    RAISE EXCEPTION 'The selected service is unavailable' USING ERRCODE = '22023';
  END IF;
  v_local_start := p_start_time AT TIME ZONE 'Asia/Manila';
  v_weekday := EXTRACT(DOW FROM v_local_start)::integer;
  IF v_weekday IN (0, 6) THEN
    RAISE EXCEPTION 'Weekend appointments are not allowed' USING ERRCODE = '22023';
  END IF;
  v_end_time := p_start_time + make_interval(mins => v_duration);

  IF NOT EXISTS (
    SELECT 1 FROM public.doctor_schedules ds
    WHERE ds.doctor_id = v_appointment.doctor_id AND ds.weekday = v_weekday
      AND v_local_start::time >= ds.start_time
      AND v_local_start::time + make_interval(mins => v_duration) <= ds.end_time
      AND mod(EXTRACT(EPOCH FROM (v_local_start::time - ds.start_time))::integer, v_duration * 60) = 0
  ) THEN
    RAISE EXCEPTION 'Choose an available slot during clinic hours' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.schedule_exceptions se
    WHERE se.doctor_id = v_appointment.doctor_id AND se.exception_date = v_local_start::date AND se.is_blocked
      AND (se.start_time IS NULL OR se.end_time IS NULL OR
        (v_local_start::time < se.end_time AND v_local_start::time + make_interval(mins => v_duration) > se.start_time))
  ) THEN
    RAISE EXCEPTION 'Choose a time outside the doctor’s blocked schedule' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.appointments a WHERE a.id <> v_appointment.id
      AND a.doctor_id = v_appointment.doctor_id AND a.status <> 'cancelled'
      AND tstzrange(a.start_time, a.end_time) && tstzrange(p_start_time, v_end_time)
  ) THEN
    RAISE EXCEPTION 'That appointment time is already taken' USING ERRCODE = '23P01';
  END IF;
  PERFORM set_config('mcare.appointment_action', 'reschedule', true);
  UPDATE public.appointments SET start_time = p_start_time, end_time = v_end_time,
    status = 'rescheduled', cancellation_reason = NULL, updated_at = now()
  WHERE id = v_appointment.id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time is already taken' USING ERRCODE = '23P01';
END;
$$;

CREATE OR REPLACE FUNCTION public.cancel_appointment(p_appointment_id uuid, p_reason text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_status public.appointment_status;
BEGIN
  IF coalesce(public.current_user_role()::text, '') NOT IN ('admin', 'receptionist') THEN
    RAISE EXCEPTION 'Admin or receptionist access is required' USING ERRCODE = '42501';
  END IF;
  IF nullif(btrim(p_reason), '') IS NULL THEN
    RAISE EXCEPTION 'A cancellation reason is required' USING ERRCODE = '22023';
  END IF;
  SELECT status INTO v_status FROM public.appointments WHERE id = p_appointment_id FOR UPDATE;
  IF NOT FOUND OR v_status NOT IN ('pending', 'approved', 'rescheduled') THEN
    RAISE EXCEPTION 'This appointment can no longer be cancelled' USING ERRCODE = 'P0001';
  END IF;
  PERFORM set_config('mcare.appointment_action', 'cancel', true);
  UPDATE public.appointments SET status = 'cancelled', cancellation_reason = btrim(p_reason), updated_at = now()
  WHERE id = p_appointment_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.decline_appointment(p_appointment_id uuid, p_reason text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_status public.appointment_status;
BEGIN
  IF coalesce(public.current_user_role()::text, '') NOT IN ('admin', 'receptionist') THEN
    RAISE EXCEPTION 'Admin or receptionist access is required' USING ERRCODE = '42501';
  END IF;
  IF nullif(btrim(p_reason), '') IS NULL THEN
    RAISE EXCEPTION 'A decline reason is required' USING ERRCODE = '22023';
  END IF;
  SELECT status INTO v_status FROM public.appointments WHERE id = p_appointment_id FOR UPDATE;
  IF NOT FOUND OR v_status <> 'pending' THEN
    RAISE EXCEPTION 'Only pending appointments can be declined' USING ERRCODE = 'P0001';
  END IF;
  PERFORM set_config('mcare.appointment_action', 'decline', true);
  UPDATE public.appointments SET status = 'cancelled', cancellation_reason = btrim(p_reason), updated_at = now()
  WHERE id = p_appointment_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_appointment(p_appointment_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_status public.appointment_status;
BEGIN
  IF coalesce(public.current_user_role()::text, '') <> 'doctor' OR public.current_doctor_id() IS NULL THEN
    RAISE EXCEPTION 'Doctor access is required' USING ERRCODE = '42501';
  END IF;
  SELECT status INTO v_status FROM public.appointments
  WHERE id = p_appointment_id AND doctor_id = public.current_doctor_id() FOR UPDATE;
  IF NOT FOUND OR v_status <> 'approved' THEN
    RAISE EXCEPTION 'Only approved appointments can be completed' USING ERRCODE = 'P0001';
  END IF;
  PERFORM set_config('mcare.appointment_action', 'complete', true);
  UPDATE public.appointments SET status = 'completed', updated_at = now() WHERE id = p_appointment_id;
END;
$$;

REVOKE ALL ON FUNCTION public.approve_appointment(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.reschedule_appointment(uuid, timestamptz) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_appointment(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.decline_appointment(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_appointment(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_appointment(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.reschedule_appointment(uuid, timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_appointment(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.decline_appointment(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_appointment(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.notify_appointment_status_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_user_id uuid;
  v_doctor text;
  v_service text;
  v_title text;
  v_body text;
  v_action text;
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.status IS NOT DISTINCT FROM NEW.status THEN RETURN NEW; END IF;
  SELECT profile_id INTO v_user_id FROM public.patients WHERE id = NEW.patient_id;
  IF v_user_id IS NULL THEN RETURN NEW; END IF;
  SELECT p.full_name INTO v_doctor FROM public.doctors d JOIN public.profiles p ON p.id = d.profile_id WHERE d.id = NEW.doctor_id;
  SELECT name INTO v_service FROM public.services WHERE id = NEW.service_id;
  v_action := coalesce(current_setting('mcare.appointment_action', true), '');

  IF TG_OP = 'INSERT' AND NEW.status = 'pending' THEN
    v_title := 'Appointment Pending Approval';
    v_body := format('Your %s appointment request with %s for %s is pending clinic approval.',
      coalesce(v_service, 'visit'), coalesce(v_doctor, 'the doctor'),
      to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'));
  ELSE
    CASE NEW.status
      WHEN 'approved' THEN
        v_title := 'Appointment Approved';
        v_body := format('Your %s appointment with %s for %s has been approved.', coalesce(v_service, 'visit'),
          coalesce(v_doctor, 'the doctor'), to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'));
      WHEN 'rescheduled' THEN
        v_title := 'Appointment Rescheduled';
        v_body := format('Your %s appointment with %s has been rescheduled to %s.', coalesce(v_service, 'visit'),
          coalesce(v_doctor, 'the doctor'), to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'));
      WHEN 'cancelled' THEN
        IF v_action = 'decline' THEN
          v_title := 'Appointment Request Declined';
          v_body := format('Your %s appointment request for %s was declined. Reason: %s', coalesce(v_service, 'visit'),
            to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'),
            coalesce(NEW.cancellation_reason, 'Please contact the clinic for details.'));
        ELSE
          v_title := 'Appointment Cancelled';
          v_body := format('Your %s appointment for %s has been cancelled. Reason: %s', coalesce(v_service, 'visit'),
            to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'),
            coalesce(NEW.cancellation_reason, 'Please contact the clinic for details.'));
        END IF;
      WHEN 'completed' THEN
        v_title := 'Appointment Completed';
        v_body := format('Your consultation record for %s is ready to view in the M-Care mobile app.', coalesce(v_service, 'your visit'));
      ELSE
        v_title := 'Appointment Update';
        v_body := format('The status of your appointment for %s is now %s.', to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY'), NEW.status);
    END CASE;
  END IF;
  INSERT INTO public.notifications (user_id, title, body, is_read, created_at)
  VALUES (v_user_id, v_title, v_body, false, now());
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_notify_appointment_status_change ON public.appointments;
CREATE TRIGGER trg_notify_appointment_status_change AFTER INSERT OR UPDATE OF status ON public.appointments
FOR EACH ROW EXECUTE FUNCTION public.notify_appointment_status_change();


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00026','appointment_workflow', ARRAY[$mcare_sql$-- Role-checked RPCs own appointment status/time changes.
ALTER TABLE public.appointments ADD COLUMN IF NOT EXISTS cancellation_reason text;

CREATE OR REPLACE FUNCTION public.require_appointment_workflow()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND (
    NEW.status IS DISTINCT FROM OLD.status OR
    NEW.start_time IS DISTINCT FROM OLD.start_time OR
    NEW.end_time IS DISTINCT FROM OLD.end_time OR
    NEW.cancellation_reason IS DISTINCT FROM OLD.cancellation_reason
  ) AND coalesce(current_setting('mcare.appointment_action', true), '') NOT IN
    ('approve', 'reschedule', 'cancel', 'decline', 'complete') THEN
    RAISE EXCEPTION 'Use an appointment workflow action to change status or time' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_require_appointment_workflow ON public.appointments;
CREATE TRIGGER trg_require_appointment_workflow BEFORE UPDATE ON public.appointments
FOR EACH ROW EXECUTE FUNCTION public.require_appointment_workflow();

CREATE OR REPLACE FUNCTION public.approve_appointment(p_appointment_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_status public.appointment_status;
BEGIN
  IF coalesce(public.current_user_role()::text, '') NOT IN ('admin', 'receptionist') THEN
    RAISE EXCEPTION 'Admin or receptionist access is required' USING ERRCODE = '42501';
  END IF;
  SELECT status INTO v_status FROM public.appointments WHERE id = p_appointment_id FOR UPDATE;
  IF NOT FOUND OR v_status <> 'pending' THEN
    RAISE EXCEPTION 'Only pending appointments can be approved' USING ERRCODE = 'P0001';
  END IF;
  PERFORM set_config('mcare.appointment_action', 'approve', true);
  UPDATE public.appointments SET status = 'approved', cancellation_reason = NULL, updated_at = now()
  WHERE id = p_appointment_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.reschedule_appointment(p_appointment_id uuid, p_start_time timestamptz)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_appointment public.appointments%ROWTYPE;
  v_duration integer;
  v_local_start timestamp;
  v_weekday integer;
  v_end_time timestamptz;
BEGIN
  IF coalesce(public.current_user_role()::text, '') NOT IN ('admin', 'receptionist') THEN
    RAISE EXCEPTION 'Admin or receptionist access is required' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_appointment FROM public.appointments WHERE id = p_appointment_id FOR UPDATE;
  IF NOT FOUND OR v_appointment.status NOT IN ('pending', 'approved', 'rescheduled') THEN
    RAISE EXCEPTION 'This appointment can no longer be rescheduled' USING ERRCODE = 'P0001';
  END IF;
  IF p_start_time IS NULL OR p_start_time <= now() THEN
    RAISE EXCEPTION 'Choose a future appointment time' USING ERRCODE = '22023';
  END IF;
  SELECT duration_minutes INTO v_duration FROM public.services
  WHERE id = v_appointment.service_id AND is_active = true;
  IF v_duration IS NULL OR v_duration < 1 THEN
    RAISE EXCEPTION 'The selected service is unavailable' USING ERRCODE = '22023';
  END IF;
  v_local_start := p_start_time AT TIME ZONE 'Asia/Manila';
  v_weekday := EXTRACT(DOW FROM v_local_start)::integer;
  IF v_weekday IN (0, 6) THEN
    RAISE EXCEPTION 'Weekend appointments are not allowed' USING ERRCODE = '22023';
  END IF;
  v_end_time := p_start_time + make_interval(mins => v_duration);

  IF NOT EXISTS (
    SELECT 1 FROM public.doctor_schedules ds
    WHERE ds.doctor_id = v_appointment.doctor_id AND ds.weekday = v_weekday
      AND v_local_start::time >= ds.start_time
      AND v_local_start::time + make_interval(mins => v_duration) <= ds.end_time
      AND mod(EXTRACT(EPOCH FROM (v_local_start::time - ds.start_time))::integer, v_duration * 60) = 0
  ) THEN
    RAISE EXCEPTION 'Choose an available slot during clinic hours' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.schedule_exceptions se
    WHERE se.doctor_id = v_appointment.doctor_id AND se.exception_date = v_local_start::date AND se.is_blocked
      AND (se.start_time IS NULL OR se.end_time IS NULL OR
        (v_local_start::time < se.end_time AND v_local_start::time + make_interval(mins => v_duration) > se.start_time))
  ) THEN
    RAISE EXCEPTION 'Choose a time outside the doctor’s blocked schedule' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.appointments a WHERE a.id <> v_appointment.id
      AND a.doctor_id = v_appointment.doctor_id AND a.status <> 'cancelled'
      AND tstzrange(a.start_time, a.end_time) && tstzrange(p_start_time, v_end_time)
  ) THEN
    RAISE EXCEPTION 'That appointment time is already taken' USING ERRCODE = '23P01';
  END IF;
  PERFORM set_config('mcare.appointment_action', 'reschedule', true);
  UPDATE public.appointments SET start_time = p_start_time, end_time = v_end_time,
    status = 'rescheduled', cancellation_reason = NULL, updated_at = now()
  WHERE id = v_appointment.id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time is already taken' USING ERRCODE = '23P01';
END;
$$;

CREATE OR REPLACE FUNCTION public.cancel_appointment(p_appointment_id uuid, p_reason text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_status public.appointment_status;
BEGIN
  IF coalesce(public.current_user_role()::text, '') NOT IN ('admin', 'receptionist') THEN
    RAISE EXCEPTION 'Admin or receptionist access is required' USING ERRCODE = '42501';
  END IF;
  IF nullif(btrim(p_reason), '') IS NULL THEN
    RAISE EXCEPTION 'A cancellation reason is required' USING ERRCODE = '22023';
  END IF;
  SELECT status INTO v_status FROM public.appointments WHERE id = p_appointment_id FOR UPDATE;
  IF NOT FOUND OR v_status NOT IN ('pending', 'approved', 'rescheduled') THEN
    RAISE EXCEPTION 'This appointment can no longer be cancelled' USING ERRCODE = 'P0001';
  END IF;
  PERFORM set_config('mcare.appointment_action', 'cancel', true);
  UPDATE public.appointments SET status = 'cancelled', cancellation_reason = btrim(p_reason), updated_at = now()
  WHERE id = p_appointment_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.decline_appointment(p_appointment_id uuid, p_reason text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_status public.appointment_status;
BEGIN
  IF coalesce(public.current_user_role()::text, '') NOT IN ('admin', 'receptionist') THEN
    RAISE EXCEPTION 'Admin or receptionist access is required' USING ERRCODE = '42501';
  END IF;
  IF nullif(btrim(p_reason), '') IS NULL THEN
    RAISE EXCEPTION 'A decline reason is required' USING ERRCODE = '22023';
  END IF;
  SELECT status INTO v_status FROM public.appointments WHERE id = p_appointment_id FOR UPDATE;
  IF NOT FOUND OR v_status <> 'pending' THEN
    RAISE EXCEPTION 'Only pending appointments can be declined' USING ERRCODE = 'P0001';
  END IF;
  PERFORM set_config('mcare.appointment_action', 'decline', true);
  UPDATE public.appointments SET status = 'cancelled', cancellation_reason = btrim(p_reason), updated_at = now()
  WHERE id = p_appointment_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_appointment(p_appointment_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_status public.appointment_status;
BEGIN
  IF coalesce(public.current_user_role()::text, '') <> 'doctor' OR public.current_doctor_id() IS NULL THEN
    RAISE EXCEPTION 'Doctor access is required' USING ERRCODE = '42501';
  END IF;
  SELECT status INTO v_status FROM public.appointments
  WHERE id = p_appointment_id AND doctor_id = public.current_doctor_id() FOR UPDATE;
  IF NOT FOUND OR v_status <> 'approved' THEN
    RAISE EXCEPTION 'Only approved appointments can be completed' USING ERRCODE = 'P0001';
  END IF;
  PERFORM set_config('mcare.appointment_action', 'complete', true);
  UPDATE public.appointments SET status = 'completed', updated_at = now() WHERE id = p_appointment_id;
END;
$$;

REVOKE ALL ON FUNCTION public.approve_appointment(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.reschedule_appointment(uuid, timestamptz) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_appointment(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.decline_appointment(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_appointment(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_appointment(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.reschedule_appointment(uuid, timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_appointment(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.decline_appointment(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_appointment(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.notify_appointment_status_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_user_id uuid;
  v_doctor text;
  v_service text;
  v_title text;
  v_body text;
  v_action text;
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.status IS NOT DISTINCT FROM NEW.status THEN RETURN NEW; END IF;
  SELECT profile_id INTO v_user_id FROM public.patients WHERE id = NEW.patient_id;
  IF v_user_id IS NULL THEN RETURN NEW; END IF;
  SELECT p.full_name INTO v_doctor FROM public.doctors d JOIN public.profiles p ON p.id = d.profile_id WHERE d.id = NEW.doctor_id;
  SELECT name INTO v_service FROM public.services WHERE id = NEW.service_id;
  v_action := coalesce(current_setting('mcare.appointment_action', true), '');

  IF TG_OP = 'INSERT' AND NEW.status = 'pending' THEN
    v_title := 'Appointment Pending Approval';
    v_body := format('Your %s appointment request with %s for %s is pending clinic approval.',
      coalesce(v_service, 'visit'), coalesce(v_doctor, 'the doctor'),
      to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'));
  ELSE
    CASE NEW.status
      WHEN 'approved' THEN
        v_title := 'Appointment Approved';
        v_body := format('Your %s appointment with %s for %s has been approved.', coalesce(v_service, 'visit'),
          coalesce(v_doctor, 'the doctor'), to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'));
      WHEN 'rescheduled' THEN
        v_title := 'Appointment Rescheduled';
        v_body := format('Your %s appointment with %s has been rescheduled to %s.', coalesce(v_service, 'visit'),
          coalesce(v_doctor, 'the doctor'), to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'));
      WHEN 'cancelled' THEN
        IF v_action = 'decline' THEN
          v_title := 'Appointment Request Declined';
          v_body := format('Your %s appointment request for %s was declined. Reason: %s', coalesce(v_service, 'visit'),
            to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'),
            coalesce(NEW.cancellation_reason, 'Please contact the clinic for details.'));
        ELSE
          v_title := 'Appointment Cancelled';
          v_body := format('Your %s appointment for %s has been cancelled. Reason: %s', coalesce(v_service, 'visit'),
            to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'),
            coalesce(NEW.cancellation_reason, 'Please contact the clinic for details.'));
        END IF;
      WHEN 'completed' THEN
        v_title := 'Appointment Completed';
        v_body := format('Your consultation record for %s is ready to view in the M-Care mobile app.', coalesce(v_service, 'your visit'));
      ELSE
        v_title := 'Appointment Update';
        v_body := format('The status of your appointment for %s is now %s.', to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY'), NEW.status);
    END CASE;
  END IF;
  INSERT INTO public.notifications (user_id, title, body, is_read, created_at)
  VALUES (v_user_id, v_title, v_body, false, now());
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_notify_appointment_status_change ON public.appointments;
CREATE TRIGGER trg_notify_appointment_status_change AFTER INSERT OR UPDATE OF status ON public.appointments
FOR EACH ROW EXECUTE FUNCTION public.notify_appointment_status_change();
$mcare_sql$]);

-- === 00027_complete_rescheduled_appointments ===
-- A rescheduled appointment remains approved for doctor completion.
CREATE OR REPLACE FUNCTION public.complete_appointment(p_appointment_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_status public.appointment_status;
BEGIN
  IF coalesce(public.current_user_role()::text, '') <> 'doctor' OR public.current_doctor_id() IS NULL THEN
    RAISE EXCEPTION 'Doctor access is required' USING ERRCODE = '42501';
  END IF;
  SELECT status INTO v_status FROM public.appointments
  WHERE id = p_appointment_id AND doctor_id = public.current_doctor_id() FOR UPDATE;
  IF NOT FOUND OR v_status NOT IN ('approved', 'rescheduled') THEN
    RAISE EXCEPTION 'Only approved or rescheduled appointments can be completed' USING ERRCODE = 'P0001';
  END IF;
  PERFORM set_config('mcare.appointment_action', 'complete', true);
  UPDATE public.appointments SET status = 'completed', updated_at = now() WHERE id = p_appointment_id;
END;
$$;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00027','complete_rescheduled_appointments', ARRAY[$mcare_sql$-- A rescheduled appointment remains approved for doctor completion.
CREATE OR REPLACE FUNCTION public.complete_appointment(p_appointment_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_status public.appointment_status;
BEGIN
  IF coalesce(public.current_user_role()::text, '') <> 'doctor' OR public.current_doctor_id() IS NULL THEN
    RAISE EXCEPTION 'Doctor access is required' USING ERRCODE = '42501';
  END IF;
  SELECT status INTO v_status FROM public.appointments
  WHERE id = p_appointment_id AND doctor_id = public.current_doctor_id() FOR UPDATE;
  IF NOT FOUND OR v_status NOT IN ('approved', 'rescheduled') THEN
    RAISE EXCEPTION 'Only approved or rescheduled appointments can be completed' USING ERRCODE = 'P0001';
  END IF;
  PERFORM set_config('mcare.appointment_action', 'complete', true);
  UPDATE public.appointments SET status = 'completed', updated_at = now() WHERE id = p_appointment_id;
END;
$$;
$mcare_sql$]);

-- === 00028_allow_patient_cancel_rpc ===
-- Preserve the existing patient cancellation RPC while keeping direct status edits blocked.
CREATE OR REPLACE FUNCTION public.require_appointment_workflow()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT (
    NEW.status IS DISTINCT FROM OLD.status OR
    NEW.start_time IS DISTINCT FROM OLD.start_time OR
    NEW.end_time IS DISTINCT FROM OLD.end_time OR
    NEW.cancellation_reason IS DISTINCT FROM OLD.cancellation_reason
  ) THEN
    RETURN NEW;
  END IF;

  IF coalesce(current_setting('mcare.appointment_action', true), '') IN
    ('approve', 'reschedule', 'cancel', 'decline', 'complete') THEN
    RETURN NEW;
  END IF;

  IF public.current_user_role() = 'patient'
     AND NEW.status = 'cancelled'
     AND OLD.patient_id = public.current_patient_id()
     AND OLD.status IN ('pending', 'approved', 'rescheduled')
     AND NEW.start_time IS NOT DISTINCT FROM OLD.start_time
     AND NEW.end_time IS NOT DISTINCT FROM OLD.end_time
     AND NEW.cancellation_reason IS NOT DISTINCT FROM OLD.cancellation_reason THEN
    RETURN NEW;
  END IF;

  RAISE EXCEPTION 'Use an appointment workflow action to change status or time'
    USING ERRCODE = '42501';
END;
$$;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00028','allow_patient_cancel_rpc', ARRAY[$mcare_sql$-- Preserve the existing patient cancellation RPC while keeping direct status edits blocked.
CREATE OR REPLACE FUNCTION public.require_appointment_workflow()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT (
    NEW.status IS DISTINCT FROM OLD.status OR
    NEW.start_time IS DISTINCT FROM OLD.start_time OR
    NEW.end_time IS DISTINCT FROM OLD.end_time OR
    NEW.cancellation_reason IS DISTINCT FROM OLD.cancellation_reason
  ) THEN
    RETURN NEW;
  END IF;

  IF coalesce(current_setting('mcare.appointment_action', true), '') IN
    ('approve', 'reschedule', 'cancel', 'decline', 'complete') THEN
    RETURN NEW;
  END IF;

  IF public.current_user_role() = 'patient'
     AND NEW.status = 'cancelled'
     AND OLD.patient_id = public.current_patient_id()
     AND OLD.status IN ('pending', 'approved', 'rescheduled')
     AND NEW.start_time IS NOT DISTINCT FROM OLD.start_time
     AND NEW.end_time IS NOT DISTINCT FROM OLD.end_time
     AND NEW.cancellation_reason IS NOT DISTINCT FROM OLD.cancellation_reason THEN
    RETURN NEW;
  END IF;

  RAISE EXCEPTION 'Use an appointment workflow action to change status or time'
    USING ERRCODE = '42501';
END;
$$;
$mcare_sql$]);

-- === 00029_link_status_notifications ===
-- Link appointment status notifications to their appointment for authorized push dispatch.
CREATE OR REPLACE FUNCTION public.notify_appointment_status_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_user_id uuid;
  v_doctor text;
  v_service text;
  v_title text;
  v_body text;
  v_action text;
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.status IS NOT DISTINCT FROM NEW.status THEN RETURN NEW; END IF;
  SELECT profile_id INTO v_user_id FROM public.patients WHERE id = NEW.patient_id;
  IF v_user_id IS NULL THEN RETURN NEW; END IF;
  SELECT p.full_name INTO v_doctor FROM public.doctors d JOIN public.profiles p ON p.id = d.profile_id WHERE d.id = NEW.doctor_id;
  SELECT name INTO v_service FROM public.services WHERE id = NEW.service_id;
  v_action := coalesce(current_setting('mcare.appointment_action', true), '');

  IF TG_OP = 'INSERT' AND NEW.status = 'pending' THEN
    v_title := 'Appointment Pending Approval';
    v_body := format('Your %s appointment request with %s for %s is pending clinic approval.', coalesce(v_service, 'visit'), coalesce(v_doctor, 'the doctor'), to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'));
  ELSE
    CASE NEW.status
      WHEN 'approved' THEN
        v_title := 'Appointment Approved';
        v_body := format('Your %s appointment with %s for %s has been approved.', coalesce(v_service, 'visit'), coalesce(v_doctor, 'the doctor'), to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'));
      WHEN 'rescheduled' THEN
        v_title := 'Appointment Rescheduled';
        v_body := format('Your %s appointment with %s has been rescheduled to %s.', coalesce(v_service, 'visit'), coalesce(v_doctor, 'the doctor'), to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'));
      WHEN 'cancelled' THEN
        IF v_action = 'decline' THEN
          v_title := 'Appointment Request Declined';
          v_body := format('Your %s appointment request for %s was declined. Reason: %s', coalesce(v_service, 'visit'), to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'), coalesce(NEW.cancellation_reason, 'Please contact the clinic for details.'));
        ELSE
          v_title := 'Appointment Cancelled';
          v_body := format('Your %s appointment for %s has been cancelled. Reason: %s', coalesce(v_service, 'visit'), to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'), coalesce(NEW.cancellation_reason, 'Please contact the clinic for details.'));
        END IF;
      WHEN 'completed' THEN
        v_title := 'Appointment Completed';
        v_body := format('Your consultation record for %s is ready to view in the M-Care mobile app.', coalesce(v_service, 'your visit'));
      ELSE
        v_title := 'Appointment Update';
        v_body := format('The status of your appointment for %s is now %s.', to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY'), NEW.status);
    END CASE;
  END IF;

  INSERT INTO public.notifications (user_id, appointment_id, title, body, is_read, created_at)
  VALUES (v_user_id, NEW.id, v_title, v_body, false, now());
  RETURN NEW;
END;
$$;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00029','link_status_notifications', ARRAY[$mcare_sql$-- Link appointment status notifications to their appointment for authorized push dispatch.
CREATE OR REPLACE FUNCTION public.notify_appointment_status_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_user_id uuid;
  v_doctor text;
  v_service text;
  v_title text;
  v_body text;
  v_action text;
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.status IS NOT DISTINCT FROM NEW.status THEN RETURN NEW; END IF;
  SELECT profile_id INTO v_user_id FROM public.patients WHERE id = NEW.patient_id;
  IF v_user_id IS NULL THEN RETURN NEW; END IF;
  SELECT p.full_name INTO v_doctor FROM public.doctors d JOIN public.profiles p ON p.id = d.profile_id WHERE d.id = NEW.doctor_id;
  SELECT name INTO v_service FROM public.services WHERE id = NEW.service_id;
  v_action := coalesce(current_setting('mcare.appointment_action', true), '');

  IF TG_OP = 'INSERT' AND NEW.status = 'pending' THEN
    v_title := 'Appointment Pending Approval';
    v_body := format('Your %s appointment request with %s for %s is pending clinic approval.', coalesce(v_service, 'visit'), coalesce(v_doctor, 'the doctor'), to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'));
  ELSE
    CASE NEW.status
      WHEN 'approved' THEN
        v_title := 'Appointment Approved';
        v_body := format('Your %s appointment with %s for %s has been approved.', coalesce(v_service, 'visit'), coalesce(v_doctor, 'the doctor'), to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'));
      WHEN 'rescheduled' THEN
        v_title := 'Appointment Rescheduled';
        v_body := format('Your %s appointment with %s has been rescheduled to %s.', coalesce(v_service, 'visit'), coalesce(v_doctor, 'the doctor'), to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'));
      WHEN 'cancelled' THEN
        IF v_action = 'decline' THEN
          v_title := 'Appointment Request Declined';
          v_body := format('Your %s appointment request for %s was declined. Reason: %s', coalesce(v_service, 'visit'), to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'), coalesce(NEW.cancellation_reason, 'Please contact the clinic for details.'));
        ELSE
          v_title := 'Appointment Cancelled';
          v_body := format('Your %s appointment for %s has been cancelled. Reason: %s', coalesce(v_service, 'visit'), to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY at HH12:MI AM'), coalesce(NEW.cancellation_reason, 'Please contact the clinic for details.'));
        END IF;
      WHEN 'completed' THEN
        v_title := 'Appointment Completed';
        v_body := format('Your consultation record for %s is ready to view in the M-Care mobile app.', coalesce(v_service, 'your visit'));
      ELSE
        v_title := 'Appointment Update';
        v_body := format('The status of your appointment for %s is now %s.', to_char(NEW.start_time AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY'), NEW.status);
    END CASE;
  END IF;

  INSERT INTO public.notifications (user_id, appointment_id, title, body, is_read, created_at)
  VALUES (v_user_id, NEW.id, v_title, v_body, false, now());
  RETURN NEW;
END;
$$;
$mcare_sql$]);

-- === 00030_medical_history ===
-- General medical history, separate from the visit-specific HPI.
-- Existing medical_records RLS policies continue to govern this column and
-- patients can only read rows linked to their own patient profile.
ALTER TABLE public.medical_records
  ADD COLUMN IF NOT EXISTS medical_history text;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00030','medical_history', ARRAY[$mcare_sql$-- General medical history, separate from the visit-specific HPI.
-- Existing medical_records RLS policies continue to govern this column and
-- patients can only read rows linked to their own patient profile.
ALTER TABLE public.medical_records
  ADD COLUMN IF NOT EXISTS medical_history text;
$mcare_sql$]);

-- === 00031_inventory_items ===
-- Inventory management for medical consumables (admin only).
-- The clinic operates with Dr. Bernice Paule (doctor) plus admin/receptionist
-- staff; inventory is an admin-only workspace per docs/DESIGN.md.
CREATE TABLE IF NOT EXISTS public.inventory_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 120),
  category text NOT NULL DEFAULT 'General' CHECK (length(btrim(category)) BETWEEN 1 AND 60),
  unit text NOT NULL DEFAULT 'piece' CHECK (length(btrim(unit)) BETWEEN 1 AND 30),
  current_stock integer NOT NULL DEFAULT 0 CHECK (current_stock >= 0),
  minimum_stock integer NOT NULL DEFAULT 5 CHECK (minimum_stock >= 0),
  location text CHECK (location IS NULL OR length(btrim(location)) <= 120),
  batch_number text CHECK (batch_number IS NULL OR length(btrim(batch_number)) <= 60),
  expiry_date date CHECK (expiry_date IS NULL OR expiry_date >= DATE '2000-01-01'),
  last_updated timestamptz NOT NULL DEFAULT now(),
  created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_inventory_items_category
  ON public.inventory_items(category);
CREATE INDEX IF NOT EXISTS idx_inventory_items_low_stock
  ON public.inventory_items(current_stock, minimum_stock);

ALTER TABLE public.inventory_items ENABLE ROW LEVEL SECURITY;

-- Admin-only access: inventory is an Administration/Operations workspace.
DROP POLICY IF EXISTS inventory_items_admin_all ON public.inventory_items;
CREATE POLICY inventory_items_admin_all
  ON public.inventory_items
  TO authenticated
  USING (public.is_admin())
  WITH CHECK (public.is_admin());

REVOKE ALL ON TABLE public.inventory_items FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.inventory_items TO authenticated;

-- Every stock movement is a ledger row; item.current_stock is derived from it.
CREATE TABLE IF NOT EXISTS public.stock_movements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  item_id uuid NOT NULL REFERENCES public.inventory_items(id) ON DELETE RESTRICT,
  movement_type text NOT NULL CHECK (movement_type IN ('in', 'out', 'adjustment')),
  quantity integer NOT NULL CHECK (quantity > 0),
  used_by text CHECK (used_by IS NULL OR length(btrim(used_by)) <= 120),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 300),
  notes text CHECK (notes IS NULL OR length(btrim(notes)) <= 500),
  stock_after integer NOT NULL CHECK (stock_after >= 0),
  created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_stock_movements_item_created
  ON public.stock_movements(item_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_stock_movements_created
  ON public.stock_movements(created_at DESC);

ALTER TABLE public.stock_movements ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS stock_movements_admin_all ON public.stock_movements;
CREATE POLICY stock_movements_admin_all
  ON public.stock_movements
  TO authenticated
  USING (public.is_admin());

REVOKE ALL ON TABLE public.stock_movements FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.stock_movements TO authenticated;

-- Audit trail on item edits, mirroring the transactions trigger pattern.
CREATE OR REPLACE FUNCTION public.audit_inventory_item_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.audit_logs (user_id, action, table_name, record_id, old_data, new_data)
  VALUES (
    auth.uid(),
    'UPDATE',
    'inventory_items',
    NEW.id,
    jsonb_build_object(
      'name', OLD.name,
      'category', OLD.category,
      'unit', OLD.unit,
      'current_stock', OLD.current_stock,
      'minimum_stock', OLD.minimum_stock,
      'location', OLD.location,
      'batch_number', OLD.batch_number,
      'expiry_date', OLD.expiry_date
    ),
    jsonb_build_object(
      'name', NEW.name,
      'category', NEW.category,
      'unit', NEW.unit,
      'current_stock', NEW.current_stock,
      'minimum_stock', NEW.minimum_stock,
      'location', NEW.location,
      'batch_number', NEW.batch_number,
      'expiry_date', NEW.expiry_date
    )
  );
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_inventory_item_change ON public.inventory_items;
CREATE TRIGGER trg_audit_inventory_item_change
  AFTER UPDATE OF name, category, unit, current_stock, minimum_stock, location, batch_number, expiry_date
  ON public.inventory_items
  FOR EACH ROW
  EXECUTE FUNCTION public.audit_inventory_item_change();

-- Single entry point for stock changes. Admin only. Updates the item,
-- writes a ledger row, and keeps stock_after for the consumption report.
CREATE OR REPLACE FUNCTION public.record_stock_movement(
  p_item_id uuid,
  p_movement_type text,
  p_quantity integer,
  p_reason text,
  p_used_by text DEFAULT NULL,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_item public.inventory_items%ROWTYPE;
  v_stock_after integer;
  v_movement_id uuid;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_used_by text := NULLIF(btrim(coalesce(p_used_by, '')), '');
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Clinic admin access is required to record a stock movement'
      USING ERRCODE = '42501';
  END IF;

  IF p_movement_type NOT IN ('in', 'out', 'adjustment') THEN
    RAISE EXCEPTION 'Movement type must be in, out, or adjustment'
      USING ERRCODE = '22023';
  END IF;
  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'Quantity must be greater than zero'
      USING ERRCODE = '22023';
  END IF;
  IF length(v_reason) = 0 OR length(v_reason) > 300 THEN
    RAISE EXCEPTION 'A reason is required, up to 300 characters'
      USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_item
  FROM public.inventory_items
  WHERE id = p_item_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Inventory item not found'
      USING ERRCODE = 'P0002';
  END IF;

  IF p_movement_type = 'in' THEN
    v_stock_after := v_item.current_stock + p_quantity;
  ELSIF p_movement_type = 'out' THEN
    IF v_item.current_stock < p_quantity THEN
      RAISE EXCEPTION 'Insufficient stock: % available, % requested', v_item.current_stock, p_quantity
        USING ERRCODE = '22023';
    END IF;
    v_stock_after := v_item.current_stock - p_quantity;
  ELSE -- adjustment replaces the counted stock
    v_stock_after := p_quantity;
  END IF;

  UPDATE public.inventory_items
  SET current_stock = v_stock_after,
      last_updated = now()
  WHERE id = p_item_id;

  INSERT INTO public.stock_movements (
    item_id, movement_type, quantity, used_by, reason, notes, stock_after, created_by
  ) VALUES (
    p_item_id, p_movement_type, p_quantity, v_used_by, v_reason,
    NULLIF(btrim(coalesce(p_notes, '')), ''), v_stock_after, auth.uid()
  )
  RETURNING id INTO v_movement_id;

  RETURN v_movement_id;
END;
$$;

-- Admin-only item creation. created_by comes from the signed-in caller, and
-- opening stock above zero is written as the first 'in' ledger row so every
-- stock level stays derivable from stock_movements.
CREATE OR REPLACE FUNCTION public.create_inventory_item(
  p_name text,
  p_category text DEFAULT 'General',
  p_unit text DEFAULT 'piece',
  p_current_stock integer DEFAULT 0,
  p_minimum_stock integer DEFAULT 5,
  p_location text DEFAULT NULL,
  p_batch_number text DEFAULT NULL,
  p_expiry_date date DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_name text := btrim(coalesce(p_name, ''));
  v_category text := btrim(coalesce(p_category, 'General'));
  v_unit text := btrim(coalesce(p_unit, 'piece'));
  v_location text := NULLIF(btrim(coalesce(p_location, '')), '');
  v_batch_number text := NULLIF(btrim(coalesce(p_batch_number, '')), '');
  v_item_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Clinic admin access is required to add an inventory item'
      USING ERRCODE = '42501';
  END IF;

  IF length(v_name) = 0 OR length(v_name) > 120 THEN
    RAISE EXCEPTION 'Enter an item name, up to 120 characters'
      USING ERRCODE = '22023';
  END IF;
  IF length(v_category) = 0 OR length(v_category) > 60 THEN
    RAISE EXCEPTION 'Enter a category, up to 60 characters'
      USING ERRCODE = '22023';
  END IF;
  IF length(v_unit) = 0 OR length(v_unit) > 30 THEN
    RAISE EXCEPTION 'Enter a unit, up to 30 characters'
      USING ERRCODE = '22023';
  END IF;
  IF p_current_stock IS NULL OR p_current_stock < 0 THEN
    RAISE EXCEPTION 'Current stock must be zero or greater'
      USING ERRCODE = '22023';
  END IF;
  IF p_minimum_stock IS NULL OR p_minimum_stock < 0 THEN
    RAISE EXCEPTION 'Minimum stock must be zero or greater'
      USING ERRCODE = '22023';
  END IF;
  IF v_location IS NOT NULL AND length(v_location) > 120 THEN
    RAISE EXCEPTION 'Location is limited to 120 characters'
      USING ERRCODE = '22023';
  END IF;
  IF v_batch_number IS NOT NULL AND length(v_batch_number) > 60 THEN
    RAISE EXCEPTION 'Batch number is limited to 60 characters'
      USING ERRCODE = '22023';
  END IF;
  IF p_expiry_date IS NOT NULL AND p_expiry_date < DATE '2000-01-01' THEN
    RAISE EXCEPTION 'Expiry date is outside the supported range'
      USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.inventory_items (
    name, category, unit, current_stock, minimum_stock,
    location, batch_number, expiry_date, created_by
  ) VALUES (
    v_name, v_category, v_unit, p_current_stock, p_minimum_stock,
    v_location, v_batch_number, p_expiry_date, auth.uid()
  )
  RETURNING id INTO v_item_id;

  IF p_current_stock > 0 THEN
    INSERT INTO public.stock_movements (
      item_id, movement_type, quantity, reason, stock_after, created_by
    ) VALUES (
      v_item_id, 'in', p_current_stock, 'Initial stock on record', p_current_stock, auth.uid()
    );
  END IF;

  RETURN v_item_id;
END;
$$;

-- Movement history is an append-only ledger: this trigger blocks UPDATE and
-- DELETE for every caller except backend maintenance under the service key
-- (auth.role() = 'service_role'), which automated tests use for cleanup.
CREATE OR REPLACE FUNCTION public.protect_stock_movements()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF auth.role() = 'service_role' THEN
    IF TG_OP = 'DELETE' THEN
      RETURN OLD;
    END IF;
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'Stock movement history can never be updated or deleted'
    USING ERRCODE = '42501';
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_stock_movements ON public.stock_movements;
CREATE TRIGGER trg_protect_stock_movements
  BEFORE UPDATE OR DELETE ON public.stock_movements
  FOR EACH ROW
  EXECUTE FUNCTION public.protect_stock_movements();

REVOKE ALL ON FUNCTION public.audit_inventory_item_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.record_stock_movement(uuid, text, integer, text, text, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_stock_movement(uuid, text, integer, text, text, text)
  TO authenticated;
REVOKE ALL ON FUNCTION public.create_inventory_item(text, text, text, integer, integer, text, text, date)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_inventory_item(text, text, text, integer, integer, text, text, date)
  TO authenticated;
REVOKE ALL ON FUNCTION public.protect_stock_movements() FROM PUBLIC, anon, authenticated;

COMMENT ON TABLE public.inventory_items IS
  'Medical consumables tracked by the clinic admin. current_stock is changed only through record_stock_movement.';
COMMENT ON TABLE public.stock_movements IS
  'Immutable ledger of stock in/out/adjustment events; powers the consumption report.';


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00031','inventory_items', ARRAY[$mcare_sql$-- Inventory management for medical consumables (admin only).
-- The clinic operates with Dr. Bernice Paule (doctor) plus admin/receptionist
-- staff; inventory is an admin-only workspace per docs/DESIGN.md.
CREATE TABLE IF NOT EXISTS public.inventory_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 120),
  category text NOT NULL DEFAULT 'General' CHECK (length(btrim(category)) BETWEEN 1 AND 60),
  unit text NOT NULL DEFAULT 'piece' CHECK (length(btrim(unit)) BETWEEN 1 AND 30),
  current_stock integer NOT NULL DEFAULT 0 CHECK (current_stock >= 0),
  minimum_stock integer NOT NULL DEFAULT 5 CHECK (minimum_stock >= 0),
  location text CHECK (location IS NULL OR length(btrim(location)) <= 120),
  batch_number text CHECK (batch_number IS NULL OR length(btrim(batch_number)) <= 60),
  expiry_date date CHECK (expiry_date IS NULL OR expiry_date >= DATE '2000-01-01'),
  last_updated timestamptz NOT NULL DEFAULT now(),
  created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_inventory_items_category
  ON public.inventory_items(category);
CREATE INDEX IF NOT EXISTS idx_inventory_items_low_stock
  ON public.inventory_items(current_stock, minimum_stock);

ALTER TABLE public.inventory_items ENABLE ROW LEVEL SECURITY;

-- Admin-only access: inventory is an Administration/Operations workspace.
DROP POLICY IF EXISTS inventory_items_admin_all ON public.inventory_items;
CREATE POLICY inventory_items_admin_all
  ON public.inventory_items
  TO authenticated
  USING (public.is_admin())
  WITH CHECK (public.is_admin());

REVOKE ALL ON TABLE public.inventory_items FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.inventory_items TO authenticated;

-- Every stock movement is a ledger row; item.current_stock is derived from it.
CREATE TABLE IF NOT EXISTS public.stock_movements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  item_id uuid NOT NULL REFERENCES public.inventory_items(id) ON DELETE RESTRICT,
  movement_type text NOT NULL CHECK (movement_type IN ('in', 'out', 'adjustment')),
  quantity integer NOT NULL CHECK (quantity > 0),
  used_by text CHECK (used_by IS NULL OR length(btrim(used_by)) <= 120),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 300),
  notes text CHECK (notes IS NULL OR length(btrim(notes)) <= 500),
  stock_after integer NOT NULL CHECK (stock_after >= 0),
  created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_stock_movements_item_created
  ON public.stock_movements(item_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_stock_movements_created
  ON public.stock_movements(created_at DESC);

ALTER TABLE public.stock_movements ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS stock_movements_admin_all ON public.stock_movements;
CREATE POLICY stock_movements_admin_all
  ON public.stock_movements
  TO authenticated
  USING (public.is_admin());

REVOKE ALL ON TABLE public.stock_movements FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.stock_movements TO authenticated;

-- Audit trail on item edits, mirroring the transactions trigger pattern.
CREATE OR REPLACE FUNCTION public.audit_inventory_item_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.audit_logs (user_id, action, table_name, record_id, old_data, new_data)
  VALUES (
    auth.uid(),
    'UPDATE',
    'inventory_items',
    NEW.id,
    jsonb_build_object(
      'name', OLD.name,
      'category', OLD.category,
      'unit', OLD.unit,
      'current_stock', OLD.current_stock,
      'minimum_stock', OLD.minimum_stock,
      'location', OLD.location,
      'batch_number', OLD.batch_number,
      'expiry_date', OLD.expiry_date
    ),
    jsonb_build_object(
      'name', NEW.name,
      'category', NEW.category,
      'unit', NEW.unit,
      'current_stock', NEW.current_stock,
      'minimum_stock', NEW.minimum_stock,
      'location', NEW.location,
      'batch_number', NEW.batch_number,
      'expiry_date', NEW.expiry_date
    )
  );
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_inventory_item_change ON public.inventory_items;
CREATE TRIGGER trg_audit_inventory_item_change
  AFTER UPDATE OF name, category, unit, current_stock, minimum_stock, location, batch_number, expiry_date
  ON public.inventory_items
  FOR EACH ROW
  EXECUTE FUNCTION public.audit_inventory_item_change();

-- Single entry point for stock changes. Admin only. Updates the item,
-- writes a ledger row, and keeps stock_after for the consumption report.
CREATE OR REPLACE FUNCTION public.record_stock_movement(
  p_item_id uuid,
  p_movement_type text,
  p_quantity integer,
  p_reason text,
  p_used_by text DEFAULT NULL,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_item public.inventory_items%ROWTYPE;
  v_stock_after integer;
  v_movement_id uuid;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_used_by text := NULLIF(btrim(coalesce(p_used_by, '')), '');
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Clinic admin access is required to record a stock movement'
      USING ERRCODE = '42501';
  END IF;

  IF p_movement_type NOT IN ('in', 'out', 'adjustment') THEN
    RAISE EXCEPTION 'Movement type must be in, out, or adjustment'
      USING ERRCODE = '22023';
  END IF;
  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'Quantity must be greater than zero'
      USING ERRCODE = '22023';
  END IF;
  IF length(v_reason) = 0 OR length(v_reason) > 300 THEN
    RAISE EXCEPTION 'A reason is required, up to 300 characters'
      USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_item
  FROM public.inventory_items
  WHERE id = p_item_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Inventory item not found'
      USING ERRCODE = 'P0002';
  END IF;

  IF p_movement_type = 'in' THEN
    v_stock_after := v_item.current_stock + p_quantity;
  ELSIF p_movement_type = 'out' THEN
    IF v_item.current_stock < p_quantity THEN
      RAISE EXCEPTION 'Insufficient stock: % available, % requested', v_item.current_stock, p_quantity
        USING ERRCODE = '22023';
    END IF;
    v_stock_after := v_item.current_stock - p_quantity;
  ELSE -- adjustment replaces the counted stock
    v_stock_after := p_quantity;
  END IF;

  UPDATE public.inventory_items
  SET current_stock = v_stock_after,
      last_updated = now()
  WHERE id = p_item_id;

  INSERT INTO public.stock_movements (
    item_id, movement_type, quantity, used_by, reason, notes, stock_after, created_by
  ) VALUES (
    p_item_id, p_movement_type, p_quantity, v_used_by, v_reason,
    NULLIF(btrim(coalesce(p_notes, '')), ''), v_stock_after, auth.uid()
  )
  RETURNING id INTO v_movement_id;

  RETURN v_movement_id;
END;
$$;

-- Admin-only item creation. created_by comes from the signed-in caller, and
-- opening stock above zero is written as the first 'in' ledger row so every
-- stock level stays derivable from stock_movements.
CREATE OR REPLACE FUNCTION public.create_inventory_item(
  p_name text,
  p_category text DEFAULT 'General',
  p_unit text DEFAULT 'piece',
  p_current_stock integer DEFAULT 0,
  p_minimum_stock integer DEFAULT 5,
  p_location text DEFAULT NULL,
  p_batch_number text DEFAULT NULL,
  p_expiry_date date DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_name text := btrim(coalesce(p_name, ''));
  v_category text := btrim(coalesce(p_category, 'General'));
  v_unit text := btrim(coalesce(p_unit, 'piece'));
  v_location text := NULLIF(btrim(coalesce(p_location, '')), '');
  v_batch_number text := NULLIF(btrim(coalesce(p_batch_number, '')), '');
  v_item_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Clinic admin access is required to add an inventory item'
      USING ERRCODE = '42501';
  END IF;

  IF length(v_name) = 0 OR length(v_name) > 120 THEN
    RAISE EXCEPTION 'Enter an item name, up to 120 characters'
      USING ERRCODE = '22023';
  END IF;
  IF length(v_category) = 0 OR length(v_category) > 60 THEN
    RAISE EXCEPTION 'Enter a category, up to 60 characters'
      USING ERRCODE = '22023';
  END IF;
  IF length(v_unit) = 0 OR length(v_unit) > 30 THEN
    RAISE EXCEPTION 'Enter a unit, up to 30 characters'
      USING ERRCODE = '22023';
  END IF;
  IF p_current_stock IS NULL OR p_current_stock < 0 THEN
    RAISE EXCEPTION 'Current stock must be zero or greater'
      USING ERRCODE = '22023';
  END IF;
  IF p_minimum_stock IS NULL OR p_minimum_stock < 0 THEN
    RAISE EXCEPTION 'Minimum stock must be zero or greater'
      USING ERRCODE = '22023';
  END IF;
  IF v_location IS NOT NULL AND length(v_location) > 120 THEN
    RAISE EXCEPTION 'Location is limited to 120 characters'
      USING ERRCODE = '22023';
  END IF;
  IF v_batch_number IS NOT NULL AND length(v_batch_number) > 60 THEN
    RAISE EXCEPTION 'Batch number is limited to 60 characters'
      USING ERRCODE = '22023';
  END IF;
  IF p_expiry_date IS NOT NULL AND p_expiry_date < DATE '2000-01-01' THEN
    RAISE EXCEPTION 'Expiry date is outside the supported range'
      USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.inventory_items (
    name, category, unit, current_stock, minimum_stock,
    location, batch_number, expiry_date, created_by
  ) VALUES (
    v_name, v_category, v_unit, p_current_stock, p_minimum_stock,
    v_location, v_batch_number, p_expiry_date, auth.uid()
  )
  RETURNING id INTO v_item_id;

  IF p_current_stock > 0 THEN
    INSERT INTO public.stock_movements (
      item_id, movement_type, quantity, reason, stock_after, created_by
    ) VALUES (
      v_item_id, 'in', p_current_stock, 'Initial stock on record', p_current_stock, auth.uid()
    );
  END IF;

  RETURN v_item_id;
END;
$$;

-- Movement history is an append-only ledger: this trigger blocks UPDATE and
-- DELETE for every caller except backend maintenance under the service key
-- (auth.role() = 'service_role'), which automated tests use for cleanup.
CREATE OR REPLACE FUNCTION public.protect_stock_movements()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF auth.role() = 'service_role' THEN
    IF TG_OP = 'DELETE' THEN
      RETURN OLD;
    END IF;
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'Stock movement history can never be updated or deleted'
    USING ERRCODE = '42501';
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_stock_movements ON public.stock_movements;
CREATE TRIGGER trg_protect_stock_movements
  BEFORE UPDATE OR DELETE ON public.stock_movements
  FOR EACH ROW
  EXECUTE FUNCTION public.protect_stock_movements();

REVOKE ALL ON FUNCTION public.audit_inventory_item_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.record_stock_movement(uuid, text, integer, text, text, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_stock_movement(uuid, text, integer, text, text, text)
  TO authenticated;
REVOKE ALL ON FUNCTION public.create_inventory_item(text, text, text, integer, integer, text, text, date)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_inventory_item(text, text, text, integer, integer, text, text, date)
  TO authenticated;
REVOKE ALL ON FUNCTION public.protect_stock_movements() FROM PUBLIC, anon, authenticated;

COMMENT ON TABLE public.inventory_items IS
  'Medical consumables tracked by the clinic admin. current_stock is changed only through record_stock_movement.';
COMMENT ON TABLE public.stock_movements IS
  'Immutable ledger of stock in/out/adjustment events; powers the consumption report.';
$mcare_sql$]);

-- === 00032_walk_in_visit_report ===
-- 00032: Walk-in visit reporting from mobile app
-- Allows patients to self-report walk-in visits; saved as pending for staff verification.
-- The SECURITY DEFINER function bypasses RLS (is_staff() check) so unauthenticated
-- walk-in reporting works; staff later review and approve via existing workflow.

-- Add is_walk_in column to appointments table
ALTER TABLE public.appointments ADD COLUMN IF NOT EXISTS is_walk_in boolean NOT NULL DEFAULT false;

-- Create the report_walk_in_visit SECURITY DEFINER function
-- Patients call this from mobile; it inserts a pending appointment for staff review.
DROP FUNCTION IF EXISTS public.report_walk_in_visit(
  p_patient_id uuid,
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_end_time timestamptz,
  p_notes text
);
CREATE OR REPLACE FUNCTION public.report_walk_in_visit(
  p_patient_id uuid,
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_end_time timestamptz,
  p_notes text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_appointment_id uuid;
BEGIN
  -- Insert as pending walk-in appointment; status stays pending for staff review
  INSERT INTO public.appointments (
    patient_id,
    doctor_id,
    service_id,
    start_time,
    end_time,
    status,
    notes,
    is_walk_in
  ) VALUES (
    p_patient_id,
    p_doctor_id,
    p_service_id,
    p_start_time,
    p_end_time,
    'pending',
    p_notes,
    true
  )
  RETURNING id INTO v_appointment_id;

  -- Record audit log entry
  INSERT INTO public.audit_logs (user_id, action, table_name, record_id, old_data, new_data)
  VALUES (
    auth.uid(),
    'WALK_IN_REPORT',
    'appointments',
    v_appointment_id,
    NULL,
    jsonb_build_object(
      'patient_id', p_patient_id,
      'doctor_id', p_doctor_id,
      'service_id', p_service_id,
      'start_time', p_start_time,
      'end_time', p_end_time,
      'notes', p_notes
    )
  );

  RETURN v_appointment_id;
END;
$$;

-- Grant execute to authenticated users (patients can call it)
REVOKE ALL ON FUNCTION public.report_walk_in_visit(uuid, uuid, uuid, timestamptz, timestamptz, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.report_walk_in_visit(uuid, uuid, uuid, timestamptz, timestamptz, text)
  TO authenticated;

-- Update the appointments_insert_policy: we keep the staff-only insert for direct inserts,
-- but walk-in reports go through the SECURITY DEFINER function above, so the policy
-- still blocks patient direct inserts (which is the desired security posture).
COMMENT ON COLUMN public.appointments.is_walk_in IS 'True if this appointment was self-reported as a walk-in visit by the patient; staff review and approve/reschedule as needed.';

INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00032','walk_in_visit_report', ARRAY[$mcare_sql$-- 00032: Walk-in visit reporting from mobile app
-- Allows patients to self-report walk-in visits; saved as pending for staff verification.
-- The SECURITY DEFINER function bypasses RLS (is_staff() check) so unauthenticated
-- walk-in reporting works; staff later review and approve via existing workflow.

-- Add is_walk_in column to appointments table
ALTER TABLE public.appointments ADD COLUMN IF NOT EXISTS is_walk_in boolean NOT NULL DEFAULT false;

-- Create the report_walk_in_visit SECURITY DEFINER function
-- Patients call this from mobile; it inserts a pending appointment for staff review.
DROP FUNCTION IF EXISTS public.report_walk_in_visit(
  p_patient_id uuid,
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_end_time timestamptz,
  p_notes text
);
CREATE OR REPLACE FUNCTION public.report_walk_in_visit(
  p_patient_id uuid,
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_end_time timestamptz,
  p_notes text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_appointment_id uuid;
BEGIN
  -- Insert as pending walk-in appointment; status stays pending for staff review
  INSERT INTO public.appointments (
    patient_id,
    doctor_id,
    service_id,
    start_time,
    end_time,
    status,
    notes,
    is_walk_in
  ) VALUES (
    p_patient_id,
    p_doctor_id,
    p_service_id,
    p_start_time,
    p_end_time,
    'pending',
    p_notes,
    true
  )
  RETURNING id INTO v_appointment_id;

  -- Record audit log entry
  INSERT INTO public.audit_logs (user_id, action, table_name, record_id, old_data, new_data)
  VALUES (
    auth.uid(),
    'WALK_IN_REPORT',
    'appointments',
    v_appointment_id,
    NULL,
    jsonb_build_object(
      'patient_id', p_patient_id,
      'doctor_id', p_doctor_id,
      'service_id', p_service_id,
      'start_time', p_start_time,
      'end_time', p_end_time,
      'notes', p_notes
    )
  );

  RETURN v_appointment_id;
END;
$$;

-- Grant execute to authenticated users (patients can call it)
REVOKE ALL ON FUNCTION public.report_walk_in_visit(uuid, uuid, uuid, timestamptz, timestamptz, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.report_walk_in_visit(uuid, uuid, uuid, timestamptz, timestamptz, text)
  TO authenticated;

-- Update the appointments_insert_policy: we keep the staff-only insert for direct inserts,
-- but walk-in reports go through the SECURITY DEFINER function above, so the policy
-- still blocks patient direct inserts (which is the desired security posture).
COMMENT ON COLUMN public.appointments.is_walk_in IS 'True if this appointment was self-reported as a walk-in visit by the patient; staff review and approve/reschedule as needed.';$mcare_sql$]);

-- === 00033_update_book_appointment_walkin ===
-- 00033: Update book_appointment to support is_walk_in flag
-- The double-booking GiST exclusion constraint applies automatically to all inserts.
-- This function remains SECURITY DEFINER; staff can call it with is_walk_in=true
-- for registered walk-in patients. The RLS policy (is_staff()) is bypassed by
-- SECURITY DEFINER, but the GiST constraint still protects against double-booking.

DROP FUNCTION IF EXISTS public.book_appointment(
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_notes text
);
CREATE OR REPLACE FUNCTION public.book_appointment(
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_notes text DEFAULT NULL,
  p_is_walk_in boolean DEFAULT false
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_patient_id uuid;
  v_duration integer;
  v_end_time timestamptz;
  v_appointment_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  v_patient_id := current_patient_id();
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'Patient access is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  SELECT s.duration_minutes INTO v_duration
  FROM public.services s
  WHERE s.id = p_service_id AND s.is_active = true;
  IF v_duration IS NULL OR v_duration < 1 THEN
    RAISE EXCEPTION 'The selected service is unavailable'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.doctors d WHERE d.id = p_doctor_id) THEN
    RAISE EXCEPTION 'The selected doctor is unavailable'
      USING ERRCODE = '22023';
  END IF;

  v_end_time := p_start_time + make_interval(mins => v_duration);

  IF NOT EXISTS (
    SELECT 1
    FROM public.get_available_slots(
      p_doctor_id,
      (p_start_time AT TIME ZONE 'Asia/Manila')::date,
      v_duration,
      'Asia/Manila'
    ) AS slot
    WHERE slot.slot_start = p_start_time
      AND slot.slot_end = v_end_time
  ) THEN
    RAISE EXCEPTION 'That appointment time is unavailable; choose another slot'
      USING ERRCODE = 'P0001';
  END IF;

  -- Double-booking guard: the GiST exclusion constraint (no_doctor_double_booking)
  -- is enforced by PostgreSQL on every INSERT, regardless of is_walk_in.
  -- It triggers exclusion_violation which we catch below.

  INSERT INTO public.appointments (
    patient_id, doctor_id, service_id, start_time, end_time, status, notes, is_walk_in
  ) VALUES (
    v_patient_id, p_doctor_id, p_service_id, p_start_time, v_end_time,
    'pending', NULLIF(btrim(p_notes), ''),
    p_is_walk_in
  )
  RETURNING id INTO v_appointment_id;

  RETURN v_appointment_id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time was just taken; choose another slot'
    USING ERRCODE = '23P01';
END;
$$;

-- Permissions: authenticated users (including staff) can execute
REVOKE ALL ON FUNCTION public.book_appointment(uuid, uuid, timestamptz, text, boolean)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.book_appointment(uuid, uuid, timestamptz, text, boolean)
  TO authenticated;

INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00033','update_book_appointment_walkin', ARRAY[$mcare_sql$-- 00033: Update book_appointment to support is_walk_in flag
-- The double-booking GiST exclusion constraint applies automatically to all inserts.
-- This function remains SECURITY DEFINER; staff can call it with is_walk_in=true
-- for registered walk-in patients. The RLS policy (is_staff()) is bypassed by
-- SECURITY DEFINER, but the GiST constraint still protects against double-booking.

DROP FUNCTION IF EXISTS public.book_appointment(
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_notes text
);
CREATE OR REPLACE FUNCTION public.book_appointment(
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_notes text DEFAULT NULL,
  p_is_walk_in boolean DEFAULT false
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_patient_id uuid;
  v_duration integer;
  v_end_time timestamptz;
  v_appointment_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  v_patient_id := current_patient_id();
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'Patient access is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  SELECT s.duration_minutes INTO v_duration
  FROM public.services s
  WHERE s.id = p_service_id AND s.is_active = true;
  IF v_duration IS NULL OR v_duration < 1 THEN
    RAISE EXCEPTION 'The selected service is unavailable'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.doctors d WHERE d.id = p_doctor_id) THEN
    RAISE EXCEPTION 'The selected doctor is unavailable'
      USING ERRCODE = '22023';
  END IF;

  v_end_time := p_start_time + make_interval(mins => v_duration);

  IF NOT EXISTS (
    SELECT 1
    FROM public.get_available_slots(
      p_doctor_id,
      (p_start_time AT TIME ZONE 'Asia/Manila')::date,
      v_duration,
      'Asia/Manila'
    ) AS slot
    WHERE slot.slot_start = p_start_time
      AND slot.slot_end = v_end_time
  ) THEN
    RAISE EXCEPTION 'That appointment time is unavailable; choose another slot'
      USING ERRCODE = 'P0001';
  END IF;

  -- Double-booking guard: the GiST exclusion constraint (no_doctor_double_booking)
  -- is enforced by PostgreSQL on every INSERT, regardless of is_walk_in.
  -- It triggers exclusion_violation which we catch below.

  INSERT INTO public.appointments (
    patient_id, doctor_id, service_id, start_time, end_time, status, notes, is_walk_in
  ) VALUES (
    v_patient_id, p_doctor_id, p_service_id, p_start_time, v_end_time,
    'pending', NULLIF(btrim(p_notes), ''),
    p_is_walk_in
  )
  RETURNING id INTO v_appointment_id;

  RETURN v_appointment_id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time was just taken; choose another slot'
    USING ERRCODE = '23P01';
END;
$$;

-- Permissions: authenticated users (including staff) can execute
REVOKE ALL ON FUNCTION public.book_appointment(uuid, uuid, timestamptz, text, boolean)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.book_appointment(uuid, uuid, timestamptz, text, boolean)
  TO authenticated;$mcare_sql$]);

-- === 00034_demographics_age_groups ===
-- 00034: Demographics age groups from profiles.date_of_birth
-- Computes age brackets for the analytics dashboard bar chart.
-- Admin only; the function is SECURITY INVOKER and called from a
-- protected RPC that the frontend gate validates.

-- Create or replace the public get_patient_age_group function
DROP FUNCTION IF EXISTS public.get_patient_age_group(p_date_of_birth date);
CREATE OR REPLACE FUNCTION public.get_patient_age_group(p_date_of_birth date)
RETURNS text
LANGUAGE sql
IMMUTABLE
STRICT
AS $$
  SELECT CASE
    WHEN p_date_of_birth IS NULL THEN 'Unknown'
    WHEN extract(year from age(p_date_of_birth)) < 18 THEN 'Under 18'
    WHEN extract(year from age(p_date_of_birth)) BETWEEN 18 AND 24 THEN '18 to 24'
    WHEN extract(year from age(p_date_of_birth)) BETWEEN 25 AND 34 THEN '25 to 34'
    WHEN extract(year from age(p_date_of_birth)) BETWEEN 35 AND 44 THEN '35 to 44'
    ELSE '45 or older'
  END;
$$;

-- Grant execute to authenticated users (the frontend RPC gate controls who can call it)
REVOKE ALL ON FUNCTION public.get_patient_age_group(date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_patient_age_group(date) TO authenticated;

-- Add a view that aggregates patients by age group for the demographics chart.
-- This view is intentionally simple; the admin RPC gate filters access.
DROP VIEW IF EXISTS public.patients_by_age_group;
CREATE VIEW public.patients_by_age_group AS
SELECT
  get_patient_age_group(p.date_of_birth) AS age_group,
  count(*) AS patient_count
FROM public.profiles p
WHERE p.date_of_birth IS NOT NULL
GROUP BY get_patient_age_group(p.date_of_birth)
ORDER BY
  CASE get_patient_age_group(p.date_of_birth)
    WHEN 'Under 18' THEN 1
    WHEN '18 to 24' THEN 2
    WHEN '25 to 34' THEN 3
    WHEN '35 to 44' THEN 4
    WHEN '45 or older' THEN 5
    ELSE 6
  END;

INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00034','demographics_age_groups', ARRAY[$mcare_sql$-- 00034: Demographics age groups from profiles.date_of_birth
-- Computes age brackets for the analytics dashboard bar chart.
-- Admin only; the function is SECURITY INVOKER and called from a
-- protected RPC that the frontend gate validates.

-- Create or replace the public get_patient_age_group function
DROP FUNCTION IF EXISTS public.get_patient_age_group(p_date_of_birth date);
CREATE OR REPLACE FUNCTION public.get_patient_age_group(p_date_of_birth date)
RETURNS text
LANGUAGE sql
IMMUTABLE
STRICT
AS $$
  SELECT CASE
    WHEN p_date_of_birth IS NULL THEN 'Unknown'
    WHEN extract(year from age(p_date_of_birth)) < 18 THEN 'Under 18'
    WHEN extract(year from age(p_date_of_birth)) BETWEEN 18 AND 24 THEN '18 to 24'
    WHEN extract(year from age(p_date_of_birth)) BETWEEN 25 AND 34 THEN '25 to 34'
    WHEN extract(year from age(p_date_of_birth)) BETWEEN 35 AND 44 THEN '35 to 44'
    ELSE '45 or older'
  END;
$$;

-- Grant execute to authenticated users (the frontend RPC gate controls who can call it)
REVOKE ALL ON FUNCTION public.get_patient_age_group(date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_patient_age_group(date) TO authenticated;

-- Add a view that aggregates patients by age group for the demographics chart.
-- This view is intentionally simple; the admin RPC gate filters access.
DROP VIEW IF EXISTS public.patients_by_age_group;
CREATE VIEW public.patients_by_age_group AS
SELECT
  get_patient_age_group(p.date_of_birth) AS age_group,
  count(*) AS patient_count
FROM public.profiles p
WHERE p.date_of_birth IS NOT NULL
GROUP BY get_patient_age_group(p.date_of_birth)
ORDER BY
  CASE get_patient_age_group(p.date_of_birth)
    WHEN 'Under 18' THEN 1
    WHEN '18 to 24' THEN 2
    WHEN '25 to 34' THEN 3
    WHEN '35 to 44' THEN 4
    WHEN '45 or older' THEN 5
    ELSE 6
  END;$mcare_sql$]);

-- === 00035_payment_analytics ===
-- 00035: Payment analytics from transactions table
-- Provides SQL functions/views for the three payment charts on the analytics dashboard:
--   1. Revenue by service (excluding voided transactions)
--   2. Void rate over time (voided vs total per month)
--   3. Monthly totals (excluding voided)
-- Admin only; the views/functions are called from protected RPCs.

-- Create or replace the public get_transaction_revenue_by_service function
-- Returns total revenue per service, excluding voided transactions (where voided_at IS NOT NULL)
DROP FUNCTION IF EXISTS public.get_transaction_revenue_by_service();
CREATE OR REPLACE FUNCTION public.get_transaction_revenue_by_service()
RETURNS TABLE (
  service_name text,
  revenue numeric(14, 2)
)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
SELECT
  COALESCE(s.name, 'General') AS service_name,
  COALESCE(SUM(t.amount), 0) AS revenue
FROM public.transactions t
LEFT JOIN public.appointments a ON t.appointment_id = a.id
LEFT JOIN public.services s ON a.service_id = s.id
WHERE t.voided_at IS NULL  -- exclude voided transactions
GROUP BY s.name
ORDER BY revenue DESC;
$$;

-- Grant execute to authenticated users (the frontend RPC gate controls who can call it)
REVOKE ALL ON FUNCTION public.get_transaction_revenue_by_service() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_transaction_revenue_by_service() TO authenticated;

-- Create or replace the public get_transaction_void_rate_over_time function
-- Returns monthly void rate: (voided_count / total_count) for each month
DROP FUNCTION IF EXISTS public.get_transaction_void_rate_over_time();
CREATE OR REPLACE FUNCTION public.get_transaction_void_rate_over_time()
RETURNS TABLE (
  month_key text,
  total_transactions integer,
  voided_transactions integer,
  void_rate numeric(5, 2)
)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
SELECT
  to_char(t.created_at AT TIME ZONE 'Asia/Manila', 'YYYY-MM') AS month_key,
  COUNT(t.id) AS total_transactions,
  COUNT(t.id) FILTER (WHERE t.voided_at IS NOT NULL) AS voided_transactions,
  -- Compute void rate as a percentage; return 0 if no transactions in the month
  CASE WHEN COUNT(t.id) > 0
    THEN ROUND(100.0 * COUNT(t.id) FILTER (WHERE t.voided_at IS NOT NULL) / COUNT(t.id), 2)
    ELSE 0::numeric(5, 2) END AS void_rate
FROM public.transactions t
GROUP BY to_char(t.created_at AT TIME ZONE 'Asia/Manila', 'YYYY-MM')
ORDER BY month_key DESC;
$$;

-- Grant execute to authenticated users
REVOKE ALL ON FUNCTION public.get_transaction_void_rate_over_time() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_transaction_void_rate_over_time() TO authenticated;

-- Create or replace the public get_transaction_monthly_totals function
-- Returns monthly total revenue (excluding voided) for the last 12 months
DROP FUNCTION IF EXISTS public.get_transaction_monthly_totals();
CREATE OR REPLACE FUNCTION public.get_transaction_monthly_totals()
RETURNS TABLE (
  month_key text,
  month_label text,
  total_revenue numeric(14, 2)
)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
SELECT
  to_char(t.created_at AT TIME ZONE 'Asia/Manila', 'YYYY-MM') AS month_key,
  to_char(t.created_at AT TIME ZONE 'Asia/Manila', 'YYYY-MM') AS month_label,
  COALESCE(SUM(t.amount), 0) AS total_revenue
FROM public.transactions t
WHERE t.voided_at IS NULL  -- exclude voided transactions
GROUP BY to_char(t.created_at AT TIME ZONE 'Asia/Manila', 'YYYY-MM')
ORDER BY month_key DESC
LIMIT 12;
$$;

-- Grant execute to authenticated users
REVOKE ALL ON FUNCTION public.get_transaction_monthly_totals() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_transaction_monthly_totals() TO authenticated;

-- Add a view for revenue by service for simpler querying
DROP VIEW IF EXISTS public.revenue_by_service_view;
CREATE VIEW public.revenue_by_service_view WITH (security_invoker = true) AS
SELECT
  COALESCE(s.name, 'General') AS service_name,
  COALESCE(SUM(t.amount), 0) AS revenue
FROM public.transactions t
LEFT JOIN public.appointments a ON t.appointment_id = a.id
LEFT JOIN public.services s ON a.service_id = s.id
WHERE t.voided_at IS NULL
GROUP BY s.name
ORDER BY revenue DESC;

-- The view inherits transaction RLS; unauthenticated clients must not read it.
REVOKE ALL ON public.revenue_by_service_view FROM PUBLIC, anon;
GRANT SELECT ON public.revenue_by_service_view TO authenticated;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00035','payment_analytics', ARRAY[$mcare_sql$-- 00035: Payment analytics from transactions table
-- Provides SQL functions/views for the three payment charts on the analytics dashboard:
--   1. Revenue by service (excluding voided transactions)
--   2. Void rate over time (voided vs total per month)
--   3. Monthly totals (excluding voided)
-- Admin only; the views/functions are called from protected RPCs.

-- Create or replace the public get_transaction_revenue_by_service function
-- Returns total revenue per service, excluding voided transactions (where voided_at IS NOT NULL)
DROP FUNCTION IF EXISTS public.get_transaction_revenue_by_service();
CREATE OR REPLACE FUNCTION public.get_transaction_revenue_by_service()
RETURNS TABLE (
  service_name text,
  revenue numeric(14, 2)
)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
SELECT
  COALESCE(s.name, 'General') AS service_name,
  COALESCE(SUM(t.amount), 0) AS revenue
FROM public.transactions t
LEFT JOIN public.appointments a ON t.appointment_id = a.id
LEFT JOIN public.services s ON a.service_id = s.id
WHERE t.voided_at IS NULL  -- exclude voided transactions
GROUP BY s.name
ORDER BY revenue DESC;
$$;

-- Grant execute to authenticated users (the frontend RPC gate controls who can call it)
REVOKE ALL ON FUNCTION public.get_transaction_revenue_by_service() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_transaction_revenue_by_service() TO authenticated;

-- Create or replace the public get_transaction_void_rate_over_time function
-- Returns monthly void rate: (voided_count / total_count) for each month
DROP FUNCTION IF EXISTS public.get_transaction_void_rate_over_time();
CREATE OR REPLACE FUNCTION public.get_transaction_void_rate_over_time()
RETURNS TABLE (
  month_key text,
  total_transactions integer,
  voided_transactions integer,
  void_rate numeric(5, 2)
)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
SELECT
  to_char(t.created_at AT TIME ZONE 'Asia/Manila', 'YYYY-MM') AS month_key,
  COUNT(t.id) AS total_transactions,
  COUNT(t.id) FILTER (WHERE t.voided_at IS NOT NULL) AS voided_transactions,
  -- Compute void rate as a percentage; return 0 if no transactions in the month
  CASE WHEN COUNT(t.id) > 0
    THEN ROUND(100.0 * COUNT(t.id) FILTER (WHERE t.voided_at IS NOT NULL) / COUNT(t.id), 2)
    ELSE 0::numeric(5, 2) END AS void_rate
FROM public.transactions t
GROUP BY to_char(t.created_at AT TIME ZONE 'Asia/Manila', 'YYYY-MM')
ORDER BY month_key DESC;
$$;

-- Grant execute to authenticated users
REVOKE ALL ON FUNCTION public.get_transaction_void_rate_over_time() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_transaction_void_rate_over_time() TO authenticated;

-- Create or replace the public get_transaction_monthly_totals function
-- Returns monthly total revenue (excluding voided) for the last 12 months
DROP FUNCTION IF EXISTS public.get_transaction_monthly_totals();
CREATE OR REPLACE FUNCTION public.get_transaction_monthly_totals()
RETURNS TABLE (
  month_key text,
  month_label text,
  total_revenue numeric(14, 2)
)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
SELECT
  to_char(t.created_at AT TIME ZONE 'Asia/Manila', 'YYYY-MM') AS month_key,
  to_char(t.created_at AT TIME ZONE 'Asia/Manila', 'YYYY-MM') AS month_label,
  COALESCE(SUM(t.amount), 0) AS total_revenue
FROM public.transactions t
WHERE t.voided_at IS NULL  -- exclude voided transactions
GROUP BY to_char(t.created_at AT TIME ZONE 'Asia/Manila', 'YYYY-MM')
ORDER BY month_key DESC
LIMIT 12;
$$;

-- Grant execute to authenticated users
REVOKE ALL ON FUNCTION public.get_transaction_monthly_totals() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_transaction_monthly_totals() TO authenticated;

-- Add a view for revenue by service for simpler querying
DROP VIEW IF EXISTS public.revenue_by_service_view;
CREATE VIEW public.revenue_by_service_view WITH (security_invoker = true) AS
SELECT
  COALESCE(s.name, 'General') AS service_name,
  COALESCE(SUM(t.amount), 0) AS revenue
FROM public.transactions t
LEFT JOIN public.appointments a ON t.appointment_id = a.id
LEFT JOIN public.services s ON a.service_id = s.id
WHERE t.voided_at IS NULL
GROUP BY s.name
ORDER BY revenue DESC;

-- The view inherits transaction RLS; unauthenticated clients must not read it.
REVOKE ALL ON public.revenue_by_service_view FROM PUBLIC, anon;
GRANT SELECT ON public.revenue_by_service_view TO authenticated;
$mcare_sql$]);

-- === 00036_walk_in_ownership ===
DROP FUNCTION IF EXISTS public.report_walk_in_visit(uuid, uuid, uuid, timestamptz, timestamptz, text);

CREATE OR REPLACE FUNCTION public.report_walk_in_visit(
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_end_time timestamptz,
  p_notes text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_appointment_id uuid;
  v_patient_id uuid := public.current_patient_id();
BEGIN
  IF NOT public.is_patient() OR v_patient_id IS NULL THEN
    RAISE EXCEPTION 'Patient access is required' USING ERRCODE = '42501';
  END IF;
  -- Insert as pending walk-in appointment; status stays pending for staff review
  INSERT INTO public.appointments (
    patient_id,
    doctor_id,
    service_id,
    start_time,
    end_time,
    status,
    notes,
    is_walk_in
  ) VALUES (
    v_patient_id,
    p_doctor_id,
    p_service_id,
    p_start_time,
    p_end_time,
    'pending',
    p_notes,
    true
  )
  RETURNING id INTO v_appointment_id;

  -- Record audit log entry
  INSERT INTO public.audit_logs (user_id, action, table_name, record_id, old_data, new_data)
  VALUES (
    auth.uid(),
    'WALK_IN_REPORT',
    'appointments',
    v_appointment_id,
    NULL,
    jsonb_build_object(
      'patient_id', v_patient_id,
      'doctor_id', p_doctor_id,
      'service_id', p_service_id,
      'start_time', p_start_time,
      'end_time', p_end_time,
      'notes', p_notes
    )
  );

  RETURN v_appointment_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_book_walk_in(
  p_patient_id uuid,
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_duration integer;
  v_end_time timestamptz;
  v_appointment_id uuid;
BEGIN
  IF NOT public.is_staff() THEN
    RAISE EXCEPTION 'Staff access is required' USING ERRCODE = '42501';
  END IF;

  SELECT s.duration_minutes INTO v_duration
  FROM public.services s
  WHERE s.id = p_service_id AND s.is_active = true;
  IF v_duration IS NULL OR v_duration < 1 THEN
    RAISE EXCEPTION 'The selected service is unavailable'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.doctors d WHERE d.id = p_doctor_id) THEN
    RAISE EXCEPTION 'The selected doctor is unavailable'
      USING ERRCODE = '22023';
  END IF;

  v_end_time := p_start_time + make_interval(mins => v_duration);

  IF NOT EXISTS (
    SELECT 1
    FROM public.get_available_slots(
      p_doctor_id,
      (p_start_time AT TIME ZONE 'Asia/Manila')::date,
      v_duration,
      'Asia/Manila'
    ) AS slot
    WHERE slot.slot_start = p_start_time
      AND slot.slot_end = v_end_time
  ) THEN
    RAISE EXCEPTION 'That appointment time is unavailable; choose another slot'
      USING ERRCODE = 'P0001';
  END IF;

  -- Double-booking guard: the GiST exclusion constraint (no_doctor_double_booking)
  -- is enforced by PostgreSQL on every INSERT, regardless of is_walk_in.
  -- It triggers exclusion_violation which we catch below.

  INSERT INTO public.appointments (
    patient_id, doctor_id, service_id, start_time, end_time, status, notes, is_walk_in
  ) VALUES (
    p_patient_id, p_doctor_id, p_service_id, p_start_time, v_end_time,
    'pending', NULLIF(btrim(p_notes), ''),
    true
  )
  RETURNING id INTO v_appointment_id;

  RETURN v_appointment_id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time was just taken; choose another slot'
    USING ERRCODE = '23P01';
END;
$$;

-- Permissions: authenticated users (including staff) can execute
REVOKE ALL ON FUNCTION public.report_walk_in_visit(uuid, uuid, timestamptz, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.report_walk_in_visit(uuid, uuid, timestamptz, timestamptz, text) TO authenticated;
REVOKE ALL ON FUNCTION public.staff_book_walk_in(uuid, uuid, uuid, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_book_walk_in(uuid, uuid, uuid, timestamptz, text) TO authenticated;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00036','walk_in_ownership', ARRAY[$mcare_sql$DROP FUNCTION IF EXISTS public.report_walk_in_visit(uuid, uuid, uuid, timestamptz, timestamptz, text);

CREATE OR REPLACE FUNCTION public.report_walk_in_visit(
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_end_time timestamptz,
  p_notes text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_appointment_id uuid;
  v_patient_id uuid := public.current_patient_id();
BEGIN
  IF NOT public.is_patient() OR v_patient_id IS NULL THEN
    RAISE EXCEPTION 'Patient access is required' USING ERRCODE = '42501';
  END IF;
  -- Insert as pending walk-in appointment; status stays pending for staff review
  INSERT INTO public.appointments (
    patient_id,
    doctor_id,
    service_id,
    start_time,
    end_time,
    status,
    notes,
    is_walk_in
  ) VALUES (
    v_patient_id,
    p_doctor_id,
    p_service_id,
    p_start_time,
    p_end_time,
    'pending',
    p_notes,
    true
  )
  RETURNING id INTO v_appointment_id;

  -- Record audit log entry
  INSERT INTO public.audit_logs (user_id, action, table_name, record_id, old_data, new_data)
  VALUES (
    auth.uid(),
    'WALK_IN_REPORT',
    'appointments',
    v_appointment_id,
    NULL,
    jsonb_build_object(
      'patient_id', v_patient_id,
      'doctor_id', p_doctor_id,
      'service_id', p_service_id,
      'start_time', p_start_time,
      'end_time', p_end_time,
      'notes', p_notes
    )
  );

  RETURN v_appointment_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_book_walk_in(
  p_patient_id uuid,
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_duration integer;
  v_end_time timestamptz;
  v_appointment_id uuid;
BEGIN
  IF NOT public.is_staff() THEN
    RAISE EXCEPTION 'Staff access is required' USING ERRCODE = '42501';
  END IF;

  SELECT s.duration_minutes INTO v_duration
  FROM public.services s
  WHERE s.id = p_service_id AND s.is_active = true;
  IF v_duration IS NULL OR v_duration < 1 THEN
    RAISE EXCEPTION 'The selected service is unavailable'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.doctors d WHERE d.id = p_doctor_id) THEN
    RAISE EXCEPTION 'The selected doctor is unavailable'
      USING ERRCODE = '22023';
  END IF;

  v_end_time := p_start_time + make_interval(mins => v_duration);

  IF NOT EXISTS (
    SELECT 1
    FROM public.get_available_slots(
      p_doctor_id,
      (p_start_time AT TIME ZONE 'Asia/Manila')::date,
      v_duration,
      'Asia/Manila'
    ) AS slot
    WHERE slot.slot_start = p_start_time
      AND slot.slot_end = v_end_time
  ) THEN
    RAISE EXCEPTION 'That appointment time is unavailable; choose another slot'
      USING ERRCODE = 'P0001';
  END IF;

  -- Double-booking guard: the GiST exclusion constraint (no_doctor_double_booking)
  -- is enforced by PostgreSQL on every INSERT, regardless of is_walk_in.
  -- It triggers exclusion_violation which we catch below.

  INSERT INTO public.appointments (
    patient_id, doctor_id, service_id, start_time, end_time, status, notes, is_walk_in
  ) VALUES (
    p_patient_id, p_doctor_id, p_service_id, p_start_time, v_end_time,
    'pending', NULLIF(btrim(p_notes), ''),
    true
  )
  RETURNING id INTO v_appointment_id;

  RETURN v_appointment_id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time was just taken; choose another slot'
    USING ERRCODE = '23P01';
END;
$$;

-- Permissions: authenticated users (including staff) can execute
REVOKE ALL ON FUNCTION public.report_walk_in_visit(uuid, uuid, timestamptz, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.report_walk_in_visit(uuid, uuid, timestamptz, timestamptz, text) TO authenticated;
REVOKE ALL ON FUNCTION public.staff_book_walk_in(uuid, uuid, uuid, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_book_walk_in(uuid, uuid, uuid, timestamptz, text) TO authenticated;
$mcare_sql$]);

-- === 00037_inventory_consumption ===
CREATE OR REPLACE FUNCTION public.inventory_consumption(p_start date, p_end date)
RETURNS TABLE (item_id uuid, name text, category text, unit text, total_used bigint, days integer)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = public
AS $$
  SELECT i.id, i.name, i.category, i.unit, sum(m.quantity), p_end - p_start + 1
  FROM public.stock_movements m
  JOIN public.inventory_items i ON i.id = m.item_id
  WHERE m.movement_type = 'out'
    AND m.created_at >= (p_start::timestamp AT TIME ZONE 'Asia/Manila')
    AND m.created_at < ((p_end + 1)::timestamp AT TIME ZONE 'Asia/Manila')
  GROUP BY i.id
  ORDER BY sum(m.quantity) DESC, i.name, i.id;
$$;
REVOKE ALL ON FUNCTION public.inventory_consumption(date,date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.inventory_consumption(date,date) TO authenticated;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00037','inventory_consumption', ARRAY[$mcare_sql$CREATE OR REPLACE FUNCTION public.inventory_consumption(p_start date, p_end date)
RETURNS TABLE (item_id uuid, name text, category text, unit text, total_used bigint, days integer)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = public
AS $$
  SELECT i.id, i.name, i.category, i.unit, sum(m.quantity), p_end - p_start + 1
  FROM public.stock_movements m
  JOIN public.inventory_items i ON i.id = m.item_id
  WHERE m.movement_type = 'out'
    AND m.created_at >= (p_start::timestamp AT TIME ZONE 'Asia/Manila')
    AND m.created_at < ((p_end + 1)::timestamp AT TIME ZONE 'Asia/Manila')
  GROUP BY i.id
  ORDER BY sum(m.quantity) DESC, i.name, i.id;
$$;
REVOKE ALL ON FUNCTION public.inventory_consumption(date,date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.inventory_consumption(date,date) TO authenticated;
$mcare_sql$]);

-- === 00038_patient_age_groups ===
CREATE OR REPLACE VIEW public.patients_by_age_group WITH (security_invoker = true) AS
SELECT coalesce(public.get_patient_age_group(p.date_of_birth), 'Unknown') AS age_group,
       count(*) AS patient_count
FROM public.patients patient
JOIN public.profiles p ON p.id = patient.profile_id
WHERE p.role = 'patient'
GROUP BY 1;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00038','patient_age_groups', ARRAY[$mcare_sql$CREATE OR REPLACE VIEW public.patients_by_age_group WITH (security_invoker = true) AS
SELECT coalesce(public.get_patient_age_group(p.date_of_birth), 'Unknown') AS age_group,
       count(*) AS patient_count
FROM public.patients patient
JOIN public.profiles p ON p.id = patient.profile_id
WHERE p.role = 'patient'
GROUP BY 1;
$mcare_sql$]);

-- === 00039_claim_reminder_push ===
CREATE OR REPLACE FUNCTION public.claim_reminder_push(p_notification_id uuid)
RETURNS boolean LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path = public
AS $$
  WITH claimed AS (
    UPDATE public.notifications SET push_sent_at = clock_timestamp()
    WHERE id = p_notification_id AND reminder_kind IS NOT NULL AND push_sent_at IS NULL
    RETURNING id
  ) SELECT EXISTS (SELECT 1 FROM claimed);
$$;
REVOKE ALL ON FUNCTION public.claim_reminder_push(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_reminder_push(uuid) TO service_role;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00039','claim_reminder_push', ARRAY[$mcare_sql$CREATE OR REPLACE FUNCTION public.claim_reminder_push(p_notification_id uuid)
RETURNS boolean LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path = public
AS $$
  WITH claimed AS (
    UPDATE public.notifications SET push_sent_at = clock_timestamp()
    WHERE id = p_notification_id AND reminder_kind IS NOT NULL AND push_sent_at IS NULL
    RETURNING id
  ) SELECT EXISTS (SELECT 1 FROM claimed);
$$;
REVOKE ALL ON FUNCTION public.claim_reminder_push(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_reminder_push(uuid) TO service_role;
$mcare_sql$]);

-- === 00040_restore_weekend_booking_message ===
CREATE OR REPLACE FUNCTION public.book_appointment(
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_notes text DEFAULT NULL,
  p_is_walk_in boolean DEFAULT false
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_patient_id uuid;
  v_duration integer;
  v_end_time timestamptz;
  v_appointment_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  v_patient_id := current_patient_id();
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'Patient access is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  IF EXTRACT(DOW FROM p_start_time AT TIME ZONE 'Asia/Manila') IN (0, 6) THEN
    RAISE EXCEPTION 'Weekend appointment bookings are not allowed'
      USING ERRCODE = '22023';
  END IF;

  SELECT s.duration_minutes INTO v_duration
  FROM public.services s
  WHERE s.id = p_service_id AND s.is_active = true;
  IF v_duration IS NULL OR v_duration < 1 THEN
    RAISE EXCEPTION 'The selected service is unavailable'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.doctors d WHERE d.id = p_doctor_id) THEN
    RAISE EXCEPTION 'The selected doctor is unavailable'
      USING ERRCODE = '22023';
  END IF;

  v_end_time := p_start_time + make_interval(mins => v_duration);

  IF NOT EXISTS (
    SELECT 1
    FROM public.get_available_slots(
      p_doctor_id,
      (p_start_time AT TIME ZONE 'Asia/Manila')::date,
      v_duration,
      'Asia/Manila'
    ) AS slot
    WHERE slot.slot_start = p_start_time
      AND slot.slot_end = v_end_time
  ) THEN
    RAISE EXCEPTION 'That appointment time is unavailable; choose another slot'
      USING ERRCODE = 'P0001';
  END IF;

  -- Double-booking guard: the GiST exclusion constraint (no_doctor_double_booking)
  -- is enforced by PostgreSQL on every INSERT, regardless of is_walk_in.
  -- It triggers exclusion_violation which we catch below.

  INSERT INTO public.appointments (
    patient_id, doctor_id, service_id, start_time, end_time, status, notes, is_walk_in
  ) VALUES (
    v_patient_id, p_doctor_id, p_service_id, p_start_time, v_end_time,
    'pending', NULLIF(btrim(p_notes), ''),
    p_is_walk_in
  )
  RETURNING id INTO v_appointment_id;

  RETURN v_appointment_id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time was just taken; choose another slot'
    USING ERRCODE = '23P01';
END;
$$;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00040','restore_weekend_booking_message', ARRAY[$mcare_sql$CREATE OR REPLACE FUNCTION public.book_appointment(
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_notes text DEFAULT NULL,
  p_is_walk_in boolean DEFAULT false
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_patient_id uuid;
  v_duration integer;
  v_end_time timestamptz;
  v_appointment_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  v_patient_id := current_patient_id();
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'Patient access is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  IF EXTRACT(DOW FROM p_start_time AT TIME ZONE 'Asia/Manila') IN (0, 6) THEN
    RAISE EXCEPTION 'Weekend appointment bookings are not allowed'
      USING ERRCODE = '22023';
  END IF;

  SELECT s.duration_minutes INTO v_duration
  FROM public.services s
  WHERE s.id = p_service_id AND s.is_active = true;
  IF v_duration IS NULL OR v_duration < 1 THEN
    RAISE EXCEPTION 'The selected service is unavailable'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.doctors d WHERE d.id = p_doctor_id) THEN
    RAISE EXCEPTION 'The selected doctor is unavailable'
      USING ERRCODE = '22023';
  END IF;

  v_end_time := p_start_time + make_interval(mins => v_duration);

  IF NOT EXISTS (
    SELECT 1
    FROM public.get_available_slots(
      p_doctor_id,
      (p_start_time AT TIME ZONE 'Asia/Manila')::date,
      v_duration,
      'Asia/Manila'
    ) AS slot
    WHERE slot.slot_start = p_start_time
      AND slot.slot_end = v_end_time
  ) THEN
    RAISE EXCEPTION 'That appointment time is unavailable; choose another slot'
      USING ERRCODE = 'P0001';
  END IF;

  -- Double-booking guard: the GiST exclusion constraint (no_doctor_double_booking)
  -- is enforced by PostgreSQL on every INSERT, regardless of is_walk_in.
  -- It triggers exclusion_violation which we catch below.

  INSERT INTO public.appointments (
    patient_id, doctor_id, service_id, start_time, end_time, status, notes, is_walk_in
  ) VALUES (
    v_patient_id, p_doctor_id, p_service_id, p_start_time, v_end_time,
    'pending', NULLIF(btrim(p_notes), ''),
    p_is_walk_in
  )
  RETURNING id INTO v_appointment_id;

  RETURN v_appointment_id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time was just taken; choose another slot'
    USING ERRCODE = '23P01';
END;
$$;
$mcare_sql$]);

-- === 00041_profile_sex ===
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS sex text
  CONSTRAINT profiles_sex_check CHECK (sex IN ('female','male','prefer_not_to_say'));

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_dob date;
  v_consent boolean;
BEGIN
  IF NEW.raw_user_meta_data->>'date_of_birth' IS NOT NULL
     AND NEW.raw_user_meta_data->>'date_of_birth' <> '' THEN
    BEGIN
      v_dob := (NEW.raw_user_meta_data->>'date_of_birth')::date;
    EXCEPTION WHEN OTHERS THEN
      v_dob := NULL;
    END;
  END IF;
  v_consent := COALESCE((NEW.raw_user_meta_data->>'privacy_consent')::boolean, true);

  INSERT INTO public.profiles (id, auth_user_id, role, full_name, phone, date_of_birth, sex, address, created_at)
  VALUES (
    NEW.id,
    NEW.id,
    'patient',
    COALESCE(NEW.raw_user_meta_data->>'full_name', split_part(NEW.email, '@', 1)),
    NEW.raw_user_meta_data->>'phone',
    v_dob,
    NEW.raw_user_meta_data->>'sex',
    NEW.raw_user_meta_data->>'address',
    now()
  )
  ON CONFLICT (id) DO UPDATE SET
    auth_user_id = EXCLUDED.auth_user_id,
    full_name = EXCLUDED.full_name,
    sex = COALESCE(EXCLUDED.sex, profiles.sex),
    phone = COALESCE(EXCLUDED.phone, profiles.phone);

  INSERT INTO public.patients (
    profile_id, emergency_contact_name, emergency_contact_phone, blood_type,
    allergies, obstetric_history, privacy_consent, privacy_consent_at
  ) VALUES (
    NEW.id,
    NEW.raw_user_meta_data->>'emergency_contact_name',
    NEW.raw_user_meta_data->>'emergency_contact_phone',
    NEW.raw_user_meta_data->>'blood_type',
    NEW.raw_user_meta_data->>'allergies',
    NEW.raw_user_meta_data->>'obstetric_history',
    v_consent,
    CASE WHEN v_consent THEN now() ELSE NULL END
  ) ON CONFLICT (profile_id) DO NOTHING;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_set_patient_sex(p_profile_id uuid, p_sex text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NOT public.is_staff() THEN
    RAISE EXCEPTION 'Staff access required' USING ERRCODE = '42501';
  END IF;
  UPDATE public.profiles SET sex = p_sex WHERE id = p_profile_id AND role = 'patient';
  IF NOT FOUND THEN RAISE EXCEPTION 'Patient not found'; END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.staff_set_patient_sex(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_set_patient_sex(uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.patient_sex_breakdown()
RETURNS TABLE(label text, count bigint)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$
  WITH buckets(value,label,position) AS (VALUES
    ('female','Female',1), ('male','Male',2),
    ('prefer_not_to_say','Prefer not to say',3), (NULL,'Not recorded',4)
  ), totals AS (
    SELECT p.sex, count(*) AS n FROM public.profiles p
    JOIN public.patients pt ON pt.profile_id = p.id
    WHERE p.role = 'patient' GROUP BY p.sex
  )
  SELECT b.label, coalesce(t.n,0) FROM buckets b LEFT JOIN totals t
    ON t.sex IS NOT DISTINCT FROM b.value ORDER BY b.position;
$$;
REVOKE ALL ON FUNCTION public.patient_sex_breakdown() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.patient_sex_breakdown() TO authenticated;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00041','profile_sex', ARRAY[$mcare_sql$ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS sex text
  CONSTRAINT profiles_sex_check CHECK (sex IN ('female','male','prefer_not_to_say'));

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_dob date;
  v_consent boolean;
BEGIN
  IF NEW.raw_user_meta_data->>'date_of_birth' IS NOT NULL
     AND NEW.raw_user_meta_data->>'date_of_birth' <> '' THEN
    BEGIN
      v_dob := (NEW.raw_user_meta_data->>'date_of_birth')::date;
    EXCEPTION WHEN OTHERS THEN
      v_dob := NULL;
    END;
  END IF;
  v_consent := COALESCE((NEW.raw_user_meta_data->>'privacy_consent')::boolean, true);

  INSERT INTO public.profiles (id, auth_user_id, role, full_name, phone, date_of_birth, sex, address, created_at)
  VALUES (
    NEW.id,
    NEW.id,
    'patient',
    COALESCE(NEW.raw_user_meta_data->>'full_name', split_part(NEW.email, '@', 1)),
    NEW.raw_user_meta_data->>'phone',
    v_dob,
    NEW.raw_user_meta_data->>'sex',
    NEW.raw_user_meta_data->>'address',
    now()
  )
  ON CONFLICT (id) DO UPDATE SET
    auth_user_id = EXCLUDED.auth_user_id,
    full_name = EXCLUDED.full_name,
    sex = COALESCE(EXCLUDED.sex, profiles.sex),
    phone = COALESCE(EXCLUDED.phone, profiles.phone);

  INSERT INTO public.patients (
    profile_id, emergency_contact_name, emergency_contact_phone, blood_type,
    allergies, obstetric_history, privacy_consent, privacy_consent_at
  ) VALUES (
    NEW.id,
    NEW.raw_user_meta_data->>'emergency_contact_name',
    NEW.raw_user_meta_data->>'emergency_contact_phone',
    NEW.raw_user_meta_data->>'blood_type',
    NEW.raw_user_meta_data->>'allergies',
    NEW.raw_user_meta_data->>'obstetric_history',
    v_consent,
    CASE WHEN v_consent THEN now() ELSE NULL END
  ) ON CONFLICT (profile_id) DO NOTHING;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_set_patient_sex(p_profile_id uuid, p_sex text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NOT public.is_staff() THEN
    RAISE EXCEPTION 'Staff access required' USING ERRCODE = '42501';
  END IF;
  UPDATE public.profiles SET sex = p_sex WHERE id = p_profile_id AND role = 'patient';
  IF NOT FOUND THEN RAISE EXCEPTION 'Patient not found'; END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.staff_set_patient_sex(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_set_patient_sex(uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.patient_sex_breakdown()
RETURNS TABLE(label text, count bigint)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$
  WITH buckets(value,label,position) AS (VALUES
    ('female','Female',1), ('male','Male',2),
    ('prefer_not_to_say','Prefer not to say',3), (NULL,'Not recorded',4)
  ), totals AS (
    SELECT p.sex, count(*) AS n FROM public.profiles p
    JOIN public.patients pt ON pt.profile_id = p.id
    WHERE p.role = 'patient' GROUP BY p.sex
  )
  SELECT b.label, coalesce(t.n,0) FROM buckets b LEFT JOIN totals t
    ON t.sex IS NOT DISTINCT FROM b.value ORDER BY b.position;
$$;
REVOKE ALL ON FUNCTION public.patient_sex_breakdown() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.patient_sex_breakdown() TO authenticated;
$mcare_sql$]);

-- === 00042_patient_booking_kind ===
DROP FUNCTION IF EXISTS public.book_appointment(uuid,uuid,timestamptz,text,boolean);

CREATE OR REPLACE FUNCTION public.book_appointment(
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_patient_id uuid;
  v_duration integer;
  v_end_time timestamptz;
  v_appointment_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  v_patient_id := current_patient_id();
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'Patient access is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  IF EXTRACT(DOW FROM p_start_time AT TIME ZONE 'Asia/Manila') IN (0, 6) THEN
    RAISE EXCEPTION 'Weekend appointment bookings are not allowed'
      USING ERRCODE = '22023';
  END IF;

  SELECT s.duration_minutes INTO v_duration
  FROM public.services s
  WHERE s.id = p_service_id AND s.is_active = true;
  IF v_duration IS NULL OR v_duration < 1 THEN
    RAISE EXCEPTION 'The selected service is unavailable'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.doctors d WHERE d.id = p_doctor_id) THEN
    RAISE EXCEPTION 'The selected doctor is unavailable'
      USING ERRCODE = '22023';
  END IF;

  v_end_time := p_start_time + make_interval(mins => v_duration);

  IF NOT EXISTS (
    SELECT 1
    FROM public.get_available_slots(
      p_doctor_id,
      (p_start_time AT TIME ZONE 'Asia/Manila')::date,
      v_duration,
      'Asia/Manila'
    ) AS slot
    WHERE slot.slot_start = p_start_time
      AND slot.slot_end = v_end_time
  ) THEN
    RAISE EXCEPTION 'That appointment time is unavailable; choose another slot'
      USING ERRCODE = 'P0001';
  END IF;

  -- Double-booking guard: the GiST exclusion constraint (no_doctor_double_booking)
  -- is enforced by PostgreSQL on every INSERT, regardless of is_walk_in.
  -- It triggers exclusion_violation which we catch below.

  INSERT INTO public.appointments (
    patient_id, doctor_id, service_id, start_time, end_time, status, notes, is_walk_in
  ) VALUES (
    v_patient_id, p_doctor_id, p_service_id, p_start_time, v_end_time,
    'pending', NULLIF(btrim(p_notes), ''),
    false
  )
  RETURNING id INTO v_appointment_id;

  RETURN v_appointment_id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time was just taken; choose another slot'
    USING ERRCODE = '23P01';
END;
$$;

REVOKE ALL ON FUNCTION public.book_appointment(uuid,uuid,timestamptz,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.book_appointment(uuid,uuid,timestamptz,text) TO authenticated;


INSERT INTO supabase_migrations.schema_migrations (version,name,statements) VALUES ('00042','patient_booking_kind', ARRAY[$mcare_sql$DROP FUNCTION IF EXISTS public.book_appointment(uuid,uuid,timestamptz,text,boolean);

CREATE OR REPLACE FUNCTION public.book_appointment(
  p_doctor_id uuid,
  p_service_id uuid,
  p_start_time timestamptz,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_patient_id uuid;
  v_duration integer;
  v_end_time timestamptz;
  v_appointment_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  v_patient_id := current_patient_id();
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'Patient access is required to book an appointment'
      USING ERRCODE = '42501';
  END IF;

  IF EXTRACT(DOW FROM p_start_time AT TIME ZONE 'Asia/Manila') IN (0, 6) THEN
    RAISE EXCEPTION 'Weekend appointment bookings are not allowed'
      USING ERRCODE = '22023';
  END IF;

  SELECT s.duration_minutes INTO v_duration
  FROM public.services s
  WHERE s.id = p_service_id AND s.is_active = true;
  IF v_duration IS NULL OR v_duration < 1 THEN
    RAISE EXCEPTION 'The selected service is unavailable'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.doctors d WHERE d.id = p_doctor_id) THEN
    RAISE EXCEPTION 'The selected doctor is unavailable'
      USING ERRCODE = '22023';
  END IF;

  v_end_time := p_start_time + make_interval(mins => v_duration);

  IF NOT EXISTS (
    SELECT 1
    FROM public.get_available_slots(
      p_doctor_id,
      (p_start_time AT TIME ZONE 'Asia/Manila')::date,
      v_duration,
      'Asia/Manila'
    ) AS slot
    WHERE slot.slot_start = p_start_time
      AND slot.slot_end = v_end_time
  ) THEN
    RAISE EXCEPTION 'That appointment time is unavailable; choose another slot'
      USING ERRCODE = 'P0001';
  END IF;

  -- Double-booking guard: the GiST exclusion constraint (no_doctor_double_booking)
  -- is enforced by PostgreSQL on every INSERT, regardless of is_walk_in.
  -- It triggers exclusion_violation which we catch below.

  INSERT INTO public.appointments (
    patient_id, doctor_id, service_id, start_time, end_time, status, notes, is_walk_in
  ) VALUES (
    v_patient_id, p_doctor_id, p_service_id, p_start_time, v_end_time,
    'pending', NULLIF(btrim(p_notes), ''),
    false
  )
  RETURNING id INTO v_appointment_id;

  RETURN v_appointment_id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time was just taken; choose another slot'
    USING ERRCODE = '23P01';
END;
$$;

REVOKE ALL ON FUNCTION public.book_appointment(uuid,uuid,timestamptz,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.book_appointment(uuid,uuid,timestamptz,text) TO authenticated;
$mcare_sql$]);

-- Check all original records survived, and the three new tables have RLS.
DO $guard$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_temp.mcare_guard_patients b LEFT JOIN public.patients p USING(id) WHERE p.id IS NULL OR b.fingerprint <> md5((to_jsonb(p)-'deleted_at')::text))
    OR EXISTS (SELECT 1 FROM pg_temp.mcare_guard_profiles b LEFT JOIN public.profiles p USING(id) WHERE p.id IS NULL OR b.fingerprint <> md5((to_jsonb(p)-'auth_user_id'-'sex')::text))
    OR EXISTS (SELECT 1 FROM pg_temp.mcare_guard_users b LEFT JOIN auth.users u USING(id) WHERE u.id IS NULL OR b.fingerprint <> md5(to_jsonb(u)::text))
    OR EXISTS (SELECT 1 FROM pg_temp.mcare_guard_appointments b LEFT JOIN public.appointments a USING(id) WHERE a.id IS NULL)
    OR EXISTS (SELECT 1 FROM pg_temp.mcare_guard_records b LEFT JOIN public.medical_records r USING(id) WHERE r.id IS NULL)
  THEN RAISE EXCEPTION 'Existing records changed unexpectedly; aborting upgrade'; END IF;
  IF (SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relname IN ('inventory_items','stock_movements','transactions') AND c.relrowsecurity) <> 3
  THEN RAISE EXCEPTION 'Missing new table or RLS; aborting upgrade'; END IF;
  IF (SELECT count(*) FROM supabase_migrations.schema_migrations) <> 42
  THEN RAISE EXCEPTION 'Migration history is incomplete'; END IF;
END
$guard$;
SELECT 'Migration guards passed' AS result, (SELECT count(*) FROM supabase_migrations.schema_migrations) AS migration_count;
ROLLBACK;
