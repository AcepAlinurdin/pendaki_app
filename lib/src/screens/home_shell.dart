import 'package:flutter/material.dart';

import '../theme.dart';
import 'expense_group_list_screen.dart';
import 'home_screen.dart';
import 'mountain_list_screen.dart';
import 'settings_screen.dart';
import '../widgets/floating_animated_navbar.dart';

/// Port dari App.tsx — bottom tab navigator 4 tab: Home, Gunung, Patungan,
/// Pengaturan. Tab Home = beranda kurasi (sapaan + cuaca + kartu unggulan +
/// gunung populer + entri Patungan/Peralatan). Riwayat dipindah ke halaman
/// Gunung. Tab AI (Jejak AI) dihapus 2026-08-22 → diganti Patungan.
///
/// Navigasi: floating pill bar FLAT modern — aktif diberi pill lime solid
/// + ikon/label gelap (tanpa gradasi).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final ThemeController theme = ThemeController.instance;
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    // WAJIB: semua tab & navbar harus REBUILD saat tema berubah —
    // kalau tidak, halaman (mis. daftar gunung) tidak ikut gelap/terang
    // dan navbar tidak sesuai mode.
    return ListenableBuilder(
      listenable: theme,
      builder: (context, _) {
        final t = theme.theme;
        return _buildScaffold(t);
      },
    );
  }

  Widget _buildScaffold(AppTheme t) {
    // Navbar lebih lebar di layar normal (itemSize 54); layar sempit
    // (<380) pakai ukuran lama biar pill tidak overflow.
    final navItemSize =
        MediaQuery.sizeOf(context).width < 380 ? 48.0 : 54.0;
    final screens = [
      // PENTING: JANGAN const — instance identik membuat Flutter SKIP
      // rebuild saat tema berubah (halaman tidak ikut gelap/terang).
      HomeScreen(),
      MountainListScreen(),
      ExpenseGroupListScreen(),
      SettingsScreen(),
    ];
    return Scaffold(
      backgroundColor: t.background,
      // extendBody: body meluas sampai bawah, konten bisa scroll DI BAWAH
      // navbar kaca (kalau bottomNavigationBar, konten berhenti di atas
      // navbar dan efek transparan tidak terlihat).
      extendBody: true,
      body: Stack(
        children: [
          Positioned.fill(child: IndexedStack(index: _index, children: screens)),
          // Navbar melayang di atas konten, tengah bawah.
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom + 12,
              ),
              child: FloatingAnimatedNavbar(
                selectedIndex: _index,
                onItemSelected: (i) => setState(() => _index = i),
                itemSize: navItemSize,
                backgroundColor: t.card,
                items: const [
                  FloatingNavItem(icon: Icons.home, label: 'Home'),
                  FloatingNavItem(icon: Icons.landscape, label: 'Gunung'),
                  FloatingNavItem(
                    icon: Icons.group_outlined,
                    label: 'Patungan',
                  ),
                  FloatingNavItem(
                    icon: Icons.settings_outlined,
                    label: 'Pengaturan',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
