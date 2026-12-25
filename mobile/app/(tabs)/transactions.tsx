import { spacing, typography, radius } from '@/theme';
import { useCallback, useEffect, useState } from 'react';
import {
  RefreshControl,
  ScrollView,
  StyleSheet,
  Text,
  View,
  Pressable,
} from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { useRouter } from 'expo-router';
import { Ionicons } from '@expo/vector-icons';
import { useAuth } from '@/lib/auth';
import { supabase } from '@/lib/supabase';
import { colors as Colors } from '@/theme';
import { formatManilaDate, formatManilaDateTime } from '@m-care/shared';
import type { TransactionWithAppointment } from '@m-care/shared';
import { Badge, Button, Card, EmptyState, ErrorState, LoadingState, ScreenHeader } from '@/components/ui';

function formatAmount(amount: number, currency: string) {
  try {
    return new Intl.NumberFormat('en-PH', {
      style: 'currency',
      currency,
      minimumFractionDigits: 2,
      maximumFractionDigits: 2,
    }).format(amount);
  } catch {
    return `${currency} ${Number(amount).toFixed(2)}`;
  }
}

export default function TransactionsScreen() {
  const router = useRouter();
  const { patient } = useAuth();
  const [transactions, setTransactions] = useState<TransactionWithAppointment[]>([]);
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [filter, setFilter] = useState<'all' | 'recorded' | 'voided'>('all');

  const fetchTransactions = useCallback(async () => {
    if (!patient?.profile_id) {
      setTransactions([]);
      setLoading(false);
      setRefreshing(false);
      setError('Your patient profile is not ready. Please sign in again.');
      return;
    }
    setError(null);
    try {
      const { data, error: queryError } = await supabase
        .from('transactions')
        .select(`
          *,
          appointment:appointments (
            *,
            service:services (*)
          )
        `)
        .eq('user_id', patient.profile_id)
        .order('created_at', { ascending: false });
      if (queryError) throw queryError;
      setTransactions((data ?? []) as unknown as TransactionWithAppointment[]);
    } catch (cause) {
      console.error('Unable to load transaction history:', cause);
      setError('We couldn’t load your transaction history. Check your connection and retry.');
    } finally {
      setLoading(false);
      setRefreshing(false);
    }
  }, [patient?.profile_id]);

  useEffect(() => {
    void fetchTransactions();
    if (!patient?.profile_id) return;
    const channel = supabase
      .channel(`patient_transactions_${patient.profile_id}`)
      .on('postgres_changes', {
        event: '*',
        schema: 'public',
        table: 'transactions',
        filter: `user_id=eq.${patient.profile_id}`,
      }, () => { void fetchTransactions(); })
      .subscribe();
    return () => { void supabase.removeChannel(channel); };
  }, [fetchTransactions, patient?.profile_id]);

  const onRefresh = () => {
    setRefreshing(true);
    void fetchTransactions();
  };

  const valid = transactions.filter(transaction => !transaction.voided_at);
  const totals = valid.reduce<Record<string, number>>((acc, transaction) => {
    const amount = Number(transaction.amount);
    if (Number.isFinite(amount)) acc[transaction.currency] = (acc[transaction.currency] ?? 0) + amount;
    return acc;
  }, {});
  const visible = transactions.filter(transaction => filter === 'all' || (filter === 'voided' ? !!transaction.voided_at : !transaction.voided_at));

  return (
    <SafeAreaView style={styles.safeArea} edges={['top', 'left', 'right']}>
      <View style={styles.container}>
        <View style={styles.header}>
          <Pressable accessibilityRole="button" accessibilityLabel="Back to home" onPress={() => router.replace('/(tabs)/home')} style={styles.back}><Ionicons name="arrow-back" size={21} color={Colors.primaryDark}/><Text style={styles.backText}>Home</Text></Pressable>
          <ScreenHeader title="Payments" subtitle="Your recorded in-person clinic payments." />
          <Text style={styles.note}>For reference only. No online payments are collected here.</Text>
        </View>

        <ScrollView
          contentContainerStyle={styles.content}
          keyboardShouldPersistTaps="handled"
          refreshControl={<RefreshControl refreshing={refreshing} onRefresh={onRefresh} tintColor={Colors.primary} />}
        >
          {!loading && !error && transactions.length > 0 && <>
            <View style={styles.summary}>
              <View style={styles.summaryTop}><Ionicons name="receipt-outline" size={22} color="#FFFFFF"/><Text style={styles.summaryLabel}>RECORDED PAYMENTS</Text></View>
              {Object.entries(totals).map(([currency, amount]) => <Text key={currency} style={styles.summaryAmount}>{formatAmount(amount, currency)}</Text>)}
              {valid.length === 0 && <Text style={styles.summaryAmount}>No active payments</Text>}
              <Text style={styles.summarySub}>{valid.length} recorded {valid.length === 1 ? 'transaction' : 'transactions'} · excludes voided records</Text>
            </View>
            <View style={styles.filters}>{(['all', 'recorded', 'voided'] as const).map(item => <Pressable key={item} accessibilityRole="tab" accessibilityState={{selected:filter===item}} onPress={()=>setFilter(item)} style={[styles.filter,filter===item&&styles.filterActive]}><Text style={[styles.filterText,filter===item&&styles.filterTextActive]}>{item==='all'?'All':item==='recorded'?'Recorded':'Voided'}</Text></Pressable>)}</View>
          </>}
          {loading ? (
            <LoadingState label="Loading transaction history…" />
          ) : error ? (
            <ErrorState title="History unavailable" message={error} onRetry={() => { setLoading(true); void fetchTransactions(); }} />
          ) : transactions.length === 0 ? (
            <EmptyState title="No transactions yet" description="After your clinic visit is completed and paid in person, the clinic can add the record here.">
              <Button variant="outline" onPress={() => router.push('/(tabs)/appointments')}>View appointments</Button>
            </EmptyState>
          ) : visible.length === 0 ? (
            <EmptyState title="No matching payments" description="Choose another filter to see your transactions."/>
          ) : visible.map((transaction) => (
            <Card key={transaction.id} style={styles.card}>
              <View style={styles.cardTop}>
                <Text style={styles.serviceName}>{transaction.appointment?.service?.name ?? 'Clinic service'}</Text>
                {transaction.voided_at ? <Badge tone="error">Voided</Badge> : <Badge tone="success">Recorded</Badge>}
              </View>
              <Text selectable style={[styles.amount, transaction.voided_at && styles.voidAmount]}>{formatAmount(transaction.amount, transaction.currency)}</Text>
              <View style={styles.divider} />
              <View style={styles.detailRow}>
                <Text style={styles.label}>Appointment</Text>
                <Text style={styles.value}>
                  {transaction.appointment?.start_time
                    ? formatManilaDateTime(transaction.appointment.start_time)
                    : 'Date unavailable'}
                </Text>
              </View>
              <View style={styles.detailRow}>
                <Text style={styles.label}>Recorded</Text>
                <Text style={styles.value}>{formatManilaDate(transaction.created_at, { dateStyle: 'medium' })}</Text>
              </View>
              <View style={styles.detailRow}>
                <Text style={styles.label}>Payment method</Text>
                <Text style={styles.value}>{transaction.payment_method}</Text>
              </View>
              <View style={styles.detailRow}>
                <Text style={styles.label}>Record ID</Text>
                <Text selectable style={styles.value}>MC-{transaction.id.slice(0, 8).toUpperCase()}</Text>
              </View>
              {transaction.notes ? <Text style={styles.notes}>{transaction.notes}</Text> : null}
              {transaction.voided_at ? (
                <Text style={styles.voidText}>Voided {formatManilaDate(transaction.voided_at)}{transaction.void_reason ? `: ${transaction.void_reason}` : ''}</Text>
              ) : null}
            </Card>
          ))}
        </ScrollView>
      </View>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  safeArea: { flex: 1, backgroundColor: Colors.brandWash },
  back:{flexDirection:'row',gap:6,alignItems:'center',minHeight:44,alignSelf:'flex-start',marginBottom:8},backText:{color:Colors.primaryDark,fontSize:14,fontWeight:'600'},
  summary:{backgroundColor:Colors.primaryDark,borderRadius:26,padding:22,gap:12},
  summaryTop:{flexDirection:'row',alignItems:'center',gap:9},summaryLabel:{color:'#F5D6E3',fontSize:11,fontWeight:'700',letterSpacing:1},
  summaryAmount:{color:'#FFFFFF',fontWeight:'700',fontSize:34,lineHeight:41,letterSpacing:-0.8},
  summarySub:{color:'#FAEAF1',fontSize:13,lineHeight:20},
  filters:{flexDirection:'row',gap:7,backgroundColor:Colors.background,borderRadius:16,padding:5,borderWidth:1,borderColor:Colors.border},
  filter:{flex:1,minHeight:44,borderRadius:12,alignItems:'center',justifyContent:'center'},filterActive:{backgroundColor:Colors.brandSoft},filterText:{fontSize:13,color:Colors.textSecondary,fontWeight:'600'},filterTextActive:{color:Colors.primaryDark,fontWeight:'700'},
  voidAmount:{textDecorationLine:'line-through',color:Colors.textSecondary},
  container: { flex: 1 },
  header: { backgroundColor: Colors.background, paddingHorizontal: spacing['2xl'], paddingTop: spacing.lg, paddingBottom: spacing.lg, borderBottomWidth: 1, borderBottomColor: Colors.border },
  title: { color: Colors.text, fontSize: typography.heading.fontSize, fontWeight: '800' },
  subtitle: { color: Colors.textSecondary, fontSize: typography.small.fontSize, lineHeight: typography.small.lineHeight, marginTop: spacing.sm },
  note: { color: Colors.primaryDark, fontSize: typography.caption.fontSize, fontWeight: '700', marginTop: spacing.sm },
  content: { padding: spacing.lg, paddingBottom: spacing['3xl'], gap: spacing.lg },
  stateCard: { alignItems: 'center', backgroundColor: Colors.background, borderColor: Colors.border, borderRadius: radius.xl, borderWidth: 1, padding: spacing['2xl'], gap: spacing.sm },
  errorCard: { alignItems: 'flex-start', backgroundColor: Colors.background, borderColor: Colors.error, borderRadius: radius.xl, borderWidth: 1, padding: spacing.xl, gap: spacing.sm },
  stateTitle: { color: Colors.text, fontSize: typography.subhead.fontSize, fontWeight: '800', textAlign: 'center' },
  stateText: { color: Colors.textSecondary, fontSize: typography.small.fontSize, lineHeight: typography.small.lineHeight, textAlign: 'center' },
  errorText: { color: Colors.text, fontSize: typography.small.fontSize, lineHeight: typography.small.lineHeight },
  emptyIcon: { fontSize: typography.largeTitle.fontSize },
  card: { backgroundColor: Colors.background, borderColor: Colors.border, borderRadius: radius.xl, borderWidth: 1, padding: spacing.lg },
  cardTop: { alignItems: 'flex-start', flexDirection: 'row', justifyContent: 'space-between', gap: spacing.sm },
  serviceName: { color: Colors.text, flex: 1, fontSize: typography.body.fontSize, fontWeight: '800' },
  amount: { color: Colors.primaryDark, fontSize: typography.heading.fontSize, fontWeight: '800', marginTop: spacing.sm },
  divider: { backgroundColor: Colors.border, height: 1, marginVertical: spacing.lg },
  detailRow: { alignItems: 'flex-start', flexDirection: 'row', flexWrap: 'wrap', justifyContent: 'space-between', gap: spacing.md, marginBottom: spacing.sm },
  label: { color: Colors.textSecondary, flex: 1, fontSize: typography.caption.fontSize },
  value: { color: Colors.text, flex: 1.2, minWidth: 0, fontSize: typography.caption.fontSize, fontWeight: '600', textAlign: 'right' },
  notes: { color: Colors.textSecondary, fontSize: typography.caption.fontSize, lineHeight: typography.caption.lineHeight, marginTop: spacing.xs },
  voidBadge: { backgroundColor: Colors.errorBackground, borderRadius: radius.xl, color: Colors.error, fontSize: typography.caption.fontSize, fontWeight: '800', overflow: 'hidden', paddingHorizontal: spacing.sm, paddingVertical: spacing.xs },
  voidText: { color: Colors.error, fontSize: typography.caption.fontSize, lineHeight: typography.caption.lineHeight, marginTop: spacing.sm },
  primaryButton: { alignItems: 'center', alignSelf: 'stretch', backgroundColor: Colors.primaryDark, borderRadius: radius.md, marginTop: spacing.xs, paddingVertical: spacing.md },
  primaryButtonText: { color: Colors.textOnPrimary, fontSize: typography.small.fontSize, fontWeight: '800' },
  secondaryButton: { alignItems: 'center', borderColor: Colors.primaryDark, borderRadius: radius.md, borderWidth: 1, marginTop: spacing.sm, paddingHorizontal: spacing.lg, paddingVertical: spacing.md },
  secondaryButtonText: { color: Colors.primaryDark, fontSize: typography.small.fontSize, fontWeight: '800' },
});

