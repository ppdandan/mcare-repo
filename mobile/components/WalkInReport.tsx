import React, { useState } from 'react';
import { Modal, Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { Ionicons } from '@expo/vector-icons';
import { manilaDateKey, manilaDateTimeIso, manilaTimeKey, userFacingErrorMessage } from '@m-care/shared';
import { supabase } from '@/lib/supabase';
import { colors, radius, spacing, typography } from '@/theme';
import { Button, TextField } from '@/components/ui';

type Service = { id: string; name: string; duration_minutes: number };

export default function WalkInReport({ onReported }: { onReported: () => void }) {
  const [open, setOpen] = useState(false);
  const [services, setServices] = useState<Service[]>([]);
  const [serviceId, setServiceId] = useState('');
  const [date, setDate] = useState('');
  const [time, setTime] = useState('');
  const [notes, setNotes] = useState('');
  const [confirmed, setConfirmed] = useState(false);
  const [loading, setLoading] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState('');
  const [success, setSuccess] = useState(false);

  const loadServices = async () => {
    setLoading(true);
    setError('');
    try {
      const { data, error: loadError } = await supabase.from('services')
        .select('id,name,duration_minutes').eq('is_active', true).order('name');
      if (loadError) throw loadError;
      setServices(data ?? []);
    } catch (err) {
      setError(userFacingErrorMessage(err, 'Unable to load clinic services. Please retry.'));
    } finally {
      setLoading(false);
    }
  };

  const start = () => {
    const now = new Date();
    setDate(manilaDateKey(now));
    setTime(manilaTimeKey(now).slice(0, 5));
    setServiceId('');
    setNotes('');
    setConfirmed(false);
    setSuccess(false);
    setServices([]);
    setOpen(true);
    void loadServices();
  };

  const submit = async () => {
    if (submitting) return;
    setError('');
    const service = services.find((item) => item.id === serviceId);
    if (!service) { setError('Choose the service you received.'); return; }
    if (!confirmed) { setError('Confirm that this was a walk-in visit.'); return; }
    let startTime: string;
    try {
      if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || !/^([01]\d|2[0-3]):[0-5]\d$/.test(time)) throw new Error();
      startTime = manilaDateTimeIso(date, time);
      if (manilaDateKey(startTime) !== date || new Date(startTime).getTime() > Date.now()) throw new Error();
    } catch {
      setError('Enter a valid visit date and time that has already passed (Philippine time).');
      return;
    }
    setSubmitting(true);
    try {
      const { data: doctor, error: doctorError } = await supabase.from('doctors').select('id').single();
      if (doctorError || !doctor) throw doctorError ?? new Error('Doctor unavailable');
      const endTime = new Date(new Date(startTime).getTime() + Math.max(1, service.duration_minutes || 30) * 60000).toISOString();
      const { data: appointmentId, error: reportError } = await supabase.rpc('report_walk_in_visit', {
        p_doctor_id: doctor.id, p_service_id: service.id,
        p_start_time: startTime, p_end_time: endTime, p_notes: notes.trim() || null,
      });
      if (reportError) throw reportError;
      setOpen(false);
      setSuccess(true);
      onReported();
      if (appointmentId) {
        void supabase.functions.invoke('dispatch-appointment-notification', { body: { appointment_id: appointmentId } })
          .catch(() => { /* The visit is already saved. */ });
      }
    } catch (err) {
      setError(userFacingErrorMessage(err, 'We couldn’t report your visit. Please try again or contact the clinic.'));
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <View style={styles.launch}>
      <Button variant="outline" onPress={start}>Report a Walk-in Visit</Button>
      {success && <View style={styles.success} accessibilityLiveRegion="polite">
        <Ionicons name="checkmark-circle-outline" size={22} color={colors.success}/>
        <Text style={styles.successText}>Walk-in reported. The clinic will review your visit.</Text>
      </View>}
      <Modal visible={open} animationType="slide" presentationStyle="fullScreen" onRequestClose={() => { if (!submitting) setOpen(false); }}>
        <SafeAreaView style={styles.screen}>
          <View style={styles.header}>
            <View style={{ flex: 1 }}>
              <Text style={styles.title}>Report a walk-in visit</Text>
              <Text style={styles.description}>Already received care without an appointment? Tell us about your visit.</Text>
            </View>
            <Pressable accessibilityRole="button" accessibilityLabel="Close walk-in report" disabled={submitting} onPress={() => setOpen(false)} style={styles.close}>
              <Ionicons name="close" size={25} color={colors.text}/>
            </Pressable>
          </View>
          <ScrollView contentContainerStyle={styles.form} keyboardShouldPersistTaps="handled">
            <Text style={styles.label}>Service received</Text>
            {loading ? <Text style={styles.description}>Loading clinic services…</Text> : services.length ? services.map((item) => (
              <Pressable key={item.id} accessibilityRole="radio" accessibilityState={{ checked: serviceId === item.id, disabled: submitting }} disabled={submitting} onPress={() => setServiceId(item.id)} style={[styles.option, serviceId === item.id && styles.selected]}>
                <Text style={styles.optionLabel}>{item.name}</Text>
                <Ionicons name={serviceId === item.id ? 'radio-button-on' : 'radio-button-off'} size={21} color={serviceId === item.id ? colors.primary : colors.textSecondary}/>
              </Pressable>
            )) : <Button variant="outline" onPress={() => void loadServices()}>Reload clinic services</Button>}
            <TextField label="Visit date (YYYY-MM-DD)" value={date} onChangeText={setDate} editable={!submitting} autoCapitalize="none" maxLength={10}/>
            <TextField label="Visit time (HH:mm, Philippine time)" value={time} onChangeText={setTime} editable={!submitting} autoCapitalize="none" maxLength={5}/>
            <TextField label="Additional notes (optional)" value={notes} onChangeText={setNotes} editable={!submitting} multiline maxLength={500}/>
            <Pressable accessibilityRole="checkbox" accessibilityState={{ checked: confirmed, disabled: submitting }} disabled={submitting} onPress={() => setConfirmed(!confirmed)} style={styles.confirm}>
              <Ionicons name={confirmed ? 'checkbox' : 'square-outline'} size={25} color={colors.primary}/>
              <Text style={styles.optionLabel}>I was seen at the clinic without a prior booking.</Text>
            </Pressable>
            {error ? <Text accessibilityRole="alert" style={styles.error}>{error}</Text> : null}
            <Button onPress={() => void submit()} loading={submitting} disabled={loading || !services.length}>Submit walk-in report</Button>
            <Text style={styles.description}>Your report will remain pending until clinic staff review it.</Text>
          </ScrollView>
        </SafeAreaView>
      </Modal>
    </View>
  );
}

const styles = StyleSheet.create({
  launch: { gap: spacing.sm, marginTop: spacing.sm },
  screen: { flex: 1, backgroundColor: colors.surface },
  header: { flexDirection: 'row', alignItems: 'flex-start', gap: spacing.md, padding: spacing.lg, borderBottomWidth: 1, borderBottomColor: colors.divider },
  title: { fontSize: 25, fontWeight: '700', color: colors.text, marginBottom: spacing.xs },
  description: { ...typography.small, color: colors.textSecondary },
  close: { minWidth: 44, minHeight: 44, alignItems: 'center', justifyContent: 'center' },
  form: { padding: spacing.lg, gap: spacing.md },
  label: { ...typography.body, fontWeight: '700', color: colors.text },
  option: { flexDirection: 'row', alignItems: 'center', padding: spacing.md, gap: spacing.sm, borderWidth: 1, borderColor: colors.border, borderRadius: radius.lg, backgroundColor: colors.background },
  selected: { backgroundColor: colors.primaryLight, borderColor: colors.primary },
  optionLabel: { ...typography.body, color: colors.text, flex: 1 },
  confirm: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm, paddingVertical: spacing.sm },
  success: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm, borderRadius: radius.md, padding: spacing.md, backgroundColor: colors.successBackground },
  successText: { ...typography.small, color: colors.success, flex: 1 },
  error: { ...typography.small, color: colors.error },
});
