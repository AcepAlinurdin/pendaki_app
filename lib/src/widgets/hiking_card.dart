import 'dart:io';

import 'package:flutter/material.dart';
import 'package:screenshot/screenshot.dart';

import '../models.dart';
import 'route_silhouette.dart';

/// Helper agar Image.file bisa menerima URI file (file://) maupun path polos.
class FileImageFallback {
  static File file(String uri) {
    final p = uri.startsWith('file://') ? uri.substring(7) : uri;
    return File(p);
  }
}

/// Port dari Hiking Card Flex versi React Native (ViewShot + ImageBackground
/// + overlay statistik + RouteSilhouette).
class HikingCard extends StatelessWidget {
  final ScreenshotController controller;
  final File imageFile;
  final String title;
  final String date;
  final String distance;
  final String pace;
  final String maxElev;
  final String duration;
  final String? elevGain; // kenaikan elevasi (ELEV+), opsional
  final String? avgSpeed; // kecepatan rata-rata, opsional
  final List<GpxPoint> points;
  final double routeSize;
  final double aspectRatio; // 1 = kotak, 4/3, 16/9, 3/4 (portrait)

  const HikingCard({
    super.key,
    required this.controller,
    required this.imageFile,
    required this.title,
    required this.date,
    required this.distance,
    required this.pace,
    required this.maxElev,
    required this.duration,
    this.elevGain,
    this.avgSpeed,
    required this.points,
    this.routeSize = 50,
    this.aspectRatio = 1,
  });

  /// Rasio lebar/tinggi >= 1.4 (mis. 16:9) → kartu pendek: overlay
  /// statistik dipadatkan (font & jarak lebih kecil) supaya tidak overflow.
  bool get _compact => aspectRatio >= 1.4;

  @override
  Widget build(BuildContext context) {
    return Screenshot(
      controller: controller,
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxWidth: 380),
        child: AspectRatio(
          aspectRatio: aspectRatio,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.file(imageFile, fit: BoxFit.cover),
              Container(
                alignment: Alignment.bottomCenter,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0x99000000)],
                  ),
                ),
                padding: EdgeInsets.all(_compact ? 12 : 20),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'HIKING ADVENTURE',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: _compact ? 9 : 11,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 2,
                          ),
                        ),
                        Text(
                          date,
                          style: TextStyle(
                            color: const Color(0x80FFFFFF),
                            fontSize: _compact ? 7 : 8,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: _compact ? 10 : 15),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _stat('DISTANCE', distance),
                              SizedBox(height: _compact ? 8 : 12),
                              _stat('AVG PACE', pace),
                              if (elevGain != null) ...[
                                SizedBox(height: _compact ? 8 : 12),
                                _stat('ELEV GAIN', elevGain!),
                              ],
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _stat('MAX ELEV', maxElev),
                              SizedBox(height: _compact ? 8 : 12),
                              _stat('DURATION', duration),
                              if (avgSpeed != null) ...[
                                SizedBox(height: _compact ? 8 : 12),
                                _stat('AVG SPEED', avgSpeed!),
                              ],
                            ],
                          ),
                        ),
                        if (points.length >= 2)
                          Padding(
                            padding: const EdgeInsets.only(left: 8, top: 8),
                            child: RouteSilhouette(
                              points: points,
                              color: const Color(0xFFFF9500),
                              size: _compact ? 40 : routeSize,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: const Color(0x66FFFFFF),
            fontSize: _compact ? 7 : 8,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: Colors.white,
            fontSize: _compact ? 16 : 22,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
