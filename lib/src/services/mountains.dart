import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Bersihkan nama gunung dari literal \u2013 (en-dash) yang salah
/// escape di file JSON. Tampilkan sebagai en-dash proper.
String _sani(String raw) =>
    raw.replaceAll(r'\u2013', '–').replaceAll(r'\u2014', '—');

/// Model gunung dari assets/mountains.json (hasil scrape gunungbagging.com).
/// Katalog referensi: nama, ketinggian, provinsi, koordinat puncak.
class Mountain {
  final String slug;
  final String name;
  final double lat;
  final double lng;
  final int elevation;
  final String region;
  final bool pdf;

  const Mountain({
    required this.slug,
    required this.name,
    required this.lat,
    required this.lng,
    required this.elevation,
    required this.region,
    required this.pdf,
  });

  factory Mountain.fromJson(Map<String, dynamic> json) => Mountain(
        slug: json['slug'] as String,
        name: _sani(json['name'] as String),
        lat: (json['lat'] as num).toDouble(),
        lng: (json['lng'] as num).toDouble(),
        elevation: (json['elevation'] as num?)?.toInt() ?? 0,
        region: json['region'] as String? ?? '',
        pdf: json['pdf'] == true,
      );

  Map<String, dynamic> toJson() => {
        'slug': slug,
        'name': name,
        'lat': lat,
        'lng': lng,
        'elevation': elevation,
        'region': region,
        'pdf': pdf,
      };

  /// Setengah ukuran kotak area download di sekitar puncak.
  /// Gunung biasa: ~6.7 km radius (hanya sekitar gunung itu saja).
  /// Gunung sangat tinggi (>= 3500 m, jalur panjang): ~11 km radius.
  double get bboxHalf => elevation >= 3500 ? 0.10 : 0.06;
}

/// Kunci prefs untuk menyimpan gunung yang terakhir dibuka petanya.
const String _lastOpenedKey = 'last_opened_mountain';

/// Notifier LIVE dari gunung peta terakhir dibuka. [MountainMapScreen]
/// menulis saat map dibuka; [HomeScreen] mendengarkan (via listener)
/// sehingga kartu mini-peta-nya langsung ter-update tanpa perlu reload tab.
final ValueNotifier<Mountain?> lastOpenedMountainNotifier =
    ValueNotifier<Mountain?>(null);

/// Simpan gunung terakhir dibuka (dipanggil setiap kali peta gunung dibuka).
Future<void> saveLastOpenedMountain(Mountain m) async {
  lastOpenedMountainNotifier.value = m;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastOpenedKey, jsonEncode(m.toJson()));
  } catch (_) {}
}

/// Ambil gunung terakhir dibuka dari disk (dipakai saat cold start).
Future<Mountain?> lastOpenedMountain() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_lastOpenedKey);
    if (raw == null) return null;
    return Mountain.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
}

Future<List<Mountain>>? _cached;

Future<List<Mountain>> loadMountains() => _cached ??= _load();

Future<List<Mountain>> _load() async {
  final raw = await rootBundle.loadString('assets/mountains.json');
  final list = jsonDecode(raw) as List;
  final mountains = list
      .map((e) => Mountain.fromJson(e as Map<String, dynamic>))
      .toList();
  // Urut: provinsi (A-Z), lalu ketinggian (turun)
  mountains.sort((a, b) {
    final r = a.region.compareTo(b.region);
    if (r != 0) return r;
    return b.elevation.compareTo(a.elevation);
  });
  return mountains;
}

/// Gunung kustom (area peta bebas di luar katalog) — bisa di-rename
/// dan bisa ditandai titik puncaknya.
class MyArea {
  final String slug;
  final String name;
  final double lat;
  final double lng;
  final double? peakLat;
  final double? peakLng;
  const MyArea(
      {required this.slug,
      required this.name,
      required this.lat,
      required this.lng,
      this.peakLat,
      this.peakLng});

  bool get hasPeak => peakLat != null && peakLng != null;

  Map<String, dynamic> toJson() => {
        'slug': slug,
        'name': name,
        'lat': lat,
        'lng': lng,
        if (peakLat != null) 'peakLat': peakLat,
        if (peakLng != null) 'peakLng': peakLng,
      };

  factory MyArea.fromJson(Map<String, dynamic> j) => MyArea(
        slug: j['slug'] as String,
        name: _sani(j['name'] as String),
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        peakLat: (j['peakLat'] as num?)?.toDouble(),
        peakLng: (j['peakLng'] as num?)?.toDouble(),
      );

  MyArea copyWith({String? name, double? peakLat, double? peakLng}) =>
      MyArea(
        slug: slug,
        name: name ?? this.name,
        lat: lat,
        lng: lng,
        peakLat: peakLat ?? this.peakLat,
        peakLng: peakLng ?? this.peakLng,
      );
}

/// Grup gunung per provinsi (region).
class MountainGroup {
  final String region;
  final List<Mountain> mountains;
  const MountainGroup({required this.region, required this.mountains});
}

/// Kelompokkan daftar gunung per provinsi.
List<MountainGroup> groupByRegion(List<Mountain> mountains) {
  final map = <String, List<Mountain>>{};
  for (final m in mountains) {
    final region = m.region.isEmpty ? 'Indonesia' : m.region;
    map.putIfAbsent(region, () => []).add(m);
  }
  final groups = map.entries
      .map((e) => MountainGroup(region: e.key, mountains: e.value))
      .toList();
  groups.sort((a, b) => a.region.compareTo(b.region));
  return groups;
}
