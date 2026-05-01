import React, { useState, useEffect } from 'react';
import { StyleSheet, View, Text, TouchableOpacity, ScrollView, Switch, Alert, Share } from 'react-native';
import AsyncStorage from '@react-native-async-storage/async-storage';
import { useTheme } from '../utils/ThemeContext';
import { User, Bell, Shield, Moon, Info, ChevronRight, LogOut, Share2 } from 'lucide-react-native';

export default function SettingsScreen() {
  const { theme, isDark, toggleTheme } = useTheme();
  const [notifications, setNotifications] = useState(true);
  const [emergencyContact, setEmergencyContact] = useState('');

  useEffect(() => {
    loadSettings();
  }, []);

  const loadSettings = async () => {
    try {
      const nt = await AsyncStorage.getItem('settings_notifications');
      const ec = await AsyncStorage.getItem('settings_emergency_contact');
      if (nt !== null) setNotifications(JSON.parse(nt));
      if (ec !== null) setEmergencyContact(ec);
    } catch (e) {
      console.error('Failed to load settings');
    }
  };

  const toggleNotifications = async (value: boolean) => {
    setNotifications(value);
    await AsyncStorage.setItem('settings_notifications', JSON.stringify(value));
  };

  const handleEmergencyContact = () => {
    Alert.prompt(
      "Kontak Darurat",
      "Masukkan nomor HP untuk bantuan darurat (SOS):",
      [
        { text: "Batal", style: "cancel" },
        { 
          text: "Simpan", 
          onPress: async (number) => {
            if (number) {
              setEmergencyContact(number);
              await AsyncStorage.setItem('settings_emergency_contact', number);
            }
          } 
        }
      ],
      "plain-text",
      emergencyContact
    );
  };

  const handleLogout = () => {
    Alert.alert(
      "Keluar",
      "Apakah Anda yakin ingin keluar dari aplikasi?",
      [
        { text: "Batal", style: "cancel" },
        { text: "Ya, Keluar", onPress: () => console.log("User logged out") }
      ]
    );
  };

  const handleShareApp = async () => {
    try {
      await Share.share({
        message: 'Ayo mendaki bersama! Gunakan aplikasi Pendaki App untuk navigasi aman.',
      });
    } catch (error) {
      console.log(error);
    }
  };

  const SettingItem = ({ icon: Icon, title, value, isSwitch, onValueChange, onPress, subTitle }: any) => (
    <TouchableOpacity 
      style={[styles.settingItem, { backgroundColor: theme.card, borderColor: theme.border }]} 
      disabled={isSwitch}
      onPress={onPress}
    >
      <View style={styles.settingLeft}>
        <View style={[styles.iconContainer, { backgroundColor: isDark ? 'rgba(255, 107, 53, 0.1)' : 'rgba(255, 107, 53, 0.05)' }]}>
          <Icon color={theme.accent} size={20} />
        </View>
        <View>
          <Text style={[styles.settingTitle, { color: theme.text }]}>{title}</Text>
          {subTitle && <Text style={[styles.settingSubTitle, { color: theme.textSecondary }]}>{subTitle}</Text>}
        </View>
      </View>
      {isSwitch ? (
        <Switch
          value={value}
          onValueChange={onValueChange}
          trackColor={{ false: theme.border, true: theme.primary }}
          thumbColor={value ? theme.accent : '#f4f3f4'}
        />
      ) : (
        <ChevronRight color={theme.textSecondary} size={20} />
      )}
    </TouchableOpacity>
  );

  return (
    <ScrollView style={[styles.container, { backgroundColor: theme.background }]}>
      <View style={[styles.profileSection, { backgroundColor: theme.card, borderBottomColor: theme.border }]}>
        <View style={[styles.avatar, { backgroundColor: theme.primary }]}>
          <User color="#FFFFFF" size={40} />
        </View>
        <Text style={[styles.userName, { color: theme.text }]}>Pendaki Tangguh</Text>
        <Text style={[styles.userEmail, { color: theme.textSecondary }]}>pendaki@alam.com</Text>
      </View>

      <View style={styles.section}>
        <Text style={[styles.sectionTitle, { color: theme.textSecondary }]}>Preferensi</Text>
        <SettingItem 
          icon={Moon} 
          title="Mode Gelap (Hemat Baterai)" 
          isSwitch={true} 
          value={isDark}
          onValueChange={toggleTheme}
        />
        <SettingItem 
          icon={Bell} 
          title="Notifikasi Jalur" 
          isSwitch={true} 
          value={notifications}
          onValueChange={toggleNotifications}
        />
      </View>

      <View style={styles.section}>
        <Text style={[styles.sectionTitle, { color: theme.textSecondary }]}>Keamanan</Text>
        <SettingItem 
          icon={Shield} 
          title="Kontak Darurat" 
          subTitle={emergencyContact || "Belum diatur"}
          onPress={handleEmergencyContact}
        />
      </View>

      <View style={styles.section}>
        <Text style={[styles.sectionTitle, { color: theme.textSecondary }]}>Lainnya</Text>
        <SettingItem icon={Share2} title="Bagikan Aplikasi" onPress={handleShareApp} />
        <SettingItem icon={Info} title="Tentang Aplikasi" onPress={() => Alert.alert("Pendaki App", "Versi 1.0.0-vibe\nDibuat untuk keselamatan pendaki.")} />
      </View>

      <TouchableOpacity 
        style={[styles.logoutButton, { borderColor: theme.notification, backgroundColor: isDark ? 'rgba(255, 59, 48, 0.1)' : 'rgba(255, 59, 48, 0.05)' }]} 
        onPress={handleLogout}
      >
        <LogOut color={theme.notification} size={20} style={{ marginRight: 10 }} />
        <Text style={styles.logoutText}>Keluar Akun</Text>
      </TouchableOpacity>
      
      <Text style={[styles.versionText, { color: theme.textSecondary }]}>Build: 2024.04.30-stable</Text>
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
  },
  profileSection: {
    alignItems: 'center',
    padding: 30,
    borderBottomWidth: 1,
  },
  avatar: {
    width: 80,
    height: 80,
    borderRadius: 40,
    justifyContent: 'center',
    alignItems: 'center',
    marginBottom: 15,
  },
  userName: {
    fontSize: 20,
    fontWeight: 'bold',
  },
  userEmail: {
    fontSize: 14,
    marginTop: 5,
  },
  section: {
    marginTop: 25,
    paddingHorizontal: 20,
  },
  sectionTitle: {
    fontSize: 12,
    fontWeight: 'bold',
    textTransform: 'uppercase',
    marginBottom: 10,
    marginLeft: 5,
  },
  settingItem: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    padding: 15,
    borderRadius: 12,
    marginBottom: 8,
    borderWidth: 1,
  },
  settingLeft: {
    flexDirection: 'row',
    alignItems: 'center',
  },
  iconContainer: {
    width: 36,
    height: 36,
    borderRadius: 18,
    justifyContent: 'center',
    alignItems: 'center',
    marginRight: 15,
  },
  settingTitle: {
    fontSize: 16,
  },
  settingSubTitle: {
    fontSize: 12,
    marginTop: 2,
  },
  logoutButton: {
    margin: 30,
    padding: 15,
    borderRadius: 12,
    flexDirection: 'row',
    justifyContent: 'center',
    alignItems: 'center',
    borderWidth: 1,
  },
  logoutText: {
    color: '#FF3B30',
    fontWeight: 'bold',
    fontSize: 16,
  },
  versionText: {
    textAlign: 'center',
    fontSize: 12,
    marginBottom: 30,
  },
});
