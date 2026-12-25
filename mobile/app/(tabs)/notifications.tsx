import { useCallback, useEffect, useState } from 'react';
import {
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
import { formatManilaDateTime, manilaDateKey } from '@m-care/shared';
import type { Notification } from '@m-care/shared';
import {
  EmptyState,
  ErrorState,
  LoadingState,
  ScreenHeader,
} from '@/components/ui';

export default function NotificationsScreen() {
  const router = useRouter();
  const { user } = useAuth();
  const [notifications, setNotifications] = useState<Notification[]>([]);
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);
  const [filter, setFilter] = useState<'all' | 'unread'>('all');
  const [loadError, setLoadError] = useState(false);
  const [actionError, setActionError] = useState(false);
  const [busy, setBusy] = useState(false);

  const fetchNotifications = useCallback(async () => {
    if (!user?.id) {
      setNotifications([]);
      setLoading(false);
      setRefreshing(false);
      return;
    }
    setLoadError(false);
    try {
      const { data, error } = await supabase
        .from('notifications')
        .select('*')
        .eq('user_id', user.id)
        .order('created_at', { ascending: false });
      if (error) throw error;
      setNotifications((data ?? []) as Notification[]);
    } catch {
      setLoadError(true);
    } finally {
      setLoading(false);
      setRefreshing(false);
    }
  }, [user?.id]);

  useEffect(() => {
    void fetchNotifications();
    if (!user?.id) return;
    const channel = supabase
      .channel(`user_notifications_${user.id}`)
      .on(
        'postgres_changes',
        {
          event: '*',
          schema: 'public',
          table: 'notifications',
          filter: `user_id=eq.${user.id}`,
        },
        () => {
          void fetchNotifications();
        },
      )
      .subscribe();
    return () => {
      void supabase.removeChannel(channel);
    };
  }, [fetchNotifications, user?.id]);

  async function markRead(id?: string) {
    if (!user?.id || busy) return;
    setBusy(true);
    setActionError(false);
    try {
      let query = supabase
        .from('notifications')
        .update({ is_read: true })
        .eq('user_id', user.id)
        .eq('is_read', false);
      if (id) query = query.eq('id', id);
      const { error } = await query;
      if (error) throw error;
      setNotifications((previous) =>
        previous.map((notification) =>
          !id || id === notification.id
            ? { ...notification, is_read: true }
            : notification,
        ),
      );
    } catch {
      setActionError(true);
    } finally {
      setBusy(false);
    }
  }

  const unread = notifications.filter((n) => !n.is_read).length;
  const visible =
    filter === 'unread'
      ? notifications.filter((n) => !n.is_read)
      : notifications;
  const today = manilaDateKey();
  const groups = [
    {
      title: 'Today',
      items: visible.filter((n) => manilaDateKey(n.created_at) === today),
    },
    {
      title: 'Earlier',
      items: visible.filter((n) => manilaDateKey(n.created_at) !== today),
    },
  ];

  return (
    <SafeAreaView style={s.safe} edges={['top', 'left', 'right']}>
      <View style={s.header}>
        <Pressable
          accessibilityRole="button"
          accessibilityLabel="Back to home"
          onPress={() => router.replace('/(tabs)/home')}
          style={s.back}
        >
          <Ionicons name="arrow-back" size={21} color={C.primaryDark} />
          <Text style={s.backText}>Home</Text>
        </Pressable>
        <ScreenHeader
          title="Notifications"
          subtitle="Your appointment updates and clinic reminders."
        />
        <View style={s.toolbar}>
          <View style={s.filter}>
            {(['all', 'unread'] as const).map((item) => (
              <Pressable
                key={item}
                accessibilityRole="tab"
                accessibilityState={{ selected: filter === item }}
                onPress={() => setFilter(item)}
                style={[s.filterItem, filter === item && s.filterActive]}
              >
                <Text
                  style={[s.filterText, filter === item && s.filterTextActive]}
                >
                  {item === 'all' ? 'All' : `Unread (${unread})`}
                </Text>
              </Pressable>
            ))}
          </View>
          {!loading && !loadError && unread > 0 && (
            <Pressable
              accessibilityRole="button"
              accessibilityState={{ disabled: busy }}
              disabled={busy}
              onPress={() => {
                void markRead();
              }}
              style={s.markAll}
            >
              <Text style={s.markText}>Mark all read</Text>
            </Pressable>
          )}
        </View>
      </View>
      <ScrollView
        contentContainerStyle={s.content}
        refreshControl={
          <RefreshControl
            refreshing={refreshing}
            onRefresh={() => {
              setRefreshing(true);
              void fetchNotifications();
            }}
            tintColor={C.primary}
          />
        }
      >
        {actionError && (
          <Text accessibilityRole="alert" style={s.actionError}>
            Couldn't update your notifications. Please try again.
          </Text>
        )}
        {loading ? (
          <LoadingState label="Checking notifications…" />
        ) : loadError ? (
          <ErrorState
            title="Notifications unavailable"
            message="Check your connection and try again."
            onRetry={() => {
              setLoading(true);
              void fetchNotifications();
            }}
          />
        ) : visible.length === 0 ? (
          <EmptyState
            title={
              filter === 'unread'
                ? 'You’re all caught up'
                : 'No notifications yet'
            }
            description={
              filter === 'unread'
                ? 'There are no unread notifications.'
                : 'Updates from the clinic will appear here.'
            }
          />
        ) : (
          groups.map(
            (group) =>
              group.items.length > 0 && (
                <View key={group.title} style={s.group}>
                  <Text accessibilityRole="header" style={s.groupTitle}>
                    {group.title}
                  </Text>
                  <View style={s.list}>
                    {group.items.map((n, i) => (
                      <Pressable
                        key={n.id}
                        accessibilityRole={n.is_read ? undefined : 'button'}
                        accessibilityLabel={`${n.is_read ? 'Read' : 'Unread'} notification, ${n.title}. ${n.body}`}
                        accessibilityHint={
                          n.is_read
                            ? undefined
                            : 'Marks this notification as read'
                        }
                        disabled={busy || n.is_read}
                        onPress={() => {
                          void markRead(n.id);
                        }}
                        style={[
                          s.item,
                          i > 0 && s.divider,
                          !n.is_read && s.unread,
                        ]}
                      >
                        <View style={[s.icon, !n.is_read && s.unreadIcon]}>
                          <Ionicons
                            name={
                              n.is_read
                                ? 'notifications-outline'
                                : 'notifications'
                            }
                            size={21}
                            color={C.primaryDark}
                          />
                        </View>
                        <View style={s.copy}>
                          <Text style={s.itemTitle}>{n.title}</Text>
                          <Text style={s.itemBody}>{n.body}</Text>
                          <Text style={s.time}>
                            {formatManilaDateTime(n.created_at, {
                              month: 'short',
                              day: 'numeric',
                              hour: 'numeric',
                              minute: '2-digit',
                            })}
                          </Text>
                        </View>
                        {!n.is_read && <View style={s.dot} />}
                      </Pressable>
                    ))}
                  </View>
                </View>
              ),
          )
        )}
      </ScrollView>
    </SafeAreaView>
  );
}
const s = StyleSheet.create({
  safe: { flex: 1, backgroundColor: C.brandWash },
  header: {
    paddingHorizontal: 24,
    paddingTop: 10,
    paddingBottom: 16,
    backgroundColor: C.background,
    gap: 13,
    borderBottomWidth: 1,
    borderColor: C.borderLight,
  },
  back: {
    flexDirection: 'row',
    gap: 6,
    alignItems: 'center',
    minHeight: 44,
    alignSelf: 'flex-start',
  },
  backText: { color: C.primaryDark, fontSize: 14, fontWeight: '600' },
  toolbar: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    alignItems: 'center',
    gap: 12,
    justifyContent: 'space-between',
  },
  filter: {
    flexDirection: 'row',
    backgroundColor: C.brandWash,
    borderRadius: 14,
    padding: 4,
    gap: 3,
  },
  filterItem: {
    minHeight: 40,
    paddingHorizontal: 14,
    justifyContent: 'center',
    borderRadius: 11,
  },
  filterActive: { backgroundColor: C.brandSoft },
  filterText: { fontSize: 13, fontWeight: '600', color: C.textSecondary },
  filterTextActive: { color: C.primaryDark, fontWeight: '700' },
  markAll: { minHeight: 44, justifyContent: 'center' },
  markText: { fontSize: 13, fontWeight: '700', color: C.primary },
  content: {
    paddingHorizontal: 20,
    paddingTop: 19,
    paddingBottom: 30,
    gap: 21,
  },
  group: { gap: 10 },
  groupTitle: {
    fontSize: 14,
    fontWeight: '700',
    color: C.textSecondary,
    marginLeft: 4,
  },
  list: {
    borderWidth: 1,
    borderColor: C.border,
    borderRadius: 24,
    backgroundColor: C.background,
    overflow: 'hidden',
  },
  item: {
    padding: 16,
    flexDirection: 'row',
    gap: 12,
    alignItems: 'flex-start',
  },
  divider: {
    borderTopWidth: StyleSheet.hairlineWidth,
    borderTopColor: C.border,
  },
  unread: { backgroundColor: '#FCF4F7' },
  icon: {
    width: 42,
    height: 42,
    borderRadius: 15,
    alignItems: 'center',
    justifyContent: 'center',
    backgroundColor: C.brandWash,
  },
  unreadIcon: { backgroundColor: C.brandSoft },
  copy: { flex: 1, gap: 5 },
  itemTitle: { fontSize: 15, fontWeight: '700', color: C.text },
  itemBody: { fontSize: 14, lineHeight: 21, color: C.textSecondary },
  time: { fontSize: 12, color: C.textSecondary },
  dot: {
    width: 8,
    height: 8,
    borderRadius: 4,
    backgroundColor: C.primary,
    marginTop: 8,
  },
  actionError: {
    fontSize: 14,
    color: C.error,
    backgroundColor: C.errorBackground,
    borderRadius: 12,
    padding: 12,
  },
});
