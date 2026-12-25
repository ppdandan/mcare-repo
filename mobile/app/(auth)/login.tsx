import { useRef, useState } from 'react';
import {
  Image,
  KeyboardAvoidingView,
  Platform,
  Pressable,
  ScrollView,
  StyleSheet,
  Text,
  TextInput,
  View,
} from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { Ionicons } from '@expo/vector-icons';
import { useRouter } from 'expo-router';
import { userFacingErrorMessage } from '@m-care/shared';
import { useAuth } from '@/lib/auth';
import { colors as C } from '@/theme';
import { Button, TextField } from '@/components/ui';

type Mode = 'password' | 'otp';
export default function LoginScreen() {
  const router = useRouter();
  const { signIn, signInWithOtp, verifyOtp, loading } = useAuth();
  const [mode, setMode] = useState<Mode>('password');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [otpCode, setOtpCode] = useState('');
  const [codeEmail, setCodeEmail] = useState('');
  const [error, setError] = useState<string | null>(null);
  const passRef = useRef<TextInput>(null);
  const otpRef = useRef<TextInput>(null);
  const cleanEmail = email.trim().toLowerCase();
  const codeSent = !!codeEmail && codeEmail === cleanEmail;
  const isValidEmail = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(cleanEmail);

  function changeMode(next: Mode) {
    setMode(next);
    setError(null);
    setOtpCode('');
    setCodeEmail('');
  }
  async function login() {
    if (loading) return;
    if (!isValidEmail || !password) {
      setError('Enter your email address and password.');
      return;
    }
    setError(null);
    try {
      await signIn(cleanEmail, password);
      router.replace('/(tabs)/home');
    } catch (err: unknown) {
      setError(
        userFacingErrorMessage(
          err,
          'We couldn’t sign you in. Check your details and try again.',
        ),
      );
    }
  }
  async function sendCode() {
    if (loading) return;
    if (!isValidEmail) {
      setError('Enter a valid email address.');
      return;
    }
    setError(null);
    try {
      await signInWithOtp(cleanEmail);
      setCodeEmail(cleanEmail);
      setOtpCode('');
      setTimeout(() => otpRef.current?.focus(), 100);
    } catch (err: unknown) {
      setError(
        userFacingErrorMessage(
          err,
          'We couldn’t send a sign-in code. Check your email address and try again.',
        ),
      );
    }
  }
  async function verify() {
    if (loading) return;
    if (!codeSent || !/^\d{6,8}$/.test(otpCode)) {
      setError(
        'Request a code for your email, then enter the code you received.',
      );
      return;
    }
    setError(null);
    try {
      await verifyOtp(cleanEmail, otpCode);
      router.replace('/(tabs)/home');
    } catch (err: unknown) {
      setError(
        userFacingErrorMessage(
          err,
          'We couldn’t verify that code. Request a new code and try again.',
        ),
      );
    }
  }

  return (
    <SafeAreaView style={s.safe}>
      <KeyboardAvoidingView
        behavior={Platform.OS === 'ios' ? 'padding' : 'height'}
        style={{ flex: 1 }}
      >
        <ScrollView
          contentContainerStyle={s.content}
          keyboardShouldPersistTaps="handled"
          showsVerticalScrollIndicator={false}
        >
          <View style={s.top}>
            <Pressable
              accessibilityRole="button"
              accessibilityLabel="Go back"
              onPress={() => router.back()}
              style={s.back}
            >
              <Ionicons name="arrow-back" size={22} color={C.primaryDark} />
            </Pressable>
            <View style={s.brand}>
              <Image
                source={require('../../assets/logo.png')}
                resizeMode="contain"
                style={s.logo}
              />
              <Text style={s.wordmark}>M-Care.</Text>
            </View>
          </View>
          <View style={s.intro}>
            <Text accessibilityRole="header" style={s.title}>
              Welcome back.
            </Text>
            <Text style={s.subtitle}>
              Sign in to manage your visits and access your health records.
            </Text>
          </View>
          <View style={s.panel}>
            <View style={s.switch}>
              {(['password', 'otp'] as Mode[]).map((item) => (
                <Pressable
                  key={item}
                  accessibilityRole="tab"
                  accessibilityState={{ selected: mode === item }}
                  disabled={loading}
                  onPress={() => changeMode(item)}
                  style={[s.tab, mode === item && s.tabActive]}
                >
                  <Ionicons
                    name={
                      item === 'password'
                        ? 'lock-closed-outline'
                        : 'mail-outline'
                    }
                    size={17}
                    color={mode === item ? C.primaryDark : C.textSecondary}
                  />
                  <Text style={[s.tabText, mode === item && s.tabTextActive]}>
                    {item === 'password' ? 'Password' : 'Email code'}
                  </Text>
                </Pressable>
              ))}
            </View>
            {error && (
              <View accessibilityRole="alert" style={s.feedbackError}>
                <Ionicons
                  name="alert-circle-outline"
                  size={21}
                  color={C.error}
                />
                <Text style={s.errorText}>{error}</Text>
              </View>
            )}
            <TextField
              label="Email address"
              value={email}
              onChangeText={(value) => {
                if (value.trim().toLowerCase() !== cleanEmail) {
                  setCodeEmail('');
                  setOtpCode('');
                }
                setEmail(value);
              }}
              autoCapitalize="none"
              autoCorrect={false}
              autoComplete="email"
              keyboardType="email-address"
              leadingIcon={
                <Ionicons
                  name="mail-outline"
                  color={C.textSecondary}
                  size={19}
                />
              }
              returnKeyType={mode === 'password' || codeSent ? 'next' : 'send'}
              onSubmitEditing={() =>
                mode === 'password'
                  ? passRef.current?.focus()
                  : codeSent
                    ? otpRef.current?.focus()
                    : void sendCode()
              }
              editable={!loading}
            />
            {mode === 'password' ? (
              <>
                <TextField
                  label="Password"
                  value={password}
                  onChangeText={setPassword}
                  inputRef={passRef}
                  autoCapitalize="none"
                  secureTextEntry={!showPassword}
                  autoCorrect={false}
                  autoComplete="current-password"
                  returnKeyType="go"
                  editable={!loading}
                  onSubmitEditing={login}
                  leadingIcon={
                    <Ionicons
                      name="lock-closed-outline"
                      size={19}
                      color={C.textSecondary}
                    />
                  }
                  trailing={
                    <Pressable
                      accessibilityRole="button"
                      accessibilityLabel={
                        showPassword ? 'Hide password' : 'Show password'
                      }
                      onPress={() => setShowPassword(!showPassword)}
                      style={s.eye}
                    >
                      <Ionicons
                        name={showPassword ? 'eye-off-outline' : 'eye-outline'}
                        size={22}
                        color={C.primary}
                      />
                    </Pressable>
                  }
                />
                <Pressable
                  accessibilityRole="link"
                  onPress={() => router.push('/(auth)/forgot-password')}
                  style={s.forgot}
                >
                  <Text style={s.link}>Forgot password?</Text>
                </Pressable>
                <Button onPress={login} disabled={loading} loading={loading}>
                  Sign in
                </Button>
              </>
            ) : codeSent ? (
              <>
                <View style={s.feedbackSuccess}>
                  <Ionicons
                    name="checkmark-circle-outline"
                    size={22}
                    color={C.success}
                  />
                  <Text style={s.successText}>
                    Check your email for the sign-in code.
                  </Text>
                </View>
                <TextField
                  label="One-time email code"
                  value={otpCode}
                  onChangeText={(value) => setOtpCode(value.replace(/\D/g, ''))}
                  inputRef={otpRef}
                  maxLength={8}
                  keyboardType="number-pad"
                  textContentType="oneTimeCode"
                  autoComplete="one-time-code"
                  returnKeyType="go"
                  onSubmitEditing={verify}
                  editable={!loading}
                  style={{ letterSpacing: 4, fontWeight: '700' }}
                />
                <Button onPress={verify} loading={loading} disabled={loading}>
                  Verify and sign in
                </Button>
                <Pressable
                  accessibilityRole="button"
                  disabled={loading}
                  onPress={sendCode}
                  style={s.resend}
                >
                  <Text style={s.link}>Resend code</Text>
                </Pressable>
              </>
            ) : (
              <>
                <Text style={s.hint}>
                  We'll send a one-time sign-in code to your registered email
                  address.
                </Text>
                <Button onPress={sendCode} loading={loading} disabled={loading}>
                  Send sign-in code
                </Button>
              </>
            )}
          </View>
          <View style={s.newPatient}>
            <Text style={s.hint}>New to M-Care?</Text>
            <Pressable
              accessibilityRole="link"
              onPress={() => router.push('/(auth)/register')}
              style={s.resend}
            >
              <Text style={s.link}>Create an account</Text>
            </Pressable>
          </View>
          <Pressable
            accessibilityRole="link"
            onPress={() => router.push('/privacy')}
            style={s.privacy}
          >
            <Ionicons
              name="shield-checkmark-outline"
              size={17}
              color={C.textSecondary}
            />
            <Text style={s.privacyText}>Privacy policy</Text>
          </Pressable>
        </ScrollView>
      </KeyboardAvoidingView>
    </SafeAreaView>
  );
}
const s = StyleSheet.create({
  safe: { flex: 1, backgroundColor: C.brandWash },
  content: {
    paddingHorizontal: 24,
    paddingTop: 14,
    paddingBottom: 26,
    flexGrow: 1,
    gap: 23,
  },
  top: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
  },
  back: {
    width: 48,
    height: 48,
    borderRadius: 24,
    alignItems: 'center',
    justifyContent: 'center',
    backgroundColor: C.background,
    borderWidth: 1,
    borderColor: C.border,
  },
  brand: { flexDirection: 'row', alignItems: 'center', gap: 7 },
  logo: { width: 27, height: 32 },
  wordmark: {
    fontSize: 22,
    fontWeight: '800',
    letterSpacing: -0.8,
    color: C.primaryDark,
  },
  intro: { gap: 9, marginTop: 12 },
  title: {
    fontSize: 42,
    lineHeight: 49,
    fontFamily: Platform.select({
      ios: 'Georgia',
      android: 'serif',
      default: 'serif',
    }),
    letterSpacing: -1.5,
    color: C.text,
  },
  subtitle: { fontSize: 16, lineHeight: 24, color: C.textSecondary },
  panel: {
    backgroundColor: C.background,
    borderWidth: 1,
    borderColor: C.border,
    borderRadius: 26,
    padding: 18,
    gap: 17,
  },
  switch: {
    flexDirection: 'row',
    gap: 5,
    backgroundColor: C.brandWash,
    padding: 4,
    borderRadius: 16,
  },
  tab: {
    flex: 1,
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'center',
    paddingHorizontal: 5,
    paddingVertical: 9,
    minHeight: 47,
    gap: 7,
    borderRadius: 13,
  },
  tabActive: {
    backgroundColor: C.background,
    borderWidth: 1,
    borderColor: C.border,
  },
  tabText: {
    color: C.textSecondary,
    fontWeight: '600',
    fontSize: 13,
    flexShrink: 1,
  },
  tabTextActive: { color: C.primaryDark, fontWeight: '700' },
  eye: {
    minHeight: 44,
    minWidth: 44,
    alignItems: 'center',
    justifyContent: 'center',
  },
  forgot: {
    alignSelf: 'flex-end',
    minHeight: 44,
    alignItems: 'flex-end',
    justifyContent: 'center',
    marginTop: -10,
  },
  link: { color: C.primaryDark, fontWeight: '700', fontSize: 14 },
  resend: { minHeight: 44, alignItems: 'center', justifyContent: 'center' },
  hint: { color: C.textSecondary, fontSize: 14, lineHeight: 22 },
  feedbackError: {
    flexDirection: 'row',
    gap: 8,
    backgroundColor: C.errorBackground,
    padding: 12,
    borderRadius: 13,
    alignItems: 'flex-start',
  },
  errorText: { color: C.error, flex: 1, fontSize: 14, lineHeight: 21 },
  feedbackSuccess: {
    flexDirection: 'row',
    gap: 8,
    backgroundColor: C.successBackground,
    padding: 12,
    borderRadius: 13,
    alignItems: 'flex-start',
  },
  successText: { color: C.success, flex: 1, fontSize: 14, lineHeight: 21 },
  newPatient: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    justifyContent: 'center',
    alignItems: 'center',
    gap: 8,
  },
  privacy: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'center',
    gap: 7,
    minHeight: 44,
    marginTop: 'auto',
  },
  privacyText: {
    fontSize: 13,
    color: C.textSecondary,
    textDecorationLine: 'underline',
  },
});
