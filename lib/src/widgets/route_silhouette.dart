import 'package:flutter/material.dart';

import '../models.dart';

/// Port dari komponen RouteSilhouette versi React Native (SVG Polyline) —
/// digambar ulang pakai CustomPainter.
class RouteSilhouette extends StatelessWidget {
  final List<GpxPoint> points;
  final Color color;
  final double size;

  const RouteSilhouette({
    super.key,
    required this.points,
    required this.color,
    this.size = 50,
  });

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) return const SizedBox.shrink();
    return CustomPaint(
      size: Size(size, size),
      painter: _RouteSilhouettePainter(points, color, size),
    );
  }
}

class _RouteSilhouettePainter extends CustomPainter {
  final List<GpxPoint> points;
  final Color color;
  final double size;

  _RouteSilhouettePainter(this.points, this.color, this.size);

  @override
  void paint(Canvas canvas, Size canvasSize) {
    var minLat = points[0].latitude, maxLat = points[0].latitude;
    var minLon = points[0].longitude, maxLon = points[0].longitude;
    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLon) minLon = p.longitude;
      if (p.longitude > maxLon) maxLon = p.longitude;
    }
    final rLat = maxLat - minLat == 0 ? 0.00001 : maxLat - minLat;
    final rLon = maxLon - minLon == 0 ? 0.00001 : maxLon - minLon;
    final pad = size * 0.1;
    final dSize = size - pad * 2;

    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final x = pad + ((p.longitude - minLon) / rLon) * dSize;
      final y = pad + (1 - (p.latitude - minLat) / rLat) * dSize;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _RouteSilhouettePainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.color != color ||
      oldDelegate.size != size;
}
