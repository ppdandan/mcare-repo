import {
  Image,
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
import { colors as C } from '@/theme';

export default function WelcomeScreen() {
  const router = useRouter();
  return (
    <SafeAreaView style={s.safe}>
      <ScrollView
        contentContainerStyle={s.content}
        showsVerticalScrollIndicator={false}
      >
        <View style={s.brandRow}>
          <Text style={s.brand}>M-Care.</Text>
          <Text style={s.location}>ANGELES CITY</Text>
        </View>
        <View style={s.hero}>
          <View style={s.ringLarge} pointerEvents="none" />
          <View style={s.ringSmall} pointerEvents="none" />
          <View style={s.emblem}>
            <Image
              source={require('../../assets/logo.png')}
              resizeMode="contain"
              accessibilityLabel="M-Care logo"
              style={s.logo}
            />
          </View>
          <View style={s.heroCopy}>
            <Text style={s.eyebrow}>OB-GYNE CLINIC & ULTRASOUND</Text>
            <Text accessibilityRole="header" style={s.headline}>
              Care for every chapter.
            </Text>
            <Text style={s.heroSub}>
              A little more ease in your healthcare journey.
            </Text>
          </View>
        </View>
        <View style={s.details}>
          <View style={s.detail}>
            <Ionicons name="calendar-outline" color={C.primaryDark} size={21} />
            <Text style={s.detailText}>
              Find a clinic visit that fits your day.
            </Text>
          </View>
          <View style={s.detail}>
            <Ionicons name="folder-outline" color={C.primaryDark} size={21} />
            <Text style={s.detailText}>
              Keep your consultation records close.
            </Text>
          </View>
          <View style={s.detail}>
            <Ionicons
              name="chatbubble-ellipses-outline"
              color={C.primaryDark}
              size={21}
            />
            <Text style={s.detailText}>Stay in touch with the clinic.</Text>
          </View>
        </View>
        <View style={s.actions}>
          <Pressable
            accessibilityRole="button"
            accessibilityLabel="Sign in"
            onPress={() => router.push('/(auth)/login')}
            style={({ pressed }) => [s.primary, pressed && s.pressed]}
          >
            <Text style={s.primaryText}>Sign in</Text>
            <Ionicons name="arrow-forward" size={21} color="#FFFFFF" />
          </Pressable>
          <Pressable
            accessibilityRole="button"
            accessibilityLabel="Create a patient account"
            onPress={() => router.push('/(auth)/register')}
            style={({ pressed }) => [s.secondary, pressed && s.pressed]}
          >
            <Text style={s.secondaryText}>Create a patient account</Text>
          </Pressable>
          <Pressable
            accessibilityRole="link"
            onPress={() => router.push('/privacy')}
            style={s.privacy}
          >
            <Ionicons
              name="lock-closed-outline"
              size={15}
              color={C.textSecondary}
            />
            <Text style={s.privacyText}>Privacy policy</Text>
          </Pressable>
        </View>
      </ScrollView>
    </SafeAreaView>
  );
}
const s = StyleSheet.create({
  safe: { flex: 1, backgroundColor: C.brandWash },
  content: {
    flexGrow: 1,
    paddingHorizontal: 24,
    paddingTop: 16,
    paddingBottom: 16,
    gap: 22,
  },
  brandRow: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    gap: 12,
  },
  brand: {
    fontSize: 27,
    fontWeight: '800',
    letterSpacing: -1.4,
    color: C.primaryDark,
  },
  location: {
    fontSize: 10,
    fontWeight: '700',
    letterSpacing: 1.2,
    color: C.textSecondary,
  },
  hero: {
    backgroundColor: C.primaryDark,
    borderRadius: 32,
    padding: 26,
    gap: 24,
    overflow: 'hidden',
    position: 'relative',
    flexGrow: 1,
    justifyContent: 'space-between',
    minHeight: 325,
  },
  ringLarge: {
    position: 'absolute',
    width: 310,
    height: 310,
    borderRadius: 155,
    borderWidth: 1,
    borderColor: '#FFFFFF22',
    right: -115,
    top: -98,
  },
  ringSmall: {
    position: 'absolute',
    width: 250,
    height: 250,
    borderRadius: 125,
    borderWidth: 1,
    borderColor: '#FFFFFF22',
    right: -88,
    top: -70,
  },
  emblem: {
    alignSelf: 'flex-start',
    backgroundColor: '#FBF7F9',
    borderRadius: 56,
    width: 112,
    height: 112,
    alignItems: 'center',
    justifyContent: 'center',
  },
  logo: { width: 65, height: 79 },
  heroCopy: { gap: 12 },
  eyebrow: {
    color: '#F5D6E3',
    fontSize: 10,
    fontWeight: '700',
    letterSpacing: 1.15,
  },
  headline: {
    color: '#FFFFFF',
    fontFamily: Platform.select({
      ios: 'Georgia',
      android: 'serif',
      default: 'serif',
    }),
    fontSize: 43,
    lineHeight: 49,
    letterSpacing: -1.6,
  },
  heroSub: { color: '#FAEAF1', fontSize: 16, lineHeight: 24, maxWidth: 270 },
  details: { gap: 14, paddingHorizontal: 2 },
  detail: { flexDirection: 'row', alignItems: 'center', gap: 12 },
  detailText: { fontSize: 14, color: C.text, flex: 1, lineHeight: 21 },
  actions: { gap: 11 },
  primary: {
    minHeight: 56,
    paddingHorizontal: 18,
    paddingVertical: 13,
    borderRadius: 17,
    backgroundColor: C.primary,
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    gap: 10,
  },
  primaryText: { color: C.textOnPrimary, fontSize: 16, fontWeight: '700' },
  secondary: {
    minHeight: 54,
    paddingHorizontal: 18,
    paddingVertical: 13,
    borderRadius: 17,
    borderWidth: 1,
    borderColor: C.border,
    backgroundColor: C.background,
    alignItems: 'center',
    justifyContent: 'center',
  },
  secondaryText: {
    color: C.primaryDark,
    fontSize: 15,
    fontWeight: '700',
    textAlign: 'center',
  },
  pressed: { opacity: 0.74 },
  privacy: {
    flexDirection: 'row',
    justifyContent: 'center',
    alignItems: 'center',
    gap: 6,
    minHeight: 44,
  },
  privacyText: {
    color: C.textSecondary,
    fontSize: 13,
    textDecorationLine: 'underline',
  },
});
