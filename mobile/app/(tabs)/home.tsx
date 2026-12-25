import React, { useCallback, useEffect, useState } from 'react';
import { ActivityIndicator, Image, Platform, Pressable, RefreshControl, ScrollView, StyleSheet, Text, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { Ionicons } from '@expo/vector-icons';
import { useFocusEffect, useRouter } from 'expo-router';
import { useAuth } from '@/lib/auth';
import { supabase } from '@/lib/supabase';
import { registerForPushNotificationsAsync } from '@/lib/notifications';
import { colors as C, spacing } from '@/theme';
import { formatManilaDate, formatManilaDateTime } from '@m-care/shared';
import type { AppointmentWithDetails } from '@m-care/shared';

type IconName = React.ComponentProps<typeof Ionicons>['name'];

const STATUS: Record<string, [string, string]> = {
  pending: ['Awaiting confirmation', 'The clinic will review your request.'],
  approved: ['Confirmed', 'Your visit is confirmed.'],
  rescheduled: ['Rescheduled', 'Check the updated date and time.'],
};

function CareLink({ icon, title, description, onPress }: { icon: IconName; title: string; description: string; onPress: () => void }) {
  return (
    <Pressable accessibilityRole="button" accessibilityLabel={title} accessibilityHint={description} onPress={onPress}
      style={({ pressed }) => [s.careLink, pressed && s.pressed]}>
      <View style={s.careIcon}><Ionicons name={icon} size={22} color={C.primary} /></View>
      <View style={s.linkCopy}><Text style={s.linkTitle}>{title}</Text><Text style={s.linkDescription}>{description}</Text></View>
      <Ionicons name="chevron-forward" size={17} color={C.textSecondary} />
    </Pressable>
  );
}

export default function HomeScreen() {
  const router = useRouter();
  const { user, profile, patient, refreshProfile } = useAuth();
  const [refreshing, setRefreshing] = useState(false);
  const [appointment, setAppointment] = useState<AppointmentWithDetails | null>(null);
  const [loading, setLoading] = useState(true);
  const [failed, setFailed] = useState(false);
  const [unread, setUnread] = useState<number | null>(null);

  const fetchAppointment = useCallback(async () => {
    setFailed(false);
    if (!patient?.id) { setAppointment(null); setLoading(false); return; }
    try {
      const { data, error } = await supabase.from('appointments')
        .select('*, doctor:doctors(*, profile:profiles(*)), service:services(*)')
        .eq('patient_id', patient.id).in('status', ['pending','approved','rescheduled'])
        .gte('start_time', new Date().toISOString())
        .order('start_time', { ascending: true }).limit(1).maybeSingle();
      if (error) throw error;
      setAppointment(data as unknown as AppointmentWithDetails | null);
    } catch {
      setAppointment(null);
      setFailed(true);
    } finally { setLoading(false); }
  }, [patient?.id]);

  const fetchUnread = useCallback(async () => {
    if (!user?.id) { setUnread(null); return; }
    try {
      const { count, error } = await supabase.from('notifications')
        .select('id', { count: 'exact', head: true }).eq('user_id', user.id).eq('is_read', false);
      setUnread(error ? null : count);
    } catch { setUnread(null); }
  }, [user?.id]);

  useFocusEffect(useCallback(() => { void fetchAppointment(); void fetchUnread(); }, [fetchAppointment, fetchUnread]));

  useEffect(() => {
    if (user?.id) void registerForPushNotificationsAsync(user.id);
  }, [user?.id]);

  useEffect(() => {
    if (!patient?.id) return;
    const channel = supabase.channel(`home_next_appt_${patient.id}`).on('postgres_changes',
      { event: '*', schema: 'public', table: 'appointments', filter: `patient_id=eq.${patient.id}` },
      () => { void fetchAppointment(); }).subscribe();
    return () => { void supabase.removeChannel(channel); };
  }, [patient?.id, fetchAppointment]);

  useEffect(() => {
    if (!user?.id) return;
    const channel = supabase.channel(`home_alerts_${user.id}`).on('postgres_changes',
      { event: '*', schema: 'public', table: 'notifications', filter: `user_id=eq.${user.id}` },
      () => { void fetchUnread(); }).subscribe();
    return () => { void supabase.removeChannel(channel); };
  }, [user?.id, fetchUnread]);

  const refresh = async () => {
    setRefreshing(true);
    try { await Promise.all([refreshProfile(), fetchAppointment(), fetchUnread()]); }
    finally { setRefreshing(false); }
  };
  const goBook = () => router.push('/(tabs)/book');
  const goVisits = () => router.push('/(tabs)/appointments');
  const firstName = profile?.full_name?.trim().split(/\s+/)[0];
  const status = appointment ? STATUS[appointment.status] : undefined;

  return (
    <SafeAreaView style={s.safe} edges={['top', 'left', 'right']}>
      <ScrollView contentContainerStyle={s.content} showsVerticalScrollIndicator={false}
        refreshControl={<RefreshControl refreshing={refreshing} onRefresh={refresh} tintColor={C.primary} />}>
        <View style={s.brandBar}>
          <View style={s.wordmark}>
            <Image source={require('../../assets/logo.png')} accessibilityIgnoresInvertColors resizeMode="contain" style={s.logo} />
            <View style={{ flexShrink: 1 }}>
              <Text style={s.brand}>M-Care</Text>
              <Text style={s.clinic}>OB-GYNE & ULTRASOUND</Text>
            </View>
          </View>
          <Pressable accessibilityRole="button" accessibilityLabel={unread ? `Notifications, ${unread} unread` : 'Notifications'}
            onPress={() => router.push('/(tabs)/notifications')} style={({pressed}) => [s.bell, pressed && s.pressed]}>
            <Ionicons name="notifications-outline" size={24} color={C.primaryDark} />
            {!!unread && <View style={s.unreadDot} />}
          </Pressable>
        </View>
        <View style={s.intro}>
          <Text style={s.date}>{formatManilaDate(new Date().toISOString(), { weekday: 'long', month: 'long', day: 'numeric' })}</Text>
          <Text accessibilityRole="header" style={s.greeting}>{firstName ? `Hello, ${firstName}.` : 'Welcome to M-Care.'}</Text>
          <Text style={s.introText}>Let’s take care of your next visit.</Text>
        </View>

        <View style={s.hero}>
          <View style={s.heroRing} pointerEvents="none" />
          <View style={s.heroRingInner} pointerEvents="none" />
          <View style={s.heroTop}>
            <View style={s.heroIcon}><Ionicons name="calendar-outline" color="#FFFFFF" size={23} /></View>
            <Text style={s.heroKicker}>YOUR NEXT VISIT</Text>
          </View>
          {loading ? <View style={s.load}><ActivityIndicator color="#FFFFFF" /><Text style={s.heroSmall}>Checking your appointments…</Text></View>
            : failed ? <><Text style={s.heroTitle}>Couldn't load your visit</Text><Text style={s.heroSmall}>Check your connection and try again.</Text>
              <Pressable accessibilityRole="button" onPress={() => { setLoading(true); void fetchAppointment(); }} style={s.heroAction}><Text style={s.heroActionText}>Try again</Text><Ionicons name="refresh" color={C.primaryDark} size={20}/></Pressable></>
            : appointment ? <>
              <Text style={s.heroTitle}>{appointment.service?.name ?? 'Clinic visit'}</Text>
              <View style={s.statusLine}><View style={s.statusDot}/><Text style={s.statusText}>{status?.[0] ?? 'Upcoming'}</Text></View>
              <View style={s.visitDetails}>
                <View style={s.dateTile}>
                  <Text style={s.tileMonth}>{formatManilaDate(appointment.start_time, { month: 'short' }).toUpperCase()}</Text>
                  <Text style={s.tileDay}>{formatManilaDate(appointment.start_time, { day: 'numeric' })}</Text>
                </View>
                <View style={s.visitCopy}>
                  <Text style={s.visitTime}>{formatManilaDateTime(appointment.start_time, { weekday: 'long', hour: 'numeric', minute: '2-digit' })}</Text>
                  {appointment.doctor?.profile?.full_name ? <Text style={s.heroSmall}>{appointment.doctor.profile.full_name}</Text> : null}
                  {appointment.doctor?.room ? <Text style={s.heroSmall}>{appointment.doctor.room}</Text> : null}
                </View>
              </View>
              <Text style={s.heroSmall}>{status?.[1]}</Text>
              <Pressable accessibilityRole="button" onPress={goVisits} style={({pressed}) => [s.heroAction, pressed && s.pressed]}><Text style={s.heroActionText}>View appointment</Text><Ionicons name="arrow-forward" size={20} color={C.primaryDark}/></Pressable>
            </> : <>
              <Text style={s.heroTitle}>Make time for your health.</Text>
              <Text style={s.heroSmall}>No upcoming visit. Choose a clinic service and a time that works for you.</Text>
              <Pressable accessibilityRole="button" onPress={goBook} style={({pressed}) => [s.heroAction, pressed && s.pressed]}><Text style={s.heroActionText}>Book a visit</Text><Ionicons name="arrow-forward" size={20} color={C.primaryDark}/></Pressable>
            </>}
        </View>

        {!!appointment && <Pressable accessibilityRole="button" onPress={goBook} style={({pressed}) => [s.bookLink, pressed && s.pressed]}>
          <Ionicons name="add-circle-outline" size={23} color={C.primary}/><Text style={s.bookLinkText}>Book another visit</Text><Ionicons name="arrow-forward" size={18} color={C.primary}/>
        </Pressable>}
        <View style={s.sectionHead}>
          <Text accessibilityRole="header" style={s.sectionTitle}>Your care, together.</Text>
        </View>
        <View style={s.carePanel}>
          <CareLink icon="calendar-outline" title="My visits" description="Track and manage your appointments" onPress={goVisits}/>
          <View style={s.separator}/>
          <CareLink icon="document-text-outline" title="Medical records" description="Review your consultation history" onPress={() => router.push('/(tabs)/records')}/>
          <View style={s.separator}/>
          <CareLink icon="chatbubble-ellipses-outline" title="Message the clinic" description="Send an inquiry to clinic staff" onPress={() => router.push('/inquiry')}/>
          <View style={s.separator}/>
          <CareLink icon="receipt-outline" title="Payments" description="View your clinic transactions" onPress={() => router.push('/(tabs)/transactions')}/>
        </View>
        <View style={s.privacy}><Ionicons name="lock-closed-outline" size={19} color={C.primary}/><Text style={s.privacyCopy}>Your records are personal. Manage your information in your profile.</Text></View>
      </ScrollView>
    </SafeAreaView>
  );
}
const s = StyleSheet.create({
  safe: { flex: 1, backgroundColor: C.brandWash },
  content: { paddingHorizontal: 24, paddingTop: 12, paddingBottom: 32, gap: 20 },
  brandBar: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', gap: 12 },
  wordmark: { flex: 1, flexDirection: 'row', alignItems: 'center', gap: 10 },
  logo: { width: 34, height: 41 },
  brand: { fontSize: 23, fontWeight: '800', color: C.primaryDark, letterSpacing: -0.8 },
  clinic: { color: C.textSecondary, fontSize: 9, fontWeight: '700', letterSpacing: 0.7, marginTop: 2 },
  bell: { width: 48, height: 48, borderRadius: 24, backgroundColor: C.background, borderWidth: 1, borderColor: C.border, alignItems: 'center', justifyContent: 'center' },
  unreadDot: { position: 'absolute', top: 8, right: 9, width: 9, height: 9, borderRadius: 5, backgroundColor: C.primary, borderWidth: 1, borderColor: C.background },
  intro: { gap: 5, marginTop: 6 },
  date: { color: C.primary, fontWeight: '600', fontSize: 13 },
  greeting: { fontFamily: Platform.select({ ios: 'Georgia', android: 'serif', default: 'serif' }), color: C.text, fontSize: 38, lineHeight: 47, letterSpacing: -1.4 },
  introText: { color: C.textSecondary, fontSize: 15, lineHeight: 23 },
  hero: { backgroundColor: C.primaryDark, borderRadius: 28, padding: 22, overflow: 'hidden', gap: 14, position: 'relative' },
  heroRing: { position: 'absolute', width: 220, height: 220, borderRadius: 110, borderWidth: 1, borderColor: '#FFFFFF22', right: -94, top: -93 },
  heroRingInner: { position: 'absolute', width: 160, height: 160, borderRadius: 80, borderWidth: 1, borderColor: '#FFFFFF18', right: -65, top: -55 },
  heroTop: { flexDirection: 'row', gap: 10, alignItems: 'center' },
  heroIcon: { width: 40, height: 40, borderRadius: 20, backgroundColor: '#FFFFFF18', alignItems: 'center', justifyContent: 'center' },
  heroKicker: { color: '#F7D8E5', letterSpacing: 1.1, fontWeight: '700', fontSize: 11, flexShrink: 1 },
  heroTitle: { color: '#FFFFFF', fontSize: 27, lineHeight: 34, fontWeight: '700', letterSpacing: -0.7 },
  heroSmall: { color: '#FAEAF1', fontSize: 14, lineHeight: 21 },
  statusLine: { flexDirection: 'row', alignItems: 'center', gap: 7 },
  statusDot: { width: 8, height: 8, borderRadius: 4, backgroundColor: '#F3D4E3' },
  statusText: { color: '#FFFFFF', fontSize: 13, fontWeight: '600' },
  visitDetails: { flexDirection: 'row', alignItems: 'center', gap: 13, borderTopWidth: 1, borderColor: '#FFFFFF26', paddingTop: 15 },
  dateTile: { minWidth: 68, minHeight: 70, backgroundColor: '#FFFFFF', padding: 8, borderRadius: 15, alignItems: 'center', justifyContent: 'center' },
  tileMonth: { fontSize: 11, letterSpacing: 0.8, color: C.primary, fontWeight: '700' },
  tileDay: { fontSize: 30, color: C.primaryDark, fontWeight: '700' },
  visitCopy: { flex: 1, gap: 3 },
  visitTime: { color: '#FFFFFF', fontSize: 16, fontWeight: '700', lineHeight: 22 },
  heroAction: { backgroundColor: '#FFFFFF', borderRadius: 15, minHeight: 51, paddingHorizontal: 15, paddingVertical: 11, flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', gap: 8 },
  heroActionText: { color: C.primaryDark, fontSize: 15, fontWeight: '700', flexShrink: 1 },
  load: { minHeight: 90, justifyContent: 'center', alignItems: 'center', gap: 12 },
  pressed: { opacity: 0.72 },
  bookLink: { flexDirection: 'row', alignItems: 'center', gap: 11, backgroundColor: C.background, borderRadius: 16, borderWidth: 1, borderColor: C.border, padding: 14, minHeight: 52 },
  bookLinkText: { color: C.primaryDark, fontWeight: '700', flex: 1, fontSize: 15 },
  sectionHead: { marginTop: 4 },
  sectionTitle: { fontSize: 25, fontWeight: '700', color: C.text, letterSpacing: -0.8 },
  carePanel: { backgroundColor: C.background, borderRadius: 24, paddingHorizontal: 15, borderWidth: 1, borderColor: C.border },
  careLink: { flexDirection: 'row', alignItems: 'center', gap: 12, paddingVertical: 15, minHeight: 76 },
  careIcon: { width: 45, height: 45, borderRadius: 16, backgroundColor: C.brandSoft, alignItems: 'center', justifyContent: 'center' },
  linkCopy: { flex: 1, gap: 3 },
  linkTitle: { fontSize: 15, fontWeight: '700', color: C.text },
  linkDescription: { fontSize: 12, lineHeight: 18, color: C.textSecondary },
  separator: { height: StyleSheet.hairlineWidth, backgroundColor: C.border, marginLeft: 57 },
  privacy: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm, paddingHorizontal: 2 },
  privacyCopy: { flex: 1, fontSize: 12, lineHeight: 18, color: C.textSecondary },
});
