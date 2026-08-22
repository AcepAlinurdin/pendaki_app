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
  final List<GpxPoint> points;
  final double routeSize;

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
    required this.points,
    this.routeSize = 50,
  });

  @override
  Widget build(BuildContext context) {
    return Screenshot(
      controller: controller,
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxWidth: 380),
        child: AspectRatio(
          aspectRatio: 1,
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
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'HIKING ADVENTURE',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 2,
                          ),
                        ),
                        Text(
                          date,
                          style: const TextStyle(
                            color: Color(0x80FFFFFF),
                            fontSize: 8,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 15),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _stat('DISTANCE', distance),
                              const SizedBox(height: 12),
                              _stat('AVG PACE', pace),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _stat('MAX ELEV', maxElev),
                              const SizedBox(height: 12),
                              _stat('DURATION', duration),
                            ],
                          ),
                        ),
                        if (points.length >= 2)
                          Padding(
                            padding: const EdgeInsets.only(left: 8, top: 8),
                            child: RouteSilhouette(
                              points: points,
                              color: const Color(0xFFFF9500),
                              size: routeSize,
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
          style: const TextStyle(
            color: Color(0x66FFFFFF),
            fontSize: 8,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
