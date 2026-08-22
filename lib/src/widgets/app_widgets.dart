import 'package:flutter/material.dart';

import '../theme.dart';

/// Komponen bersama design system "Jejak" — dipakai semua layar supaya
/// tampilan konsisten (kartu, header section, empty state, statistik).

/// Kartu standar: radius 20, border halus, bayangan lembut.
/// [hero] = kartu gradien utama (hutan), teks di atasnya harus putih.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final bool hero;
  final double radius;
  final Color? color;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.onTap,
    this.hero = false,
    this.radius = AppRadii.lg,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final t = ThemeController.instance.theme;
    final deco = hero
        ? BoxDecoration(
            // Kartu hero = warna SOLID (bukan gradien) — preferensi user
            // 2026-08-22: "card card jangan ada gradien, 1 warna aja".
            color: t.primary,
            borderRadius: BorderRadius.circular(radius),
            boxShadow: [
              BoxShadow(
                color: t.primary.withValues(alpha: 0.28),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          )
        : (color != null
            ? BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(color: t.border),
              )
            : t.cardDeco(radius: radius));
    return Container(
      margin: margin,
      decoration: deco,
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Header section: label kapital + garis aksen + opsional elemen kanan.
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const SectionHeader({
    super.key,
    required this.title,
    this.trailing,
    // Default menyisakan 20px kiri (pemakaian lama). Pemanggil bisa set
    // `padding` kiri = 0 kalau ingin teks sejajar dengan batas kartu
    // (konten sudah diberi padding oleh ListView induk).
    this.padding = const EdgeInsets.fromLTRB(20, 20, 20, 10),
  });

  @override
  Widget build(BuildContext context) {
    // Self-listening ke ThemeController: sering dipakai `const` (mis.
    // home_screen) — tanpa ini warna label tidak ikut berubah saat tema
    // berganti (const = instance identik = rebuild di-skip).
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) {
        final t = ThemeController.instance.theme;
        return Padding(
          padding: padding,
          child: Row(
            children: [
              Text(title.toUpperCase(), style: t.labelCaps(size: 11)),
              const SizedBox(width: 10),
              Expanded(
                child: Container(height: 1, color: t.border),
              ),
              if (trailing != null) ...[const SizedBox(width: 10), trailing!],
            ],
          ),
        );
      },
    );
  }
}

/// Empty state konsisten: ikon dalam lingkaran lembut + judul + keterangan.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    final t = ThemeController.instance.theme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: t.accent.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: t.accent, size: 32),
            ),
            const SizedBox(height: 18),
            Text(title,
                style: t.title(17), textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(message,
                style: TextStyle(
                    fontSize: 13, height: 1.4, color: t.textSecondary),
                textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

/// Statistik: label kapital kecil di atas + angka display tebal.
class StatTile extends StatelessWidget {
  final String value;
  final String label;
  final Color? valueColor;

  const StatTile({
    super.key,
    required this.value,
    required this.label,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final t = ThemeController.instance.theme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: t.labelCaps(size: 9.5)),
        const SizedBox(height: 3),
        Text(value,
            style: t.display(17, color: valueColor ?? t.text),
            maxLines: 1,
            overflow: TextOverflow.ellipsis),
      ],
    );
  }
}

/// Chip aksi ikon kecil (lingkaran berwarna lembut).
class IconChip extends StatelessWidget {
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  final double size;

  const IconChip({
    super.key,
    required this.icon,
    required this.color,
    this.onTap,
    this.size = 34,
  });

  @override
  Widget build(BuildContext context) {
    final t = ThemeController.instance.theme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color.withValues(alpha: t.isDark ? 0.18 : 0.12),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: color, size: size * 0.52),
      ),
    );
  }
}

/// Tombol utama pill (gradien hutan atau ember).
class PillButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool accent;
  final bool busy;

  const PillButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.accent = false,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final t = ThemeController.instance.theme;
    final bg = accent ? t.accent : t.primary;
    return GestureDetector(
      onTap: busy ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadii.pill),
        ),
        child: busy
            ? SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, color: Colors.white, size: 15),
                    const SizedBox(width: 5),
                  ],
                  Text(label,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700)),
                ],
              ),
      ),
    );
  }
}

/// Siluet pegunungan berlapis — dekorasi background modern (hero header,
/// empty state). Digambar dengan CustomPainter, tanpa gambar/aset.
class MountainBackdrop extends StatelessWidget {
  final double height;
  final List<Color> layers; // dari belakang (paling kecil) ke depan

  const MountainBackdrop({
    super.key,
    this.height = 120,
    required this.layers,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _MountainPainter(layers: layers)),
    );
  }
}

class _MountainPainter extends CustomPainter {
  final List<Color> layers;
  _MountainPainter({required this.layers});

  @override
  void paint(Canvas canvas, Size size) {
    for (var li = 0; li < layers.length; li++) {
      final paint = Paint()..color = layers[li];
      final path = Path()..moveTo(0, size.height);
      final n = 6 + li * 2; // makin depan makin banyak puncak (lebih detail)
      final baseY = size.height * (0.62 + li * 0.16);
      final amp = size.height * (0.42 - li * 0.10);
      for (var i = 0; i <= n; i++) {
        final x = size.width * i / n;
        if (i.isOdd) {
          // puncak: tinggi bervariasi deterministik (bukan seragam)
          final v = ((i * 7 + li * 13) % 10) / 10;
          path.lineTo(x, baseY - amp * (0.5 + v * 0.5));
        } else {
          path.lineTo(x, baseY);
        }
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MountainPainter oldDelegate) =>
      oldDelegate.layers != layers;
}
