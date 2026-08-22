import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:geolocator/geolocator.dart';

import '../theme.dart';

/// Halaman Kompas: dial kompas + heading (arah) + ketinggian di bawah.
///
/// Heading diambil dari magnetometer (sensor perangkat). Ketinggian diambil
/// dari GPS (Geolocator). Kalau sensor tidak ada / izin ditolak, tampilkan
/// keterangan — jangan angka palsu.
class CompassScreen extends StatefulWidget {
  const CompassScreen({super.key});

  @override
  State<CompassScreen> createState() => _CompassScreenState();
}

class _CompassScreenState extends State<CompassScreen> {
  final ThemeController theme = ThemeController.instance;

  StreamSubscription<CompassEvent>? _compassSub;
  bool _hasSensor = true;
  double _heading = 0; // derajat dari utara magnetik (0-360)
  double _smoothed = 0; // heading halus (EMA) — anti jitter
  double? _altitude; // meter (mdpl)
  bool _locDenied = false;

  @override
  void initState() {
    super.initState();
    _startCompass();
    _loadAltitude();
  }

  @override
  void dispose() {
    _compassSub?.cancel();
    super.dispose();
  }

  void _startCompass() {
    try {
      final stream = FlutterCompass.events;
      if (stream == null) {
        if (mounted) setState(() => _hasSensor = false);
        return;
      }
      _compassSub = stream.listen((e) {
        final h = e.heading;
        if (h == null) {
          return; // sensor belum siap; tetap diam, jangan set heading 0/ngaco
        }
        final smoothed = _smoothHeading(h);
        if (mounted) {
          setState(() {
            _hasSensor = true;
            _heading = smoothed;
          });
        }
      });
    } catch (_) {
      if (mounted) setState(() => _hasSensor = false);
    }
  }

  /// Exponential moving average dengan penanganan wrap 0/360 SMA. Headings
  /// datang bergerak, jadi ambil short-path (jangan lompat 359° → 1°).
  double _smoothHeading(double raw) {
    var d = raw - _smoothed;
    while (d > 180) {
      d -= 360;
    }
    while (d < -180) {
      d += 360;
    }
    _smoothed = (_smoothed + d * 0.30) % 360;
    if (_smoothed < 0) _smoothed += 360;
    return _smoothed;
  }

  Future<void> _loadAltitude() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.whileInUse ||
          perm == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 12),
          ),
        );
        if (mounted) setState(() => _altitude = pos.altitude);
      } else {
        if (mounted) setState(() => _locDenied = true);
      }
    } catch (_) {
      if (mounted) setState(() => _locDenied = true);
    }
  }

  static const _dirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];

  int _sector(double d) {
    var a = d % 360;
    if (a < 0) a += 360;
    return ((a + 22.5) ~/ 45) % 8;
  }

  @override
  Widget build(BuildContext context) {
    final t = theme.theme;
    return Scaffold(
      backgroundColor: t.background,
      appBar: AppBar(
        backgroundColor: t.background,
        foregroundColor: t.text,
        elevation: 0,
        centerTitle: false,
        title: Text('Kompas', style: t.title(20)),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: _hasSensor ? _dial(t) : _noSensor(t),
                ),
              ),
              const SizedBox(height: 12),
              _headingCard(t),
              const SizedBox(height: 12),
              _altitudeCard(t),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dial(AppTheme t) {
    return AspectRatio(
      aspectRatio: 1,
      child: CustomPaint(
        painter: _CompassPainter(
          heading: _heading,
          tickColor: t.textSecondary,
          cardinalColor: t.text,
          northColor: AppColors.notification,
          accentColor: t.accent,
          bgColor: t.background,
        ),
      ),
    );
  }

  Widget _noSensor(AppTheme t) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.explore_off, color: t.textSecondary, size: 60),
        const SizedBox(height: 12),
        Text('Sensor magnetometer tidak tersedia',
            textAlign: TextAlign.center, style: TextStyle(color: t.textSecondary)),
      ],
    );
  }

  Widget _headingCard(AppTheme t) {
    final sector = _dirs[_sector(_heading)];
    final deg = _heading.round();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: t.cardDeco(radius: AppRadii.md),
      child: Row(
        children: [
          Icon(Icons.explore, color: t.accent, size: 26),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$deg°', style: t.display(28)),
              Text('Arah utara magnetik • $sector',
                  style: TextStyle(fontSize: 12, color: t.textSecondary)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _altitudeCard(AppTheme t) {
    final alt = _altitude?.round();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: t.cardDeco(radius: AppRadii.md),
      child: Row(
        children: [
          Icon(Icons.terrain, color: t.accent, size: 26),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(alt != null ? '$alt mdpl' : (_locDenied ? '-- mdpl' : '…'),
                  style: t.display(28)),
              Text(
                  alt != null
                      ? 'Ketinggian lokasi (GPS)'
                      : (_locDenied
                          ? 'Izin lokasi ditolak'
                          : 'Mengambil ketinggian…'),
                  style: TextStyle(fontSize: 12, color: t.textSecondary)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Menggambar dial kompas (ring + tick + huruf mata angin) dan jarum yang
/// berputar mengikuti heading. Huruf mata angin digambar via TextPainter
/// supaya tajam & ikut tema.
class _CompassPainter extends CustomPainter {
  final double heading;
  final Color tickColor;
  final Color cardinalColor;
  final Color northColor;
  final Color accentColor;
  final Color bgColor;

  const _CompassPainter({
    required this.heading,
    required this.tickColor,
    required this.cardinalColor,
    required this.northColor,
    required this.accentColor,
    required this.bgColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - 8;

    // Lingkaran luar
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = accentColor.withValues(alpha: 0.5);
    canvas.drawCircle(center, radius, ring);

    // Tick marks (60 = setiap 6 derajat)
    final tick = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 0; i < 60; i++) {
      final a = i * 6 * math.pi / 180;
      final isMajor = i % 5 == 0;
      tick.color = isMajor ? cardinalColor : tickColor;
      final r1 = radius - (isMajor ? 12 : 6);
      final r2 = radius - 2;
      final p1 = center + Offset(math.cos(a), math.sin(a)) * r1;
      final p2 = center + Offset(math.cos(a), math.sin(a)) * r2;
      canvas.drawLine(p1, p2, tick);
    }

    // Huruf mata angin (N atas merah, E/S/W abu)
    _drawDir(canvas, center, radius, 'N', northColor);
    _drawDir(canvas, center, radius, 'E', cardinalColor);
    _drawDir(canvas, center, radius, 'S', cardinalColor);
    _drawDir(canvas, center, radius, 'W', cardinalColor);

    // Jarum menunjuk utara (berputar berlawanan heading)
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-heading * math.pi / 180);
    final needleLen = radius * 0.62;
    final north = Path()
      ..moveTo(0, -needleLen)
      ..lineTo(-8, 0)
      ..lineTo(8, 0)
      ..close();
    canvas.drawPath(north, Paint()..color = northColor);
    final south = Path()
      ..moveTo(0, needleLen)
      ..lineTo(-8, 0)
      ..lineTo(8, 0)
      ..close();
    canvas.drawPath(
        south, Paint()..color = cardinalColor.withValues(alpha: 0.4));
    canvas.restore();

    // Pivot / aksen tengah
    canvas.drawCircle(center, 7, Paint()..color = accentColor);
    canvas.drawCircle(center, 3, Paint()..color = bgColor);
  }

  void _drawDir(Canvas canvas, Offset center, double radius, String ch,
      Color color) {
    final painter = TextPainter(
      text: TextSpan(
        text: ch,
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    // Posisi kartu: N = -90° (atas), E = 0° (kanan), S = +90°, W = 180°.
    final ang = switch (ch) {
      'N' => -math.pi / 2,
      'E' => 0.0,
      'S' => math.pi / 2,
      _ => math.pi,
    };
    final pos = Offset(center.dx + math.cos(ang) * (radius - 24),
        center.dy + math.sin(ang) * (radius - 24));
    painter.paint(
      canvas,
      pos - Offset(painter.width / 2, painter.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _CompassPainter old) =>
      old.heading != heading || old.northColor != northColor;
}
