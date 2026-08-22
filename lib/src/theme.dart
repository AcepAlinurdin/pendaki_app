import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Design system "Jejak" — outdoor editorial modern, high-tech.
/// Referensi tema: dark charcoal + aksen NEON LIME (hijau limau menyala),
/// bentuk pill/rounded besar, tipografi sans-serif tebal & minimal.
/// - Palet: hutan (primary), neon lime (accent), charcoal (background).
/// - Tipografi: angka display tebal (w800), label kapital renggang.
/// - Bentuk: kartu radius besar, pill radius 999, bayangan sangat halus.
/// - Semua layar memakai token di sini — ubah sekali, ikut semua.

class AppColors {
  static const Color primary = Color(0xFF1F5433); // hutan
  static const Color primaryDark = Color(0xFF123020); // hutan dalam
  static const Color accent = Color(0xFFBFF205); // neon limau (chartreuse)
  static const Color accentDark = Color(0xFF5E8B00); // limau dalam (teks di mode terang)
  static const Color success = Color(0xFF3FC24C);
  static const Color warning = Color(0xFFF5A524);
  static const Color notification = Color(0xFFE5484D);
}

class AppRadii {
  static const double sm = 12;
  static const double md = 18;
  static const double lg = 24;
  static const double pill = 999;
}

class AppSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double hero = 32;
}

class AppTheme {
  final Color background;
  final Color card;
  final Color text;
  final Color textSecondary;
  final Color border;
  final Color primary;
  final Color primaryDark;
  final Color accent;
  final Color success;
  final Color warning;
  final Color notification;
  final bool isDark;

  const AppTheme({
    required this.background,
    required this.card,
    required this.text,
    required this.textSecondary,
    required this.border,
    required this.primary,
    required this.primaryDark,
    required this.accent,
    required this.success,
    required this.warning,
    required this.notification,
    required this.isDark,
  });

  /// Gradien utama (hero card, CTA besar).
  LinearGradient get primaryGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [primary, primaryDark],
      );

  /// Dekorasi kartu standar: radius 20 + border halus + bayangan lembut.
  BoxDecoration cardDeco({double radius = AppRadii.lg}) => BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      );

  /// Label kapital kecil (micro-label di atas nilai).
  TextStyle labelCaps({double size = 10, Color? color}) => TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
        color: color ?? textSecondary,
      );

  /// Angka/nilai utama (display tebal, rapat).
  TextStyle display(double size, {Color? color}) => TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: size,
        fontWeight: FontWeight.w800,
        height: 1.05,
        letterSpacing: -0.5,
        color: color ?? text,
      );

  /// Judul kartu/layar.
  TextStyle title(double size) => TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: size,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: text,
      );
}

const AppTheme darkTheme = AppTheme(
  background: Color(0xFF090B08),
  card: Color(0xFF12160E),
  text: Color(0xFFF1F4EC),
  textSecondary: Color(0xFF9AA39A),
  border: Color(0xFF242A20),
  primary: AppColors.primary,
  primaryDark: AppColors.primaryDark,
  accent: AppColors.accent,
  success: AppColors.success,
  warning: AppColors.warning,
  notification: AppColors.notification,
  isDark: true,
);

const AppTheme lightTheme = AppTheme(
  background: Color(0xFFF3F5EF),
  card: Color(0xFFFFFFFF),
  text: Color(0xFF14180F),
  textSecondary: Color(0xFF6B7266),
  border: Color(0xFFDEE2D6),
  primary: AppColors.primary,
  primaryDark: AppColors.primaryDark,
  accent: AppColors.accentDark,
  success: AppColors.success,
  warning: AppColors.warning,
  notification: AppColors.notification,
  isDark: false,
);

/// ThemeProvider — padanan useTheme() dari ThemeContext.tsx.
/// Default dark (sama seperti RN: useState(true)).
class ThemeController extends ChangeNotifier {
  static final ThemeController instance = ThemeController._();

  ThemeController._() {
    _load();
  }

  bool _isDark = true;
  bool _userToggled = false;
  bool get isDark => _isDark;
  AppTheme get theme => _isDark ? darkTheme : lightTheme;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('settings_dark_mode');
      // Jangan timpa pilihan user yang baru saja di-toggle saat load
      // masih jalan (race async).
      if (!_userToggled && saved != null) {
        _isDark = saved == 'true';
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> toggle(bool value) async {
    _userToggled = true;
    _isDark = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('settings_dark_mode', value.toString());
    } catch (_) {}
  }
}
