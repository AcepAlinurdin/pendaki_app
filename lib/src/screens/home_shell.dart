import 'package:flutter/material.dart';

import '../theme.dart';
import 'asisten_screen.dart';
import 'checklist_screen.dart';
import 'expense_group_list_screen.dart';
import 'history_screen.dart';
import 'mountain_list_screen.dart';
import 'settings_screen.dart';

/// Port dari App.tsx — bottom tab navigator 6 tab + stack History/Iuran.
/// Tab pertama: "Peta Gunung" (katalog gunung per provinsi + download peta
/// offline) — menggantikan peta navigasi global.
///
/// Navigasi: floating pill bar (design system Jejak) — aktif diberi
/// latar ember lembut + label tebal.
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
    // Responsif: HP kecil (< 360px) → navbar lebih ramping biar ikon
    // tidak meluber/berkedip saat animasi pindah tab.
    final smallPhone = MediaQuery.sizeOf(context).width < 360;
    final screens = [
      // PENTING: JANGAN const — instance identik membuat Flutter SKIP
      // rebuild saat tema berubah (halaman tidak ikut gelap/terang).
      MountainListScreen(),
      HistoryScreen(),
      ExpenseGroupListScreen(),
      ChecklistScreen(),
      AsistenScreen(),
      SettingsScreen(),
    ];
    final icons = [
      Icons.landscape_outlined,
      Icons.history,
      Icons.payments_outlined,
      Icons.checklist,
      Icons.smart_toy_outlined,
      Icons.settings_outlined,
    ];
    final activeIcons = [
      Icons.landscape,
      Icons.history,
      Icons.payments,
      Icons.checklist,
      Icons.smart_toy,
      Icons.settings,
    ];
    const titles = ['Gunung', 'Riwayat', 'Iuran', 'Packing', 'Asisten', 'Lainnya'];

    return Scaffold(
      backgroundColor: t.background,
      body: IndexedStack(index: _index, children: screens),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        child: Container(
          height: smallPhone ? 56 : 62,
          decoration: BoxDecoration(
            color: t.card,
            borderRadius: BorderRadius.circular(smallPhone ? 20 : 22),
            border: Border.all(color: t.border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: t.isDark ? 0.35 : 0.08),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              for (var i = 0; i < screens.length; i++)
                Expanded(
                  child: LayoutBuilder(
                    builder: (ctx, c) {
                      final compact = c.maxWidth < 54;
                      final active = _index == i;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _index = i),
                        // PENTING: pakai easeOutCubic (bukan easeOutBack) —
                        // easeOutBack overshoot >1 sehingga warna gradien/
                        // ikon "ngedip merah" saat animasi pindah tab.
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          margin: EdgeInsets.all(smallPhone ? 4 : 6),
                          decoration: BoxDecoration(
                            gradient: active
                                ? const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      AppColors.accent,
                                      Color(0xFFD9541F),
                                    ],
                                  )
                                : null,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: active
                                ? [
                                    BoxShadow(
                                      color: t.accent
                                          .withValues(alpha: 0.45),
                                      blurRadius: 10,
                                      offset: const Offset(0, 3),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                active ? activeIcons[i] : icons[i],
                                color: active ? Colors.white : t.textSecondary,
                                size: compact
                                    ? (smallPhone ? 17 : 19)
                                    : (smallPhone ? 19 : 21),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  titles[i],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: compact
                                        ? (smallPhone ? 7.5 : 8)
                                        : (smallPhone ? 8.5 : 9.5),
                                    fontWeight: FontWeight.w700,
                                    color:
                                        active ? Colors.white : t.textSecondary,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
