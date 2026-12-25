import { useState } from 'react';
import {
  KeyboardAvoidingView,
  Platform,
  Pressable,
  ScrollView,
  StyleSheet,
  Text,
  View,
} from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { useRouter } from 'expo-router';
import { Ionicons } from '@expo/vector-icons';
import { userFacingErrorMessage } from '@m-care/shared';
import { useAuth } from '@/lib/auth';
import { colors as C } from '@/theme';
import { Button, TextField } from '@/components/ui';

export default function ForgotPasswordScreen() {
  const router = useRouter();
  const { resetPassword, loading } = useAuth();
  const [email, setEmail] = useState('');
  const [submitted, setSubmitted] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const handleSubmit = async () => {
    if (loading) return;
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim())) {
      setError('Enter a valid email address.');
      return;
    }
    setError(null);
    try {
      await resetPassword(email);
      setSubmitted(true);
    } catch (err: unknown) {
      setError(
        userFacingErrorMessage(
          err,
          'We couldn’t send the reset link. Check your connection and try again.',
        ),
      );
    }
  };
  return (
    <SafeAreaView style={s.safe}>
      <KeyboardAvoidingView
        behavior={Platform.OS === 'ios' ? 'padding' : 'height'}
        style={{ flex: 1 }}
      >
        <ScrollView
          contentContainerStyle={s.content}
          keyboardShouldPersistTaps="handled"
        >
          <Pressable
            accessibilityRole="button"
            accessibilityLabel="Back to sign in"
            onPress={() => router.replace('/(auth)/login')}
            style={s.back}
          >
            <Ionicons name="arrow-back" size={22} color={C.primaryDark} />
          </Pressable>
          <View style={s.icon}>
            <Ionicons
              name={submitted ? 'mail-open-outline' : 'key-outline'}
              size={32}
              color={C.primaryDark}
            />
          </View>
          <Text accessibilityRole="header" style={s.title}>
            {submitted ? 'Check your inbox.' : 'Reset your password.'}
          </Text>
          <Text style={s.subtitle}>
            {submitted
              ? 'If your email is registered, follow the instructions in your inbox to reset your password.'
              : 'Enter the email address associated with your M-Care account.'}
          </Text>
          <View style={s.panel}>
            {submitted ? (
              <>
                <Button onPress={() => router.replace('/(auth)/login')}>
                  Back to sign in
                </Button>
                <Pressable
                  accessibilityRole="button"
                  onPress={() => setSubmitted(false)}
                  style={s.link}
                >
                  <Text style={s.linkText}>Use a different email</Text>
                </Pressable>
              </>
            ) : (
              <>
                {error && (
                  <Text accessibilityRole="alert" style={s.error}>
                    {error}
                  </Text>
                )}
                <TextField
                  label="Email address"
                  value={email}
                  onChangeText={setEmail}
                  keyboardType="email-address"
                  autoCapitalize="none"
                  autoComplete="email"
                  autoCorrect={false}
                  onSubmitEditing={handleSubmit}
                />
                <Button
                  onPress={handleSubmit}
                  loading={loading}
                  disabled={loading}
                >
                  Send reset link
                </Button>
              </>
            )}
          </View>
        </ScrollView>
      </KeyboardAvoidingView>
    </SafeAreaView>
  );
}
const s = StyleSheet.create({
  safe: { flex: 1, backgroundColor: C.brandWash },
  content: { paddingHorizontal: 24, paddingVertical: 16, flexGrow: 1, gap: 18 },
  back: {
    width: 48,
    height: 48,
    borderRadius: 24,
    alignItems: 'center',
    justifyContent: 'center',
    borderWidth: 1,
    borderColor: C.border,
    backgroundColor: C.background,
  },
  icon: {
    width: 70,
    height: 70,
    alignItems: 'center',
    justifyContent: 'center',
    borderRadius: 24,
    backgroundColor: C.brandSoft,
    marginTop: 25,
  },
  title: {
    color: C.text,
    fontFamily: Platform.select({
      ios: 'Georgia',
      android: 'serif',
      default: 'serif',
    }),
    fontSize: 39,
    lineHeight: 46,
    letterSpacing: -1.3,
  },
  subtitle: { color: C.textSecondary, fontSize: 16, lineHeight: 24 },
  panel: {
    borderWidth: 1,
    borderColor: C.border,
    borderRadius: 24,
    padding: 20,
    gap: 17,
    backgroundColor: C.background,
  },
  error: {
    color: C.error,
    backgroundColor: C.errorBackground,
    padding: 12,
    borderRadius: 12,
    fontSize: 14,
    lineHeight: 21,
  },
  link: { minHeight: 44, justifyContent: 'center', alignItems: 'center' },
  linkText: { color: C.primary, fontSize: 14, fontWeight: '700' },
});
