import { useEffect, useRef } from 'react';
import {
  AccessibilityInfo,
  ActivityIndicator,
  Animated,
  Image,
  StyleSheet,
  Text,
  View,
} from 'react-native';
import { Redirect } from 'expo-router';
import { useAuth } from '@/lib/auth';
import { colors as C } from '@/theme';
import { SafeAreaView } from 'react-native-safe-area-context';

export default function IndexScreen() {
  const { session, profile, loading } = useAuth();
  const opacity = useRef(new Animated.Value(1)).current;
  useEffect(() => {
    let disposed = false;
    let animation: Animated.CompositeAnimation | undefined;
    AccessibilityInfo.isReduceMotionEnabled()
      .then((reduced) => {
        if (disposed || reduced) return;
        opacity.setValue(0.75);
        animation = Animated.timing(opacity, {
          toValue: 1,
          duration: 280,
          useNativeDriver: true,
        });
        animation.start();
      })
      .catch(() => {});
    return () => {
      disposed = true;
      animation?.stop();
    };
  }, [opacity]);
  if (!loading) {
    return (
      <Redirect
        href={
          session && profile?.role === 'patient'
            ? '/(tabs)/home'
            : '/(auth)/welcome'
        }
      />
    );
  }
  return (
    <SafeAreaView style={s.safe}>
      <View style={s.content}>
        <Animated.View style={[s.brand, { opacity }]}>
          <View style={s.logoFrame}>
            <Image
              accessibilityLabel="M-Care logo"
              source={require('../assets/logo.png')}
              resizeMode="contain"
              style={s.logo}
            />
          </View>
          <Text style={s.title}>M-Care.</Text>
          <Text style={s.subtitle}>OB-GYNE CLINIC & ULTRASOUND</Text>
        </Animated.View>
        <View
          accessibilityRole="progressbar"
          accessibilityLabel="Loading your account"
          style={s.status}
        >
          <ActivityIndicator color={C.primary} />
          <Text style={s.statusText}>Connecting to M-Care</Text>
        </View>
      </View>
    </SafeAreaView>
  );
}
const s = StyleSheet.create({
  safe: { flex: 1, backgroundColor: C.brandWash },
  content: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
    padding: 24,
  },
  brand: { alignItems: 'center', gap: 10 },
  logoFrame: {
    width: 132,
    height: 132,
    borderRadius: 66,
    backgroundColor: C.background,
    borderWidth: 1,
    borderColor: C.border,
    alignItems: 'center',
    justifyContent: 'center',
    marginBottom: 6,
  },
  logo: { width: 78, height: 95 },
  title: {
    color: C.primaryDark,
    fontSize: 44,
    fontWeight: '800',
    letterSpacing: -2,
  },
  subtitle: {
    fontSize: 11,
    letterSpacing: 1,
    color: C.textSecondary,
    fontWeight: '700',
    textAlign: 'center',
  },
  status: {
    marginTop: 35,
    flexDirection: 'row',
    gap: 10,
    alignItems: 'center',
  },
  statusText: { color: C.textSecondary, fontSize: 13 },
});
