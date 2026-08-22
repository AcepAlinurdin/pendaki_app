import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jejak/src/screens/settings_screen.dart';
import 'package:jejak/src/screens/home_shell.dart';
import 'package:jejak/src/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('toggle mode gelap — semua halaman & navbar sinkron',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController.instance;
    theme.toggle(true); // reset ke ON
    // Pump HomeShell (semua tab + navbar) — pakai pump bertahap karena
    // ada animasi berulang (spinner/hero) yang membuat pumpAndSettle hang.
    await tester.pumpWidget(const MaterialApp(home: HomeShell()));
    await tester.pump(const Duration(seconds: 1));

    // Navigasi ke tab Settings (index 5)
    await tester.tap(find.text('Lainnya'));
    await tester.pump(const Duration(seconds: 1));

    // Klik row Mode Gelap
    expect(theme.isDark, true);
    await tester.tap(find.text('Mode Gelap (Hemat Baterai)'));
    await tester.pump(const Duration(seconds: 1));
    expect(theme.isDark, false, reason: 'tap 1: dark mode MATI');

    // Kembali ke tab Gunung (index 0)
    await tester.tap(find.text('Gunung'));
    await tester.pump(const Duration(seconds: 1));
    // Halaman gunung harus rebuild dengan tema baru (terang)
    expect(theme.isDark, false);

    // Toggle lagi ke gelap
    await tester.tap(find.text('Lainnya'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Mode Gelap (Hemat Baterai)'));
    await tester.pump(const Duration(seconds: 1));
    expect(theme.isDark, true, reason: 'tap 2: dark mode HIDUP');

    // Kembali tab Gunung — harus gelap
    await tester.tap(find.text('Gunung'));
    await tester.pump(const Duration(seconds: 1));
    expect(theme.isDark, true);

    // Pastikan tidak ada Material Switch di mana pun
    expect(find.byType(Switch), findsNothing);
  });

  testWidgets('setting toggle ON/OFF 3 kali konsisten', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController.instance;
    theme.toggle(true);

    await tester.pumpWidget(MaterialApp(home: SettingsScreen()));
    await tester.pump(const Duration(seconds: 1));

    // ON → OFF
    await tester.tap(find.text('Mode Gelap (Hemat Baterai)'));
    await tester.pump(const Duration(seconds: 1));
    expect(theme.isDark, false);

    // OFF → ON
    await tester.tap(find.text('Mode Gelap (Hemat Baterai)'));
    await tester.pump(const Duration(seconds: 1));
    expect(theme.isDark, true);

    // ON → OFF
    await tester.tap(find.text('Mode Gelap (Hemat Baterai)'));
    await tester.pump(const Duration(seconds: 1));
    expect(theme.isDark, false);
  });
}