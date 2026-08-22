import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';

/// Profil elevasi 2D realtime: kontur jalur (rekaman/GPX) + penanda posisi
/// user di sepanjang jalur + label kemiringan saat ini.
class ElevationProfile2D extends StatelessWidget {
  final List<GpxPoint> profile;
  final double? positionKm; // posisi user (km kumulatif di sepanjang jalur)
  final String slopeLabel; // mis. "Naik 12°" / "Turun 6°" / "Datar"
  final bool isDark;
  final VoidCallback? onClose;

  const ElevationProfile2D({
    super.key,
    required this.profile,
    this.positionKm,
    required this.slopeLabel,
    required this.isDark,
    this.onClose,
  });

  static double _haversineKm(
      double lat1, double lon1, double lat2, double lon2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLon = (lon2 - lon1) * math.pi / 180;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  /// Jarak kumulatif (km) tiap titik jalur.
  static List<double> cumulativeKm(List<GpxPoint> pts) {
    final d = <double>[0];
    for (var i = 1; i < pts.length; i++) {
      d.add(d[i - 1] +
          _haversineKm(pts[i - 1].latitude, pts[i - 1].longitude,
              pts[i].latitude, pts[i].longitude));
    }
    return d;
  }

  /// Kemiringan rata-rata pada ekor jalur (derajat, + naik / - turun).
  static double? slopeDegrees(List<GpxPoint> pts) {
    if (pts.length < 3) return null;
    final tail = pts.length > 25 ? pts.sublist(pts.length - 25) : pts;
    var hM = 0.0;
    var e0 = tail.first.elevation;
    var e1 = tail.last.elevation;
    if (e0 == null || e1 == null) return null;
    for (var i = 0; i < tail.length - 1; i++) {
      hM += _haversineKm(tail[i].latitude, tail[i].longitude,
              tail[i + 1].latitude, tail[i + 1].longitude) *
          1000;
    }
    if (hM < 3) return 0;
    return math.atan((e1 - e0) / hM) * 180 / math.pi;
  }

  /// Format label kemiringan dari derajat.
  static String formatSlopeLabel(double? deg) {
    if (deg == null) return '—';
    if (deg.abs() < 2) return 'Datar';
    return deg > 0 ? 'Naik ${deg.round()}°' : 'Turun ${(-deg).round()}°';
  }

  Color _slopeColor(String label) {
    if (label.startsWith('Turun')) return const Color(0xFFE5484D);
    if (label.startsWith('Naik')) return const Color(0xFFE86A33);
    return ThemeController.instance.theme.textSecondary;
  }

  @override
  Widget build(BuildContext context) {
    final t = ThemeController.instance.theme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.terrain, size: 13, color: t.accent),
            const SizedBox(width: 5),
            Text('PROFIL 2D REALTIME', style: t.labelCaps(size: 9)),
            const Spacer(),
            Text(slopeLabel,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: _slopeColor(slopeLabel))),
            if (onClose != null) ...[
              const SizedBox(width: 8),
              GestureDetector(
                onTap: onClose,
                child: Icon(Icons.close, size: 15, color: t.textSecondary),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: profile.length < 2
              ? Center(
                  child: Text(
                    'Rekam jalur atau impor GPX untuk melihat profil',
                    style: TextStyle(fontSize: 10.5, color: t.textSecondary),
                  ),
                )
              : CustomPaint(
                  size: Size.infinite,
                  painter: _ElevationPainter(
                      profile, positionKm, t, isDark),
                ),
        ),
      ],
    );
  }
}

class _ElevationPainter extends CustomPainter {
  final List<GpxPoint> profile;
  final double? positionKm;
  final AppTheme t;
  final bool isDark;

  _ElevationPainter(this.profile, this.positionKm, this.t, this.isDark);

  @override
  void paint(Canvas canvas, Size size) {
    final dist = ElevationProfile2D.cumulativeKm(profile);
    final total = dist.last;
    if (total <= 0 || size.width <= 0 || size.height <= 0) return;

    // Rentang elevasi (abaikan null, pakai baris kontur terdekat)
    var minE = double.infinity;
    var maxE = double.negativeInfinity;
    for (final p in profile) {
      final e = p.elevation;
      if (e == null) continue;
      if (e < minE) minE = e;
      if (e > maxE) maxE = e;
    }
    if (minE == double.infinity) return;
    final range = math.max(maxE - minE, 20.0);
    // Padding PIXEL (bukan meter!) — dulu tercampur satuan sehingga
    // kontur menggambar di luar card.
    final pad = math.max(6.0, size.height * 0.08);
    final top = pad;
    final bottom = size.height - pad;
    if (bottom <= top) return;

    final chartH = bottom - top;
    // Carry-forward elevasi valid terakhir (hindari titik null jadi
    // "terjun" ke nilai minimum)
    double? lastE;
    Offset pt(int i) {
      final x = dist[i] / total * size.width;
      final e = profile[i].elevation;
      if (e != null) lastE = e;
      final frac = ((e ?? lastE ?? minE) - minE) / range; // 0..1
      final y = bottom - frac * chartH;
      return Offset(x, y);
    }

    // Siluet terisi gradien
    final fill = Path()..moveTo(0, bottom);
    for (var i = 0; i < profile.length; i++) {
      final p = pt(i);
      fill.lineTo(p.dx, p.dy);
    }
    fill
      ..lineTo(size.width, bottom)
      ..close();
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          t.primary.withValues(alpha: isDark ? 0.55 : 0.35),
          t.primary.withValues(alpha: 0.06),
        ],
      ).createShader(Rect.fromLTWH(0, top, size.width, chartH));
    canvas.drawPath(fill, fillPaint);

    // Garis kontur
    final line = Path();
    for (var i = 0; i < profile.length; i++) {
      final p = pt(i);
      if (i == 0) {
        line.moveTo(p.dx, p.dy);
      } else {
        line.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(
        line,
        Paint()
          ..color = t.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);

    // Garis dasar
    canvas.drawLine(
        Offset(0, bottom),
        Offset(size.width, bottom),
        Paint()
          ..color = t.border
          ..strokeWidth = 1);

    // Penanda posisi user — MENEMPEL DI KURVA kontur (elevasi posisinya)
    final pos = positionKm;
    if (pos != null && pos >= 0 && total > 0) {
      final x = (pos / total).clamp(0.0, 1.0) * size.width;
      // Interpolasi y kurva pada jarak pos (antara dua titik terdekat)
      var y = pt(profile.length - 1).dy;
      for (var i = 0; i < dist.length - 1; i++) {
        if (pos >= dist[i] && pos <= dist[i + 1]) {
          final segLen = dist[i + 1] - dist[i];
          final t = segLen <= 0 ? 0.0 : (pos - dist[i]) / segLen;
          y = pt(i).dy + (pt(i + 1).dy - pt(i).dy) * t;
          break;
        }
      }
      // Garis tipis dari kurva turun ke dasar (referensi sumbu jarak)
      final drop = Paint()
        ..color = t.notification.withValues(alpha: 0.45)
        ..strokeWidth = 1;
      canvas.drawLine(Offset(x, y), Offset(x, bottom), drop);
      // Titik merah di ATAS kurva + halo putih biar jelas
      canvas.drawCircle(
          Offset(x, y), 6.5, Paint()..color = Colors.white.withValues(alpha: 0.85));
      canvas.drawCircle(
          Offset(x, y), 4, Paint()..color = t.notification);
    }
  }

  @override
  bool shouldRepaint(covariant _ElevationPainter old) =>
      old.profile != profile ||
      old.positionKm != positionKm ||
      old.t != t ||
      old.isDark != isDark;
}
