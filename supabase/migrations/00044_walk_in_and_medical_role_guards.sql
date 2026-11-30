-- 00044: Validate patient walk-in reports and enforce medical-record
-- field-level role separation at the database boundary.

-- ── 1. report_walk_in_visit: validate time, duration, schedule ──────────
-- Walk-in reports are retrospective (the patient was already seen), so
-- get_available_slots (future-only) cannot be used. Validate instead:
-- end > start, reasonable duration, weekday, within doctor schedule,
-- not blocked by an exception, and not overlapping an existing visit.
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
  v_duration integer;
  v_local_start timestamp;
  v_weekday integer;
  v_actual_minutes integer;
BEGIN
  IF NOT public.is_patient() OR v_patient_id IS NULL THEN
    RAISE EXCEPTION 'Patient access is required' USING ERRCODE = '42501';
  END IF;

  IF p_start_time IS NULL OR p_end_time IS NULL OR p_end_time <= p_start_time THEN
    RAISE EXCEPTION 'Choose a valid visit time' USING ERRCODE = '22023';
  END IF;
  -- Walk-in reports describe a visit that already happened; allow a small
  -- clock-skew buffer but reject far-future reports.
  IF p_start_time > now() + interval '15 minutes' THEN
    RAISE EXCEPTION 'Walk-in visits must be reported for a time that has already occurred' USING ERRCODE = '22023';
  END IF;

  SELECT s.duration_minutes INTO v_duration
  FROM public.services s
  WHERE s.id = p_service_id AND s.is_active = true;
  IF v_duration IS NULL THEN
    RAISE EXCEPTION 'The selected service is unavailable' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.doctors d WHERE d.id = p_doctor_id) THEN
    RAISE EXCEPTION 'The selected doctor is unavailable' USING ERRCODE = '22023';
  END IF;

  v_actual_minutes := EXTRACT(EPOCH FROM (p_end_time - p_start_time))::integer / 60;
  IF v_actual_minutes < 5 OR v_actual_minutes > 180 THEN
    RAISE EXCEPTION 'Visit duration must be between 5 and 180 minutes' USING ERRCODE = '22023';
  END IF;

  v_local_start := p_start_time AT TIME ZONE 'Asia/Manila';
  v_weekday := EXTRACT(DOW FROM v_local_start)::integer;
  IF v_weekday IN (0, 6) THEN
    RAISE EXCEPTION 'Weekend appointment bookings are not allowed' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.doctor_schedules ds
    WHERE ds.doctor_id = p_doctor_id AND ds.weekday = v_weekday
      AND v_local_start::time >= ds.start_time
      AND (v_local_start + make_interval(mins => v_actual_minutes))::time <= ds.end_time
  ) THEN
    RAISE EXCEPTION 'Choose a time during clinic hours' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.schedule_exceptions se
    WHERE se.doctor_id = p_doctor_id AND se.exception_date = v_local_start::date AND se.is_blocked
      AND (se.start_time IS NULL OR se.end_time IS NULL OR
        (v_local_start::time < se.end_time AND (v_local_start + make_interval(mins => v_actual_minutes))::time > se.start_time))
  ) THEN
    RAISE EXCEPTION 'Choose a time outside the doctor''s blocked schedule' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.appointments a
    WHERE a.doctor_id = p_doctor_id AND a.status <> 'cancelled'
      AND tstzrange(a.start_time, a.end_time) && tstzrange(p_start_time, p_end_time)
  ) THEN
    RAISE EXCEPTION 'That appointment time is already taken' USING ERRCODE = '23P01';
  END IF;

  INSERT INTO public.appointments (
    patient_id, doctor_id, service_id, start_time, end_time, status, notes, is_walk_in
  ) VALUES (
    v_patient_id, p_doctor_id, p_service_id, p_start_time, p_end_time,
    'pending', NULLIF(btrim(p_notes), ''), true
  )
  RETURNING id INTO v_appointment_id;

  INSERT INTO public.audit_logs (user_id, action, table_name, record_id, old_data, new_data)
  VALUES (
    auth.uid(), 'WALK_IN_REPORT', 'appointments', v_appointment_id, NULL,
    jsonb_build_object(
      'patient_id', v_patient_id, 'doctor_id', p_doctor_id, 'service_id', p_service_id,
      'start_time', p_start_time, 'end_time', p_end_time, 'notes', p_notes
    )
  );

  RETURN v_appointment_id;
EXCEPTION WHEN exclusion_violation THEN
  RAISE EXCEPTION 'That appointment time is already taken' USING ERRCODE = '23P01';
END;
$$;

REVOKE ALL ON FUNCTION public.report_walk_in_visit(uuid, uuid, timestamptz, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.report_walk_in_visit(uuid, uuid, timestamptz, timestamptz, text) TO authenticated;

-- ── 2. Medical records: nurses record vitals, doctors own diagnosis/Rx ──
-- RLS already restricts writes to clinical staff (doctor/nurse/admin).
-- This trigger enforces the documented field split so a nurse cannot
-- set/overwrite diagnosis or prescription and vice versa for vitals-only
-- edits are still allowed for doctors/admins (they own the full chart).
CREATE OR REPLACE FUNCTION public.enforce_medical_record_role_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF current_user_role() = 'nurse' THEN
    IF TG_OP = 'INSERT' THEN
      IF NEW.diagnosis IS NOT NULL AND btrim(NEW.diagnosis) <> '' THEN
        RAISE EXCEPTION 'Nurses may record vitals and history only; diagnosis is set by the doctor' USING ERRCODE = '42501';
      END IF;
      IF NEW.prescription IS NOT NULL AND btrim(NEW.prescription) <> '' THEN
        RAISE EXCEPTION 'Nurses may record vitals and history only; prescriptions are set by the doctor' USING ERRCODE = '42501';
      END IF;
    ELSIF TG_OP = 'UPDATE' THEN
      IF NEW.diagnosis IS DISTINCT FROM OLD.diagnosis OR NEW.prescription IS DISTINCT FROM OLD.prescription THEN
        RAISE EXCEPTION 'Nurses may record vitals and history only; diagnosis and prescriptions are set by the doctor' USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_enforce_medical_record_role_fields ON public.medical_records;
CREATE TRIGGER trg_enforce_medical_record_role_fields
  BEFORE INSERT OR UPDATE ON public.medical_records
  FOR EACH ROW EXECUTE FUNCTION public.enforce_medical_record_role_fields();
