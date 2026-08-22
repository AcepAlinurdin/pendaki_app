import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';
import '../widgets/app_widgets.dart';

/// Port dari src/screens/SettingsScreen.tsx
///
/// Rombak tampilan 2026-08-22: hero profile card (gradien hutan +
/// siluet gunung), pengaturan dikelompokkan dalam SATU kartu per section
/// (baris dipisah divider tipis — gaya daftar elegan), tombol keluar
/// bertinta merah lembut. LOGIKA tidak berubah — hanya presentasi.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final ThemeController theme = ThemeController.instance;
  String emergencyContact = '';
  String elevationSource = 'auto'; // gps | peta | auto

  @override
  void initState() {
    super.initState();
    loadSettings();
  }

  Future<void> loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ec = prefs.getString('settings_emergency_contact');
      final es = prefs.getString('elevation_source');
      if (!mounted) return;
      setState(() {
        if (ec != null) emergencyContact = ec;
        if (es != null) elevationSource = es;
      });
    } catch (_) {}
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
    // Layar harus REBUILD saat tema berubah — kalau tidak, toggle mode
    // gelap terlihat macet (tidak bisa dimatikan/nyalakan).
    return ListenableBuilder(
      listenable: theme,
      builder: (context, _) {
        final t = theme.theme;
        return Scaffold(
          backgroundColor: t.background,
          appBar: AppBar(
            backgroundColor: t.background,
            foregroundColor: t.text,
            elevation: 0,
            centerTitle: false,
            title: Text('Pengaturan', style: t.title(20)),
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 110),
              children: [
                _profileCard(t),
                _section(t, 'Preferensi', [
                  _settingRow(
                    t,
                    Icons.dark_mode_rounded,
                    'Mode Gelap',
                    subtitle: 'Hemat baterai di malam hari',
                    isSwitch: true,
                    value: theme.isDark,
                    onValueChange: (v) => theme.toggle(v),
                  ),
                  _settingRow(
                    t,
                    Icons.straighten_rounded,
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
                  _settingRow(
                    t,
                    Icons.shield_outlined,
                    'Kontak Darurat',
                    subtitle: emergencyContact.isEmpty
                        ? 'Belum diatur'
                        : emergencyContact,
                    onPress: handleEmergencyContact,
                  ),
                ]),
                _section(t, 'Lainnya', [
                  _settingRow(
                    t,
                    Icons.ios_share,
                    'Bagikan Aplikasi',
                    subtitle: 'Ajakin teman mendaki',
                    onPress: handleShareApp,
                  ),
                  _settingRow(
                    t,
                    Icons.info_outline_rounded,
                    'Tentang Aplikasi',
                    subtitle: 'Versi 1.0.0-vibe',
                    onPress: () => _showInfo('Pendaki App',
                        'Versi 1.0.0-vibe\nDibuat untuk keselamatan pendaki.'),
                  ),
                ]),
                _logoutButton(t),
                Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: Text(
                    'Build: 2024.04.30-stable',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: t.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ==== Kartu profil hero (gradien hutan + siluet gunung) ====
  Widget _profileCard(AppTheme t) {
    return AppCard(
      hero: true,
      padding: const EdgeInsets.all(20),
      margin: const EdgeInsets.only(top: 4),
      child: Stack(
        children: [
          Positioned(
            right: -16,
            bottom: -24,
            width: 190,
            child: MountainBackdrop(
              height: 110,
              layers: [
                Colors.white.withValues(alpha: 0.05),
                Colors.white.withValues(alpha: 0.09),
              ],
            ),
          ),
          Row(
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.16),
                  border: Border.all(
                      color: Colors.white.withValues(alpha: 0.35), width: 1.5),
                ),
                child: const Icon(Icons.person_rounded,
                    color: Colors.white, size: 32),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pendaki Tangguh',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Colors.white),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'pendaki@alam.com',
                      style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.white.withValues(alpha: 0.75)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==== Section: header label + SATU kartu berisi baris-baris setting ====
  Widget _section(AppTheme t, String title, List<Widget> rows) {
    final items = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) {
        items.add(Container(
          height: 1,
          margin: const EdgeInsets.only(left: 54),
          color: t.border,
        ));
      }
      items.add(rows[i]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: title),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: items),
        ),
      ],
    );
  }

  // ==== Baris setting elegan: IconChip + judul/subtitle + trailing ====
  Widget _settingRow(
    AppTheme t,
    IconData icon,
    String title, {
    String? subtitle,
    bool isSwitch = false,
    bool value = false,
    ValueChanged<bool>? onValueChange,
    VoidCallback? onPress,
  }) {
    return GestureDetector(
      // Seluruh row bisa diklik — satu-satunya handler untuk switch.
      // (Toggle-nya murni visual; tidak ada race gesture/rebuild tema.)
      onTap: isSwitch
          ? () => onValueChange?.call(!value)
          : onPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            IconChip(icon: icon, color: t.accent, size: 38),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: t.text)),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11.5, color: t.textSecondary)),
                    ),
                ],
              ),
            ),
            if (isSwitch)
              _toggleSwitch(t, value)
            else
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: t.textSecondary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.chevron_right_rounded,
                    size: 16, color: t.textSecondary),
              ),
          ],
        ),
      ),
    );
  }

  /// Toggle custom (bukan Material Switch) — murni visual, andal 100%.
  Widget _toggleSwitch(AppTheme t, bool value) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 46,
      height: 26,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: value
            ? t.accent
            : (t.isDark ? const Color(0xFF3A3A3C) : const Color(0xFFE5E5EA)),
        borderRadius: BorderRadius.circular(13),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 180),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: const [
              BoxShadow(color: Colors.black26, blurRadius: 4)
            ],
          ),
        ),
      ),
    );
  }

  Widget _logoutButton(AppTheme t) {
    return GestureDetector(
      onTap: handleLogout,
      child: Container(
        margin: const EdgeInsets.only(top: 28),
        padding: const EdgeInsets.symmetric(vertical: 15),
        decoration: BoxDecoration(
          color: t.notification.withValues(alpha: t.isDark ? 0.12 : 0.06),
          borderRadius: BorderRadius.circular(AppRadii.lg),
          border: Border.all(
              color: t.notification.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.logout_rounded, color: t.notification, size: 18),
            const SizedBox(width: 8),
            Text('Keluar Akun',
                style: TextStyle(
                    color: t.notification,
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5)),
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
