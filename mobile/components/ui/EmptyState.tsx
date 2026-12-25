import type { ReactNode } from 'react';
import { StyleSheet, Text, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { colors, radius, spacing, typography } from '@/theme';

export default function EmptyState({ title, description, children }: { title: string; description?: string; children?: ReactNode }) {
  return (
    <View accessibilityRole="summary" style={styles.container}>
      <View style={styles.icon}><Ionicons name="file-tray-outline" size={26} color={colors.primaryDark}/></View>
      <Text style={styles.title}>{title}</Text>
      {description ? <Text style={styles.description}>{description}</Text> : null}
      {children}
    </View>
  );
}

const styles = StyleSheet.create({
  container: { alignItems: 'center', gap: spacing.sm, padding: spacing.xl, backgroundColor: colors.background, borderColor: colors.border, borderWidth: 1, borderRadius: radius.xl, borderCurve: 'continuous' },
  icon: { width: 60, height: 60, borderRadius: 22, backgroundColor: colors.brandSoft, alignItems: 'center', justifyContent: 'center', marginBottom: spacing.sm },
  title: { ...typography.subhead, color: colors.text, fontWeight: '700', textAlign: 'center' },
  description: { ...typography.small, color: colors.textSecondary, textAlign: 'center' },
});

