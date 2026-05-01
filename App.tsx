import React from 'react';
import { NavigationContainer } from '@react-navigation/native';
import { createBottomTabNavigator } from '@react-navigation/bottom-tabs';
import { createNativeStackNavigator } from '@react-navigation/native-stack';
import { StatusBar } from 'expo-status-bar';
import { Map, ListChecks, Settings as SettingsIcon, History } from 'lucide-react-native';
import MapScreen from './src/screens/MapScreen';
import ChecklistScreen from './src/screens/ChecklistScreen';
import SettingsScreen from './src/screens/SettingsScreen';
import HistoryScreen from './src/screens/HistoryScreen';
import TripDetailScreen from './src/screens/TripDetailScreen';
import { ThemeProvider, useTheme } from './src/utils/ThemeContext';

const Tab = createBottomTabNavigator();
const Stack = createNativeStackNavigator();

function HistoryStack() {
  return (
    <Stack.Navigator screenOptions={{ headerShown: false }}>
      <Stack.Screen name="HistoryList" component={HistoryScreen} />
      <Stack.Screen name="TripDetail" component={TripDetailScreen} />
    </Stack.Navigator>
  );
}

function Navigation() {
  const { theme, isDark } = useTheme();

  return (
    <NavigationContainer>
      <StatusBar style={isDark ? "light" : "dark"} />
      <Tab.Navigator
        screenOptions={{
          headerStyle: {
            backgroundColor: theme.background,
            borderBottomColor: theme.border,
          },
          headerTintColor: theme.text,
          tabBarStyle: {
            backgroundColor: theme.card,
            borderTopColor: theme.border,
            paddingBottom: 5,
            height: 60,
          },
          tabBarActiveTintColor: theme.accent,
          tabBarInactiveTintColor: theme.textSecondary,
        }}
      >
        <Tab.Screen 
          name="Map" 
          component={MapScreen} 
          options={{
            title: 'Navigasi',
            tabBarIcon: ({ color, size }) => <Map color={color} size={size} />,
          }}
        />
        <Tab.Screen 
          name="HistoryTab" 
          component={HistoryStack} 
          options={{
            title: 'Riwayat',
            tabBarIcon: ({ color, size }) => <History color={color} size={size} />,
            headerShown: false,
          }}
        />
        <Tab.Screen 
          name="Checklist" 
          component={ChecklistScreen} 
          options={{
            title: 'Packing List',
            tabBarIcon: ({ color, size }) => <ListChecks color={color} size={size} />,
          }}
        />
        <Tab.Screen 
          name="Settings" 
          component={SettingsScreen} 
          options={{
            title: 'Pengaturan',
            tabBarIcon: ({ color, size }) => <SettingsIcon color={color} size={size} />,
          }}
        />
      </Tab.Navigator>
    </NavigationContainer>
  );
}

export default function App() {
  return (
    <ThemeProvider>
      <Navigation />
    </ThemeProvider>
  );
}
