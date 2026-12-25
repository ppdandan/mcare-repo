import React from 'react';
import { StyleSheet, View } from 'react-native';
import { Tabs } from 'expo-router';
import { Ionicons } from '@expo/vector-icons';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { colors as C } from '@/theme';

type IconName = React.ComponentProps<typeof Ionicons>['name'];
function TabIcon({ name, active, focused }: { name: IconName; active: IconName; focused: boolean }) {
  return <View style={[s.icon, focused && s.active]}><Ionicons name={focused ? active : name} size={23} color={focused ? C.primaryDark : C.textSecondary}/></View>;
}
export default function TabsLayout() {
  const insets = useSafeAreaInsets();
  const tab = (title: string, name: IconName, active: IconName) => ({
    title,
    tabBarIcon: ({ focused }: { focused: boolean }) => <TabIcon name={name} active={active} focused={focused}/>,
  });
  return (
    <Tabs screenOptions={{
      headerShown: false,
      tabBarActiveTintColor: C.primaryDark,
      tabBarInactiveTintColor: C.textSecondary,
      tabBarStyle: { backgroundColor: C.background, borderTopColor: C.borderLight, height: 66 + insets.bottom, paddingBottom: insets.bottom + 5, paddingTop: 5 },
      tabBarLabelStyle: { fontSize: 11, fontWeight: '600' },
    }}>
      <Tabs.Screen name="home" options={tab('Home','home-outline','home')}/>
      <Tabs.Screen name="appointments" options={tab('Visits','calendar-outline','calendar')}/>
      <Tabs.Screen name="book" options={tab('Book','add-circle-outline','add-circle')}/>
      <Tabs.Screen name="records" options={tab('Records','folder-outline','folder')}/>
      <Tabs.Screen name="profile" options={tab('Profile','person-outline','person')}/>
      <Tabs.Screen name="transactions" options={{ href: null }}/>
      <Tabs.Screen name="notifications" options={{ href: null }}/>
    </Tabs>
  );
}
const s = StyleSheet.create({
  icon: { width: 50, height: 32, borderRadius: 18, alignItems: 'center', justifyContent: 'center' },
  active: { backgroundColor: C.brandSoft },
});
