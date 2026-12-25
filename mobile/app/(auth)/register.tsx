import { useRef, useState } from 'react';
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
import { Ionicons } from '@expo/vector-icons';
import { useRouter } from 'expo-router';
import { manilaDateKey, userFacingErrorMessage } from '@m-care/shared';
import { useAuth } from '@/lib/auth';
import { colors as C } from '@/theme';
import { Button, TextField } from '@/components/ui';

const BLOOD_TYPES = [
  'O+',
  'O-',
  'A+',
  'A-',
  'B+',
  'B-',
  'AB+',
  'AB-',
  'Unknown',
];
type Step = 1 | 2 | 3;
const STEPS = ['Account', 'Your details', 'Consent'];
const validEmail = (value: string) =>
  /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value.trim());
function validBirthDate(value: string) {
  if (!value.trim()) return true;
  const date = value.trim();
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) return false;
  const parsed = new Date(date + 'T00:00:00Z');
  return (
    !Number.isNaN(parsed.getTime()) &&
    parsed.toISOString().slice(0, 10) === date &&
    date <= manilaDateKey()
  );
}

export default function RegisterScreen() {
  const router = useRouter();
  const { signUp, loading } = useAuth();
  const scroll = useRef<ScrollView>(null);
  const [step, setStep] = useState<Step>(1);
  const [fullName, setFullName] = useState('');
  const [email, setEmail] = useState('');
  const [phone, setPhone] = useState('');
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [dateOfBirth, setDateOfBirth] = useState('');
  const [address, setAddress] = useState('');
  const [emergencyContactName, setEmergencyContactName] = useState('');
  const [emergencyContactPhone, setEmergencyContactPhone] = useState('');
  const [bloodType, setBloodType] = useState('Unknown');
  const [allergies, setAllergies] = useState('');
  const [obstetricHistory, setObstetricHistory] = useState('');
  const [privacyConsent, setPrivacyConsent] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const changeStep = (next: Step) => {
    setError(null);
    setStep(next);
    scroll.current?.scrollTo({ y: 0, animated: false });
  };
  const accountError = () => {
    if (!fullName.trim()) return 'Enter your full name.';
    if (!validEmail(email)) return 'Enter a valid email address.';
    if (!phone.trim()) return 'Enter your mobile phone number.';
    if (password.length < 6)
      return 'Use at least 6 characters for your password.';
    if (password !== confirmPassword) return 'Your passwords do not match.';
    return null;
  };
  const showError = (message: string) => {
    setError(message);
    scroll.current?.scrollTo({ y: 0, animated: false });
  };
  const next = () => {
    if (step === 1) {
      const issue = accountError();
      if (issue) {
        showError(issue);
        return;
      }
      changeStep(2);
    } else if (step === 2) {
      if (!validBirthDate(dateOfBirth)) {
        showError(
          'Enter a valid date of birth in YYYY-MM-DD format, or leave it blank.',
        );
        return;
      }
      changeStep(3);
    }
  };
  const submit = async () => {
    if (loading) return;
    const issue = accountError();
    if (issue) {
      setStep(1);
      showError(issue);
      return;
    }
    if (!validBirthDate(dateOfBirth)) {
      setStep(2);
      showError('Enter a valid date of birth or leave it blank.');
      return;
    }
    if (!privacyConsent) {
      showError('Please read and accept the data privacy consent to register.');
      return;
    }
    setError(null);
    try {
      await signUp({
        email,
        password,
        fullName,
        phone,
        dateOfBirth: dateOfBirth.trim() || undefined,
        address: address.trim() || undefined,
        emergencyContactName: emergencyContactName.trim() || undefined,
        emergencyContactPhone: emergencyContactPhone.trim() || undefined,
        bloodType: bloodType === 'Unknown' ? undefined : bloodType,
        allergies: allergies.trim() || undefined,
        obstetricHistory: obstetricHistory.trim() || undefined,
        privacyConsent: true,
      });
      router.replace('/(auth)/login');
    } catch (err: unknown) {
      showError(
        userFacingErrorMessage(
          err,
          'We couldn’t create your account. Check your details and try again.',
        ),
      );
    }
  };
  const back = () =>
    step === 1 ? router.back() : changeStep((step - 1) as Step);

  return (
    <SafeAreaView style={s.safe}>
      <KeyboardAvoidingView
        behavior={Platform.OS === 'ios' ? 'padding' : 'height'}
        style={s.flex}
      >
        <View style={s.header}>
          <Pressable
            accessibilityRole="button"
            accessibilityLabel="Go back"
            disabled={loading}
            onPress={back}
            style={s.back}
          >
            <Ionicons name="arrow-back" size={22} color={C.primaryDark} />
          </Pressable>
          <Text style={s.stepNumber}>STEP {step} OF 3</Text>
          <Text style={s.wordmark}>M-Care.</Text>
        </View>
        <View style={s.track}>
          {STEPS.map((label, index) => (
            <View key={label} style={s.trackItem}>
              <View style={[s.trackLine, index + 1 <= step && s.trackActive]} />
              <Text
                style={[s.trackLabel, index + 1 === step && s.trackLabelActive]}
              >
                {label}
              </Text>
            </View>
          ))}
        </View>
        <ScrollView
          ref={scroll}
          contentContainerStyle={s.content}
          keyboardShouldPersistTaps="handled"
          showsVerticalScrollIndicator={false}
        >
          {error && (
            <View accessibilityRole="alert" style={s.error}>
              <Ionicons name="alert-circle-outline" size={21} color={C.error} />
              <Text style={s.errorText}>{error}</Text>
            </View>
          )}
          {step === 1 && (
            <>
              <Text accessibilityRole="header" style={s.title}>
                Let's get to know you.
              </Text>
              <Text style={s.subtitle}>
                Create your patient account using details we can use to contact
                you.
              </Text>
              <View style={s.form}>
                <TextField
                  label="Full name *"
                  value={fullName}
                  onChangeText={setFullName}
                  autoCapitalize="words"
                  autoComplete="name"
                />
                <TextField
                  label="Email address *"
                  value={email}
                  onChangeText={setEmail}
                  keyboardType="email-address"
                  autoCapitalize="none"
                  autoCorrect={false}
                  autoComplete="email"
                />
                <TextField
                  label="Mobile phone *"
                  value={phone}
                  onChangeText={setPhone}
                  keyboardType="phone-pad"
                  autoComplete="tel"
                />
                <TextField
                  label="Password * (minimum 6 characters)"
                  value={password}
                  onChangeText={setPassword}
                  secureTextEntry={!showPassword}
                  autoCapitalize="none"
                  autoCorrect={false}
                  autoComplete="new-password"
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
                <TextField
                  label="Confirm password *"
                  value={confirmPassword}
                  onChangeText={setConfirmPassword}
                  secureTextEntry={!showPassword}
                  autoCapitalize="none"
                  autoCorrect={false}
                  autoComplete="new-password"
                />
              </View>
              <Pressable
                accessibilityRole="link"
                onPress={() => router.push('/(auth)/login')}
                style={s.signIn}
              >
                <Text style={s.signInText}>Already registered? Sign in</Text>
              </Pressable>
            </>
          )}
          {step === 2 && (
            <>
              <Text accessibilityRole="header" style={s.title}>
                Your care details.
              </Text>
              <Text style={s.subtitle}>
                These details are optional. You can skip anything you're unsure
                about.
              </Text>
              <View style={s.form}>
                <TextField
                  label="Date of birth (YYYY-MM-DD)"
                  value={dateOfBirth}
                  onChangeText={setDateOfBirth}
                  placeholder="YYYY-MM-DD"
                  maxLength={10}
                />
                <TextField
                  label="Home address"
                  value={address}
                  onChangeText={setAddress}
                />
                <Text style={s.section}>Emergency contact</Text>
                <TextField
                  label="Name and relationship"
                  value={emergencyContactName}
                  onChangeText={setEmergencyContactName}
                />
                <TextField
                  label="Phone number"
                  value={emergencyContactPhone}
                  onChangeText={setEmergencyContactPhone}
                  keyboardType="phone-pad"
                />
                <Text style={s.section}>Health information</Text>
                <Text style={s.fieldLabel}>Blood type (if known)</Text>
                <View style={s.chips}>
                  {BLOOD_TYPES.map((type) => (
                    <Pressable
                      key={type}
                      accessibilityRole="button"
                      accessibilityState={{ selected: bloodType === type }}
                      accessibilityLabel={`Blood type ${type}`}
                      onPress={() => setBloodType(type)}
                      style={[s.chip, bloodType === type && s.chipActive]}
                    >
                      <Text
                        style={[
                          s.chipText,
                          bloodType === type && s.chipTextActive,
                        ]}
                      >
                        {type}
                      </Text>
                    </Pressable>
                  ))}
                </View>
                <TextField
                  label="Known drug or food allergies"
                  value={allergies}
                  onChangeText={setAllergies}
                  autoCorrect={false}
                />
                <TextField
                  label="Obstetric or gynecologic notes"
                  value={obstetricHistory}
                  onChangeText={setObstetricHistory}
                  multiline
                  numberOfLines={3}
                  autoCorrect={false}
                />
              </View>
            </>
          )}
          {step === 3 && (
            <>
              <Text accessibilityRole="header" style={s.title}>
                Your information, your choice.
              </Text>
              <Text style={s.subtitle}>
                Please review the data privacy consent before creating your
                account.
              </Text>
              <View style={s.consent}>
                <View style={s.consentIcon}>
                  <Ionicons
                    name="shield-checkmark-outline"
                    size={29}
                    color={C.primaryDark}
                  />
                </View>
                <Text style={s.section}>Data privacy consent (RA 10173)</Text>
                <Text style={s.consentBody}>
                  I hereby declare that I voluntarily give my consent to M-Care
                  OB-GYN Clinic & Ultrasound to collect, process, and securely
                  store my personal and sensitive health information strictly
                  for medical consultation, treatment scheduling, and patient
                  record management in accordance with the Philippine Data
                  Privacy Act of 2012.
                </Text>
                <Pressable
                  accessibilityRole="link"
                  onPress={() => router.push('/privacy')}
                  style={s.policy}
                >
                  <Text style={s.policyText}>Read the privacy policy</Text>
                  <Ionicons name="open-outline" size={16} color={C.primary} />
                </Pressable>
                <Pressable
                  accessibilityRole="checkbox"
                  accessibilityState={{ checked: privacyConsent }}
                  onPress={() => setPrivacyConsent(!privacyConsent)}
                  style={s.checkRow}
                >
                  <View style={[s.check, privacyConsent && s.checkActive]}>
                    {privacyConsent && (
                      <Ionicons name="checkmark" color="#FFFFFF" size={19} />
                    )}
                  </View>
                  <Text style={s.checkText}>
                    I have read and agree to the data privacy consent.
                  </Text>
                </Pressable>
              </View>
            </>
          )}
        </ScrollView>
        <View style={s.footer}>
          {step < 3 ? (
            <Button onPress={next} disabled={loading}>
              Continue
            </Button>
          ) : (
            <Button
              onPress={submit}
              loading={loading}
              disabled={loading || !privacyConsent}
            >
              Create patient account
            </Button>
          )}
        </View>
      </KeyboardAvoidingView>
    </SafeAreaView>
  );
}
const s = StyleSheet.create({
  safe: { flex: 1, backgroundColor: C.brandWash },
  flex: { flex: 1 },
  header: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
    paddingHorizontal: 24,
    paddingTop: 10,
    gap: 12,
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
  wordmark: {
    fontSize: 19,
    color: C.primaryDark,
    fontWeight: '800',
    letterSpacing: -0.7,
  },
  stepNumber: {
    fontSize: 11,
    fontWeight: '700',
    color: C.textSecondary,
    letterSpacing: 0.8,
  },
  track: {
    flexDirection: 'row',
    paddingHorizontal: 24,
    paddingVertical: 18,
    gap: 9,
  },
  trackItem: { flex: 1, gap: 7 },
  trackLine: { height: 4, borderRadius: 2, backgroundColor: C.brandSoft },
  trackActive: { backgroundColor: C.primary },
  trackLabel: { fontSize: 12, color: C.textSecondary },
  trackLabelActive: { fontWeight: '700', color: C.primaryDark },
  content: { paddingHorizontal: 24, paddingBottom: 26, gap: 13 },
  title: {
    color: C.text,
    fontFamily: Platform.select({
      ios: 'Georgia',
      android: 'serif',
      default: 'serif',
    }),
    fontSize: 35,
    lineHeight: 42,
    letterSpacing: -1,
  },
  subtitle: {
    color: C.textSecondary,
    fontSize: 15,
    lineHeight: 23,
    marginBottom: 9,
  },
  form: {
    gap: 17,
    backgroundColor: C.background,
    padding: 18,
    borderRadius: 24,
    borderWidth: 1,
    borderColor: C.border,
  },
  eye: {
    minHeight: 44,
    minWidth: 44,
    justifyContent: 'center',
    alignItems: 'center',
  },
  section: {
    color: C.primaryDark,
    fontWeight: '700',
    fontSize: 18,
    lineHeight: 24,
  },
  fieldLabel: { color: C.text, fontSize: 14, fontWeight: '600' },
  chips: { flexDirection: 'row', flexWrap: 'wrap', gap: 8, marginTop: -8 },
  chip: {
    borderWidth: 1,
    borderColor: C.border,
    borderRadius: 14,
    minHeight: 44,
    minWidth: 52,
    paddingHorizontal: 10,
    justifyContent: 'center',
    alignItems: 'center',
  },
  chipActive: { backgroundColor: C.primary, borderColor: C.primary },
  chipText: { color: C.text, fontSize: 14, fontWeight: '600' },
  chipTextActive: { color: C.textOnPrimary },
  signIn: { minHeight: 44, alignItems: 'center', justifyContent: 'center' },
  signInText: { color: C.primary, fontSize: 14, fontWeight: '700' },
  consent: {
    backgroundColor: C.background,
    borderWidth: 1,
    borderColor: C.border,
    borderRadius: 24,
    padding: 22,
    gap: 17,
  },
  consentIcon: {
    width: 58,
    height: 58,
    borderRadius: 29,
    alignItems: 'center',
    justifyContent: 'center',
    backgroundColor: C.brandSoft,
  },
  consentBody: { color: C.textSecondary, lineHeight: 24, fontSize: 15 },
  policy: { flexDirection: 'row', gap: 8, alignItems: 'center', minHeight: 44 },
  policyText: {
    color: C.primary,
    fontWeight: '700',
    textDecorationLine: 'underline',
    flexShrink: 1,
  },
  checkRow: {
    flexDirection: 'row',
    gap: 12,
    alignItems: 'flex-start',
    paddingTop: 14,
    borderTopWidth: 1,
    borderColor: C.border,
    minHeight: 48,
  },
  check: {
    height: 25,
    width: 25,
    borderRadius: 7,
    borderWidth: 1,
    borderColor: C.primary,
    alignItems: 'center',
    justifyContent: 'center',
  },
  checkActive: { backgroundColor: C.primary },
  checkText: { color: C.text, flex: 1, fontSize: 14, lineHeight: 22 },
  footer: {
    backgroundColor: C.background,
    borderTopWidth: 1,
    borderColor: C.borderLight,
    paddingHorizontal: 24,
    paddingVertical: 13,
  },
  error: {
    flexDirection: 'row',
    gap: 9,
    padding: 13,
    backgroundColor: C.errorBackground,
    borderRadius: 14,
  },
  errorText: { color: C.error, flex: 1, fontSize: 14, lineHeight: 21 },
});
