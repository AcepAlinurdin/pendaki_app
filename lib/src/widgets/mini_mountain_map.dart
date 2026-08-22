import 'dart:convert';

import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:flutter/material.dart';

import '../services/mountain_pack.dart';
import '../services/mountains.dart';
import '../services/offline_tiles.dart';
import '../theme.dart';

/// Mini peta NON-INTERAKTIF dari sebuah gunung, dipakai di kartu Home
/// (\"peta terakhir dibuka\"). Bukan peta gunung penuh — cuma pratinjau
/// lokasi: kamera diam di gunung, semua gesture dimatikan, tanpa GPS /
/// kompas / 3D / layer DEM (yang paling berat).
///
/// Sumber tile: paket offline (file://) kalau SUDAH didownload gunung ini
/// → tampil tanpa internet; kalau belum, fallback ke OpenTopoMap online
/// biar kartu tetap kelihatan ada petanya. Tujuan pratinjau = cepat & ringan.
class MiniMountainMap extends StatefulWidget {
  final Mountain mountain;
  final double zoom;
  const MiniMountainMap({
    super.key,
    required this.mountain,
    this.zoom = 13,
  });

  @override
  State<MiniMountainMap> createState() => _MiniMountainMapState();
}

class _MiniMountainMapState extends State<MiniMountainMap> {
  String? _styleJson;

  @override
  void initState() {
    super.initState();
    _resolveStyle();
  }

  @override
  void didUpdateWidget(covariant MiniMountainMap old) {
    super.didUpdateWidget(old);
    // Kalau Home berpindah ke gunung lain (user buka peta gunung lain),
    // rebuild style tile & kamera untuk gunung baru.
    if (old.mountain.slug != widget.mountain.slug) {
      setState(() => _styleJson = null);
      _resolveStyle();
    }
  }

  /// Pilih sumber tile: paket offline kalau siap, kalau tidak pakai
  /// OpenTopoMap online supaya pratinjau selalu tampil.
  Future<void> _resolveStyle() async {
    var tiles = openTopoMapUrl;
    try {
      final status = await getMountainPackStatus(widget.mountain.slug);
      if (status.ready) {
        final topoDir = await mountainTopoDir(widget.mountain.slug);
        tiles = fileTileUrl(topoDir);
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _styleJson = jsonEncode({
        'version': 8,
        'sources': {
          'osm': {
            'type': 'raster',
            'tiles': [tiles],
            'tileSize': 256,
            'maxzoom': 16,
            'attribution': '© OpenTopoMap (CC-BY-SA)',
          },
        },
        'layers': [
          {
            'id': 'osm-layer',
            'type': 'raster',
            'source': 'osm',
            'minzoom': 0,
            'maxzoom': 16,
          },
        ],
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = ThemeController.instance.theme;
    return _styleJson == null
        ? Container(color: t.card)
        : MapLibreMap(
            // Key per gunung: kalau berganti gunung, map dibuat ulang
            // (kamera & style baru) — state lama tidak dipakai ulang.
            key: ValueKey('mini-map-${widget.mountain.slug}'),
            styleString: _styleJson!,
            initialCameraPosition: CameraPosition(
              target: LatLng(widget.mountain.lat, widget.mountain.lng),
              zoom: widget.zoom,
              tilt: 0,
            ),
            minMaxZoomPreference: const MinMaxZoomPreference(3, 15),
            // Non-interaktif: peta diam (user menjelajah via tap kartu).
            scrollGesturesEnabled: false,
            zoomGesturesEnabled: false,
            rotateGesturesEnabled: false,
            tiltGesturesEnabled: false,
            dragEnabled: false,
            doubleClickZoomEnabled: false,
            compassEnabled: false,
            logoEnabled: false,
            myLocationEnabled: false,
          );
  }
}
