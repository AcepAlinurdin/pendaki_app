import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';

/// Port dari src/screens/SettingsScreen.tsx
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final ThemeController theme = ThemeController.instance;
  bool notifications = true;
  String emergencyContact = '';
  String e2bKey = '';
  String elevationSource = 'auto'; // gps | peta | auto

  @override
  void initState() {
    super.initState();
    loadSettings();
  }

  Future<void> loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final nt = prefs.getString('settings_notifications');
      final ec = prefs.getString('settings_emergency_contact');
      final ek = prefs.getString('e2b_api_key');
      final es = prefs.getString('elevation_source');
      if (!mounted) return;
      setState(() {
        if (nt != null) notifications = nt == 'true';
        if (ec != null) emergencyContact = ec;
        if (ek != null) e2bKey = ek;
        if (es != null) elevationSource = es;
      });
    } catch (_) {}
  }

  Future<void> toggleNotifications(bool value) async {
    setState(() => notifications = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('settings_notifications', value.toString());
  }

  Future<void> handleEmergencyContact() async {
    final result = await _promptText(
      'Kontak Darurat',
      'Masukkan nomor HP untuk bantuan darurat (SOS):',
      emergencyContact,
    );
    if (result != null && result.isNotEmpty) {
      setState(() => emergencyContact = result);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('settings_emergency_contact', result);
    }
  }

  Future<void> handleElevationSource() async {
    const labels = {
      'auto': 'Otomatis (peta, fallback GPS)',
      'gps': 'GPS (altimeter)',
      'peta': 'Peta (DEM, paling akurat)',
    };
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Sumber Ketinggian'),
        children: ['auto', 'gps', 'peta']
            .map((k) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, k),
                  child: Row(
                    children: [
                      Icon(
                        elevationSource == k
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        size: 18,
                        color: elevationSource == k
                            ? const Color(0xFF007AFF)
                            : Colors.grey,
                      ),
                      const SizedBox(width: 10),
                      Text(labels[k]!),
                    ],
                  ),
                ))
            .toList(),
      ),
    );
    if (result != null) {
      setState(() => elevationSource = result);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('elevation_source', result);
    }
  }

  Future<void> handleE2bKey() async {
    final result = await _promptText(
      'API Key E2B',
      'Masukkan API Key dari e2b.dev:',
      e2bKey,
    );
    if (result != null && result.isNotEmpty) {
      setState(() => e2bKey = result);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('e2b_api_key', result);
    }
  }

  Future<String?> _promptText(String title, String message, String initial) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(hintText: message),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('Simpan')),
        ],
      ),
    );
  }

  Future<void> handleLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keluar'),
        content: const Text('Apakah Anda yakin ingin keluar dari aplikasi?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Ya, Keluar')),
        ],
      ),
    );
    if (confirmed == true) {
      debugPrint('User logged out');
    }
  }

  Future<void> handleShareApp() async {
    try {
      await SharePlus.instance.share(ShareParams(
        text: 'Ayo mendaki bersama! Gunakan aplikasi Pendaki App untuk navigasi aman.',
      ));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final t = theme.theme;
    final isDark = theme.isDark;
    return Scaffold(
      backgroundColor: t.background,
      appBar: AppBar(
        backgroundColor: t.background,
        foregroundColor: t.text,
        elevation: 0,
        title: Text('Pengaturan',
            style: TextStyle(fontWeight: FontWeight.bold, color: t.text)),
      ),
      body: SafeArea(
        child: ListView(
          children: [
            // Profile
            Container(
              padding: const EdgeInsets.all(30),
              decoration: BoxDecoration(
                color: t.card,
                border: Border(bottom: BorderSide(color: t.border)),
              ),
              child: Column(
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: t.primary,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.person,
                        color: Colors.white, size: 40),
                  ),
                  const SizedBox(height: 15),
                  Text('Pendaki Tangguh',
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: t.text)),
                  const SizedBox(height: 5),
                  Text('pendaki@alam.com',
                      style:
                          TextStyle(fontSize: 14, color: t.textSecondary)),
                ],
              ),
            ),
            _section(t, 'Preferensi', [
              _settingItem(
                t,
                isDark,
                Icons.dark_mode,
                'Mode Gelap (Hemat Baterai)',
                isSwitch: true,
                value: isDark,
                onValueChange: (v) => theme.toggle(v),
              ),
              _settingItem(
                t,
                isDark,
                Icons.notifications,
                'Notifikasi Jalur',
                isSwitch: true,
                value: notifications,
                onValueChange: toggleNotifications,
              ),
              _settingItem(
                t,
                isDark,
                Icons.straighten,
                'Sumber Ketinggian',
                subtitle: elevationSource == 'gps'
                    ? 'GPS (altimeter)'
                    : elevationSource == 'peta'
                        ? 'Peta (DEM, paling akurat)'
                        : 'Otomatis (peta, fallback GPS)',
                onPress: handleElevationSource,
              ),
            ]),
            _section(t, 'Keamanan', [
              _settingItem(
                t,
                isDark,
                Icons.shield,
                'Kontak Darurat',
                subtitle: emergencyContact.isEmpty
                    ? 'Belum diatur'
                    : emergencyContact,
                onPress: handleEmergencyContact,
              ),
            ]),
            _section(t, 'AI & Integrasi', [
              _settingItem(
                t,
                isDark,
                Icons.key,
                'API Key E2B',
                subtitle: e2bKey.isEmpty
                    ? 'Belum diatur'
                    : '${e2bKey.length > 8 ? e2bKey.substring(0, 8) : e2bKey}...',
                onPress: handleE2bKey,
              ),
            ]),
            _section(t, 'Lainnya', [
              _settingItem(
                t,
                isDark,
                Icons.share,
                'Bagikan Aplikasi',
                onPress: handleShareApp,
              ),
              _settingItem(
                t,
                isDark,
                Icons.info_outline,
                'Tentang Aplikasi',
                onPress: () => _showInfo('Pendaki App',
                    'Versi 1.0.0-vibe\nDibuat untuk keselamatan pendaki.'),
              ),
            ]),
            GestureDetector(
              onTap: handleLogout,
              child: Container(
                margin: const EdgeInsets.all(30),
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  border: Border.all(color: t.notification),
                  borderRadius: BorderRadius.circular(12),
                  color: isDark
                      ? t.notification.withValues(alpha: 0.1)
                      : t.notification.withValues(alpha: 0.05),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.logout, color: t.notification, size: 20),
                    const SizedBox(width: 10),
                    const Text('Keluar Akun',
                        style: TextStyle(
                            color: Color(0xFFFF3B30),
                            fontWeight: FontWeight.bold,
                            fontSize: 16)),
                  ],
                ),
              ),
            ),
            Text('Build: 2024.04.30-stable',
                textAlign: TextAlign.center,
                style:
                    TextStyle(fontSize: 12, color: t.textSecondary)),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  Widget _section(AppTheme t, String title, List<Widget> children) {
    return Padding(
      padding: const EdgeInsets.only(top: 25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 25, bottom: 10),
            child: Text(
              title.toUpperCase(),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: t.textSecondary,
                letterSpacing: 0.5,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(children: children),
          ),
        ],
      ),
    );
  }

  Widget _settingItem(
    AppTheme t,
    bool isDark,
    IconData icon,
    String title, {
    String? subtitle,
    bool isSwitch = false,
    bool value = false,
    ValueChanged<bool>? onValueChange,
    VoidCallback? onPress,
  }) {
    return GestureDetector(
      onTap: isSwitch ? null : onPress,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: t.border),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: isDark
                    ? t.accent.withValues(alpha: 0.1)
                    : t.accent.withValues(alpha: 0.05),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: t.accent, size: 20),
            ),
            const SizedBox(width: 15),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 16, color: t.text)),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(subtitle,
                          style: TextStyle(
                              fontSize: 12, color: t.textSecondary)),
                    ),
                ],
              ),
            ),
            if (isSwitch)
              Switch(
                value: value,
                onChanged: onValueChange,
                trackColor: WidgetStateProperty.resolveWith((states) =>
                    states.contains(WidgetState.selected)
                        ? t.accent
                        : (isDark
                            ? const Color(0xFF3A3A3C)
                            : const Color(0xFFE5E5EA))),
                thumbColor: WidgetStateProperty.resolveWith(
                    (states) => Colors.white),
              )
            else
              Icon(Icons.chevron_right,
                  color: t.textSecondary, size: 20),
          ],
        ),
      ),
    );
  }

  void _showInfo(String title, String msg) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(title: Text(title), content: Text(msg)),
    );
  }
}
