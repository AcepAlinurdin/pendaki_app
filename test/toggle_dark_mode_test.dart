import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jejak/src/screens/settings_screen.dart';
import 'package:jejak/src/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('toggle mode gelap bisa diklik bolak-balik (ON/OFF)',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController.instance;
    // reset ke default untuk determinisme
    theme.toggle(true);
    await tester.pumpWidget(MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();

    // Awal: ON (default true) — cek toggle visual ON (accent)
    expect(theme.isDark, true);

    // Klik row "Mode Gelap" → harus jadi OFF
    await tester.tap(find.text('Mode Gelap (Hemat Baterai)'));
    await tester.pumpAndSettle();
    expect(theme.isDark, false, reason: 'tap 1 harus mematikan dark mode');

    // Layar harus rebuild & toggle visual ikut berubah (bukan macet)
    final containerFinder = find.byType(AnimatedContainer);
    expect(containerFinder, findsWidgets);

    // Klik lagi → harus kembali ON
    await tester.tap(find.text('Mode Gelap (Hemat Baterai)'));
    await tester.pumpAndSettle();
    expect(theme.isDark, true, reason: 'tap 2 harus menghidupkan lagi');

    // Klik ketiga → OFF lagi (konsisten bolak-balik)
    await tester.tap(find.text('Mode Gelap (Hemat Baterai)'));
    await tester.pumpAndSettle();
    expect(theme.isDark, false, reason: 'tap 3 konsisten');

    // Pastikan tidak ada Material Switch tersisa di layar
    expect(find.byType(Switch), findsNothing);
  });
}
