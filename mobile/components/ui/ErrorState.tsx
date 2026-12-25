import { StyleSheet, Text, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import Button from './Button';
import { colors, radius, spacing, typography } from '@/theme';

export default function ErrorState({ title, message, onRetry, retryLabel = 'Retry' }: { title?: string; message: string; onRetry: () => void; retryLabel?: string }) {
  return (
    <View accessibilityRole="alert" style={styles.container}>
      <View style={styles.icon}><Ionicons name="alert-circle-outline" size={25} color={colors.error}/></View>
      {title ? <Text style={styles.title}>{title}</Text> : null}
      <Text style={styles.message}>{message}</Text>
      <Button variant="outline" onPress={onRetry}>{retryLabel}</Button>
    </View>
  );
}

const styles = StyleSheet.create({
  container: { alignItems: 'flex-start', gap: spacing.md, padding: spacing.lg, backgroundColor: colors.errorBackground, borderColor: colors.border, borderWidth: 1, borderRadius: radius.xl, borderCurve: 'continuous' },
  icon: { width: 48, height: 48, borderRadius: 16, backgroundColor: colors.background, alignItems: 'center', justifyContent: 'center' },
  title: { ...typography.subhead, color: colors.error, fontWeight: '700' },
  message: { ...typography.small, color: colors.text },
});

