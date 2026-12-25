import { useCallback, useEffect, useRef, useState } from 'react';
import {
  Alert,
  KeyboardAvoidingView,
  Platform,
  Pressable,
  RefreshControl,
  ScrollView,
  StyleSheet,
  Text,
  View,
} from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { Ionicons } from '@expo/vector-icons';
import { useRouter } from 'expo-router';
import { useAuth } from '@/lib/auth';
import { supabase } from '@/lib/supabase';
import { colors as C } from '@/theme';
import { formatManilaDateTime, userFacingErrorMessage } from '@m-care/shared';
import type { Inquiry } from '@m-care/shared';
import {
  Badge,
  Button,
  EmptyState,
  ErrorState,
  LoadingState,
  ScreenHeader,
  TextField,
} from '@/components/ui';

const TOPICS = [
  'Appointment question',
  'Clinic services',
  'Visit preparation',
  'Other',
];
export default function InquiryScreen() {
  const router = useRouter();
  const { patient } = useAuth();
  const scroll = useRef<ScrollView>(null);
  const [inquiries, setInquiries] = useState<Inquiry[]>([]);
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);
  const [loadError, setLoadError] = useState(false);
  const [sendError, setSendError] = useState<string | null>(null);
  const [subject, setSubject] = useState('');
  const [message, setMessage] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [showForm, setShowForm] = useState(false);

  const fetchInquiries = useCallback(async () => {
    if (!patient?.id) {
      setInquiries([]);
      setLoading(false);
      setRefreshing(false);
      setLoadError(false);
      return;
    }
    setLoadError(false);
    try {
      const { data, error } = await supabase
        .from('inquiries')
        .select('*')
        .eq('patient_id', patient.id)
        .order('created_at', { ascending: false });
      if (error) throw error;
      setInquiries((data ?? []) as Inquiry[]);
    } catch {
      setLoadError(true);
    } finally {
      setLoading(false);
      setRefreshing(false);
    }
  }, [patient?.id]);

  useEffect(() => {
    void fetchInquiries();
    if (!patient?.id) return;
    const channel = supabase
      .channel(`patient_inquiries_${patient.id}`)
      .on(
        'postgres_changes',
        {
          event: '*',
          schema: 'public',
          table: 'inquiries',
          filter: `patient_id=eq.${patient.id}`,
        },
        () => {
          void fetchInquiries();
        },
      )
      .subscribe();
    return () => {
      void supabase.removeChannel(channel);
    };
  }, [fetchInquiries, patient?.id]);

  const openForm = () => {
    setShowForm(true);
    setSendError(null);
    scroll.current?.scrollTo({ y: 0, animated: false });
  };
  async function sendInquiry() {
    if (submitting) return;
    if (!patient?.id) {
      setSendError(
        'Your patient profile is unavailable. Please sign in again.',
      );
      return;
    }
    if (!subject.trim() || !message.trim()) {
      setSendError('Enter a subject and message.');
      return;
    }
    setSubmitting(true);
    setSendError(null);
    try {
      const { error } = await supabase
        .from('inquiries')
        .insert({
          patient_id: patient.id,
          subject: subject.trim(),
          message: message.trim(),
          status: 'open',
        });
      if (error) throw error;
      setSubject('');
      setMessage('');
      setShowForm(false);
      await fetchInquiries();
      Alert.alert('Message sent', 'The clinic will review your inquiry.');
    } catch (err: unknown) {
      setSendError(
        userFacingErrorMessage(
          err,
          'We couldn’t send your message. Please try again.',
        ),
      );
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <SafeAreaView style={s.safe}>
      <KeyboardAvoidingView
        behavior={Platform.OS === 'ios' ? 'padding' : 'height'}
        style={{ flex: 1 }}
      >
        <View style={s.header}>
          <Pressable
            accessibilityRole="button"
            accessibilityLabel="Go back"
            onPress={() => router.back()}
            style={s.back}
          >
            <Ionicons name="arrow-back" size={21} color={C.primaryDark} />
            <Text style={s.backText}>Back</Text>
          </Pressable>
          <ScreenHeader
            title="Clinic messages"
            subtitle="Send non-urgent questions to the clinic."
          />
        </View>
        <ScrollView
          ref={scroll}
          contentContainerStyle={s.content}
          keyboardShouldPersistTaps="handled"
          refreshControl={
            <RefreshControl
              refreshing={refreshing}
              onRefresh={() => {
                setRefreshing(true);
                void fetchInquiries();
              }}
              tintColor={C.primary}
            />
          }
        >
          <View style={s.support}>
            <View style={s.supportIcon}>
              <Ionicons name="chatbubbles-outline" size={27} color="#FFFFFF" />
            </View>
            <View style={s.supportCopy}>
              <Text style={s.supportTitle}>How can we help?</Text>
              <Text style={s.supportText}>
                Ask about clinic services, appointments or visit preparation.
              </Text>
            </View>
            {!showForm && (
              <Pressable
                accessibilityRole="button"
                onPress={openForm}
                style={s.compose}
              >
                <Text style={s.composeText}>New message</Text>
                <Ionicons name="add" size={21} color={C.primaryDark} />
              </Pressable>
            )}
          </View>
          {showForm && (
            <View style={s.form}>
              <View style={s.formHeading}>
                <Text accessibilityRole="header" style={s.heading}>
                  New message
                </Text>
                <Pressable
                  accessibilityRole="button"
                  disabled={submitting}
                  accessibilityLabel="Close message form"
                  onPress={() => setShowForm(false)}
                  style={s.close}
                >
                  <Ionicons name="close" size={22} color={C.primary} />
                </Pressable>
              </View>
              {sendError && (
                <Text accessibilityRole="alert" style={s.error}>
                  {sendError}
                </Text>
              )}
              <View style={s.topics}>
                {TOPICS.map((topic) => (
                  <Pressable
                    key={topic}
                    accessibilityRole="button"
                    accessibilityState={{ selected: subject === topic }}
                    disabled={submitting}
                    onPress={() => setSubject(topic)}
                    style={[s.topic, subject === topic && s.topicActive]}
                  >
                    <Text
                      style={[
                        s.topicText,
                        subject === topic && s.topicTextActive,
                      ]}
                    >
                      {topic}
                    </Text>
                  </Pressable>
                ))}
              </View>
              <TextField
                label="Subject"
                value={subject}
                onChangeText={setSubject}
                editable={!submitting}
              />
              <TextField
                label="Your message"
                value={message}
                onChangeText={setMessage}
                multiline
                numberOfLines={4}
                autoCorrect={false}
                editable={!submitting}
              />
              <Text style={s.notice}>
                This inbox is not monitored for emergencies. If you need urgent
                medical attention, seek immediate care.
              </Text>
              <Button
                onPress={sendInquiry}
                loading={submitting}
                disabled={submitting}
              >
                Send to clinic
              </Button>
            </View>
          )}
          <Text accessibilityRole="header" style={s.heading}>
            Your inquiries
          </Text>
          {loading ? (
            <LoadingState label="Loading your messages…" />
          ) : loadError ? (
            <ErrorState
              title="Messages unavailable"
              message="Check your connection and try again."
              onRetry={() => {
                setLoading(true);
                void fetchInquiries();
              }}
            />
          ) : inquiries.length === 0 ? (
            <EmptyState
              title="No messages yet"
              description="Your conversations with the clinic will appear here."
            />
          ) : (
            inquiries.map((inq) => (
              <View key={inq.id} style={s.thread}>
                <View style={s.threadHeader}>
                  <Text style={s.subject}>{inq.subject}</Text>
                  <Badge
                    tone={
                      inq.status === 'replied'
                        ? 'success'
                        : inq.status === 'closed'
                          ? 'neutral'
                          : 'warning'
                    }
                  >
                    {inq.status === 'replied'
                      ? 'Replied'
                      : inq.status === 'closed'
                        ? 'Closed'
                        : 'Awaiting reply'}
                  </Badge>
                </View>
                <Text style={s.sentAt}>
                  {formatManilaDateTime(inq.created_at)}
                </Text>
                <View style={s.patientBubble}>
                  <Text style={s.bubbleLabel}>You</Text>
                  <Text style={s.bubbleText}>{inq.message}</Text>
                </View>
                {inq.reply ? (
                  <View style={s.staffBubble}>
                    <View style={s.staffRow}>
                      <Ionicons
                        name="heart-outline"
                        size={17}
                        color={C.primaryDark}
                      />
                      <Text style={s.bubbleLabel}>M-Care clinic</Text>
                    </View>
                    <Text style={s.bubbleText}>{inq.reply}</Text>
                    <Text style={s.sentAt}>
                      {formatManilaDateTime(inq.updated_at)}
                    </Text>
                  </View>
                ) : (
                  <Text style={s.pending}>
                    {inq.status === 'closed'
                      ? 'This inquiry is closed.'
                      : 'Awaiting a response from the clinic.'}
                  </Text>
                )}
              </View>
            ))
          )}
        </ScrollView>
      </KeyboardAvoidingView>
    </SafeAreaView>
  );
}
const s = StyleSheet.create({
  safe: { flex: 1, backgroundColor: C.brandWash },
  header: {
    paddingHorizontal: 24,
    paddingTop: 10,
    paddingBottom: 18,
    gap: 8,
    backgroundColor: C.background,
    borderBottomWidth: 1,
    borderColor: C.borderLight,
  },
  back: {
    flexDirection: 'row',
    alignItems: 'center',
    minHeight: 44,
    alignSelf: 'flex-start',
    gap: 6,
  },
  backText: { fontSize: 14, color: C.primaryDark, fontWeight: '600' },
  content: { padding: 20, paddingBottom: 36, gap: 18 },
  support: {
    backgroundColor: C.primaryDark,
    borderRadius: 26,
    padding: 21,
    gap: 13,
  },
  supportIcon: {
    backgroundColor: '#FFFFFF20',
    width: 48,
    height: 48,
    borderRadius: 17,
    alignItems: 'center',
    justifyContent: 'center',
  },
  supportCopy: { gap: 6 },
  supportTitle: {
    fontSize: 26,
    lineHeight: 32,
    color: '#FFFFFF',
    fontWeight: '700',
    letterSpacing: -0.6,
  },
  supportText: { color: '#FAEAF1', fontSize: 14, lineHeight: 21 },
  compose: {
    backgroundColor: '#FFFFFF',
    paddingHorizontal: 14,
    paddingVertical: 11,
    minHeight: 50,
    borderRadius: 15,
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
  },
  composeText: { color: C.primaryDark, fontSize: 15, fontWeight: '700' },
  form: {
    padding: 18,
    borderWidth: 1,
    borderColor: C.border,
    borderRadius: 24,
    gap: 15,
    backgroundColor: C.background,
  },
  formHeading: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
  },
  heading: {
    color: C.text,
    fontSize: 21,
    fontWeight: '700',
    letterSpacing: -0.3,
  },
  close: {
    minHeight: 44,
    minWidth: 44,
    alignItems: 'center',
    justifyContent: 'center',
  },
  topics: { flexDirection: 'row', flexWrap: 'wrap', gap: 7 },
  topic: {
    minHeight: 44,
    paddingHorizontal: 11,
    paddingVertical: 8,
    justifyContent: 'center',
    borderRadius: 13,
    borderWidth: 1,
    borderColor: C.border,
  },
  topicActive: { backgroundColor: C.brandSoft, borderColor: C.primary },
  topicText: { fontSize: 12, color: C.textSecondary, fontWeight: '600' },
  topicTextActive: { color: C.primaryDark, fontWeight: '700' },
  notice: { fontSize: 12, lineHeight: 18, color: C.textSecondary },
  error: {
    color: C.error,
    backgroundColor: C.errorBackground,
    padding: 12,
    borderRadius: 12,
    fontSize: 13,
    lineHeight: 20,
  },
  thread: {
    backgroundColor: C.background,
    borderWidth: 1,
    borderColor: C.border,
    borderRadius: 24,
    padding: 18,
    gap: 12,
  },
  threadHeader: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    alignItems: 'flex-start',
    justifyContent: 'space-between',
    gap: 8,
  },
  subject: {
    fontSize: 16,
    lineHeight: 22,
    fontWeight: '700',
    color: C.text,
    flexShrink: 1,
  },
  sentAt: { fontSize: 12, lineHeight: 18, color: C.textSecondary },
  patientBubble: {
    alignSelf: 'stretch',
    marginLeft: 15,
    backgroundColor: C.brandSoft,
    borderRadius: 17,
    borderTopRightRadius: 4,
    padding: 14,
    gap: 5,
  },
  staffBubble: {
    alignSelf: 'stretch',
    marginRight: 15,
    backgroundColor: C.brandWash,
    borderRadius: 17,
    borderTopLeftRadius: 4,
    padding: 14,
    gap: 5,
    borderWidth: 1,
    borderColor: C.borderLight,
  },
  staffRow: { flexDirection: 'row', alignItems: 'center', gap: 7 },
  bubbleLabel: { fontSize: 12, fontWeight: '700', color: C.primaryDark },
  bubbleText: { fontSize: 15, lineHeight: 22, color: C.text },
  pending: { fontSize: 13, color: C.textSecondary, lineHeight: 19 },
});
