import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:math' show Point;
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:screenshot/screenshot.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../models.dart';
import '../services/gpx_parser.dart';
import '../services/mountain_pack.dart';
import '../services/mountains.dart';
import '../services/offline_tiles.dart';
import '../services/weather.dart';
import '../theme.dart';
import '../widgets/elevation_profile_2d.dart';
import '../widgets/hiking_card.dart';

/// Viewer peta gunung OFFLINE: baca tile lokal (file://) hasil download paket.
/// Tanpa internet sama sekali. Ada mode 3D (DEM lokal) + rekam perjalanan
/// (hasilnya masuk ke Riwayat, sama seperti Navigasi dulu).
/// Untuk gunung kustom ([customArea]): bisa menandai titik puncak.
class MountainMapScreen extends StatefulWidget {
  final Mountain mountain;
  final MyArea? customArea;
  final void Function(double lat, double lng)? onPeakSet;
  const MountainMapScreen(
      {super.key,
      required this.mountain,
      this.customArea,
      this.onPeakSet});

  @override
  State<MountainMapScreen> createState() => _MountainMapScreenState();
}

class _MountainMapScreenState extends State<MountainMapScreen> {
  final ThemeController theme = ThemeController.instance;
  final ScreenshotController _shotController = ScreenshotController();

  MapLibreMapController? _mapController;
  StreamSubscription<Position>? _posSub;
  StreamSubscription<MagnetometerEvent>? _magSub;
  Timer? _ticker;

  Position? currentLoc;
  bool _recordingRef = false;
  bool activeRecording = false;
  bool _routeAlertsOn = true; // preferensi "Notifikasi Jalur"
  DateTime? _lastOffRouteAlert;
  List<GpxPoint> fullPath = [];
  int timer = 0;
  double distanceKm = 0;
  double elevationGain = 0;

  bool showSummaryModal = false;
  String? flexImage;

  String? _topoUrl;
  String? _demDirPath;
  String? _demUrl; // URL tile DEM lokal (terrarium)
  bool _view3D = false; // mode 3D: kamera miring 60°, atur dengan jari
  Map<String, dynamic>? _style;

  // Kompas & ketinggian
  bool compassMode = false;
  double _bearing = 0;
  double? _elevation;
  String _elevSource = 'auto'; // gps | peta | auto (dari Pengaturan)
  final Map<String, img.Image> _demTileCache = {};

  // Penanda (flag/waypoint)
  List<Waypoint> _waypoints = [];
  MyArea? _area; // gunung kustom (kalau dibuka dari "Gunung Kustom")

  // Jalur GPX impor (jalur orang lain, tersimpan offline per gunung)
  List<GpxPoint>? importedPath; // versi tampilan (downsampled, maks 3000)
  List<GpxPoint>? importedPathFull; // versi FULL untuk jarak & snapping
  List<Waypoint> importedWaypoints = [];
  String? importedName;
  bool showImported = true;
  bool _importingGpx = false;

  // Cuaca (di-download bersama paket peta, offline)
  MountainWeather? _weather;
  bool _loadingWeather = false;

  // Mode tandai puncak MANUAL (ketuk peta) untuk gunung kustom
  bool _peakManualMode = false;
  bool _showProfile2D = false; // panel profil elevasi 2D realtime

  // Info "berapa meter lagi ke puncak" (jarak + sisa naik elevasi)
  double? _summitElevCache;

  @override
  void initState() {
    super.initState();
    // Catat gunung ini sebagai "peta terakhir dibuka" (dipakai Home utk
    // kartu mini-peta). Fire-and-forget — tidak perlu menunggu selesai.
    saveLastOpenedMountain(widget.mountain);
    _area = widget.customArea;
    _loadElevSource();
    _loadRouteAlertPref();
    _setup();
    _initGps();
    _initMag();
  }

  /// Baca preferensi "Notifikasi Jalur" (peringatan keluar jalur saat
  /// merekam). Default aktif.
  Future<void> _loadRouteAlertPref() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getString('settings_notifications');
      _routeAlertsOn = v != 'false';
    } catch (_) {}
  }

  Future<void> _loadElevSource() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getString('elevation_source');
      if (v != null && mounted) setState(() => _elevSource = v);
    } catch (_) {}
  }

  Future<void> _setup() async {
    final topoDir = await mountainTopoDir(widget.mountain.slug);
    final demDir = await mountainDemDir(widget.mountain.slug);
    if (!mounted) return;
    setState(() {
      _topoUrl = fileTileUrl(topoDir);
      _demUrl = fileTileUrl(demDir);
      _demDirPath = demDir;
      _style = {
        'version': 8,
        'sources': {
          'osm': {
            'type': 'raster',
            'tiles': [_topoUrl],
            'tileSize': 256,
            'maxzoom': 17,
            'attribution': '© OpenTopoMap (CC-BY-SA)',
          },
          // Sumber elevasi SRTM (terrarium) — dipakai layer hillshade
          // biar relief gunung tampak 3D (data sudah ada di paket).
          'dem': {
            'type': 'raster-dem',
            'tiles': [_demUrl],
            'tileSize': 256,
            'maxzoom': 13,
            'encoding': 'terrarium',
          },
        },
        'layers': [
          {
            'id': 'osm-layer',
            'type': 'raster',
            'source': 'osm',
            'minzoom': 0,
            'maxzoom': 17,
          },
          {
            'id': 'dem-hillshade',
            'type': 'hillshade',
            'source': 'dem',
            'minzoom': 9,
            'maxzoom': 15,
            'layout': {'visibility': 'none'},
            'paint': {
              // Exaggeration tinggi + transparan: relief menonjol TAPI peta
              // topo (kontur & label) tetap terlihat — bukan gepeng/cuci.
              'hillshade-exaggeration': 2.0,
              'hillshade-opacity': 0.55,
              'hillshade-shadow-color': '#1E3528',
              'hillshade-highlight-color': '#FFF4DA',
              'hillshade-accent-color': '#1F5433',
            },
          },
        ],
      };
    });
    _loadImportedGpx();
    _loadWeather();
    _loadSummitElev();
  }

  /// Muat prakiraan cuaca paket gunung ini (offline), lalu OTOMATIS coba
  /// perbarui ke data terbaru kalau ada sinyal. Gagal/offline → data lama
  /// (yang tersimpan) tetap dipakai — tidak ditimpa.
  Future<void> _loadWeather() async {
    final w = await loadWeather(widget.mountain.slug);
    if (!mounted) return;
    setState(() => _weather = w);
    // Auto-refresh diam-diam: refreshWeather mengembalikan null kalau
    // jaringan/API gagal (data lama tetap utuh di disk & layar).
    final fresh = await refreshWeather(
        widget.mountain.slug, widget.mountain.lat, widget.mountain.lng);
    if (!mounted) return;
    if (fresh != null) setState(() => _weather = fresh);
  }

  /// Muat jalur GPX impor yang tersimpan di paket gunung ini (offline).
  Future<void> _loadImportedGpx() async {
    try {
      final dir = await mountainPackDir(widget.mountain.slug);
      final f = File('$dir${Platform.pathSeparator}jalur.gpx');
      if (!f.existsSync()) return;
      final data = parseGpx(await f.readAsString(),
          fallbackName: 'Jalur impor');
      final best = longestTrack(data);
      if (!mounted) return;
      setState(() {
        importedName = data.name;
        importedPathFull = best;
        importedPath = _downsampleForDisplay(best);
        importedWaypoints = data.waypoints;
        showImported = true;
      });
      _syncImported();
    } catch (_) {}
  }

  /// Turunkan jumlah titik jalur impor maks 3000 untuk tampilan peta.
  /// Rekaman berjam-jam = puluhan ribu titik; LineString raksasa membuat
  /// maplibre gagal render diam-diam ("rute tidak ter-load").
  List<GpxPoint>? _downsampleForDisplay(List<GpxPoint>? path) {
    if (path == null || path.length <= 3000) return path;
    final step = (path.length / 3000).ceil();
    final out = <GpxPoint>[
      for (var i = 0; i < path.length; i += step) path[i],
    ];
    final last = path.last;
    if (out.last != last) out.add(last);
    return out;
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _magSub?.cancel();
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _initGps() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }
      _posSub = Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          intervalDuration: const Duration(seconds: 1),
          distanceFilter: 0,
        ),
      ).listen((pos) {
        if (!mounted) return;
        setState(() => currentLoc = pos);
        _updateElevation(pos.latitude, pos.longitude, pos.altitude);
        if (!_recordingRef) return;
        final p = GpxPoint(
            latitude: pos.latitude, longitude: pos.longitude, elevation: pos.altitude);
        setState(() {
          if (fullPath.isNotEmpty) {
            final last = fullPath.last;
            final d = haversine(last.latitude, last.longitude, p.latitude, p.longitude);
            final elevDiff = (p.elevation ?? 0) - (last.elevation ?? 0);
            if (d > 0.00001) {
              distanceKm += d;
              if (elevDiff > 0) elevationGain += elevDiff;
              fullPath = [...fullPath, p];
            }
          } else {
            fullPath = [p];
          }
        });
        _syncTrack();
        _checkOffRoute(pos);
      });
    } catch (_) {}
  }

  Future<void> _initMag() async {
    try {
      _magSub = magnetometerEventStream(
        samplingPeriod: const Duration(milliseconds: 100),
      ).listen((e) {
        var angle = math.atan2(e.y, e.x) * (180 / math.pi);
        if (angle < 0) angle += 360;
      });
    } catch (_) {}
  }

  /// Ketinggian posisi kita (meter) sesuai pilihan sumber di Pengaturan:
  /// - 'gps'  → altimeter GPS
  /// - 'peta' → data peta (DEM lokal, akurat ±1 m)
  /// - 'auto' → DEM, fallback ke GPS kalau tile tidak ada
  Future<void> _updateElevation(double lat, double lon, double? gpsAlt) async {
    if (_elevSource == 'gps') {
      if (gpsAlt != null && mounted) setState(() => _elevation = gpsAlt);
      return;
    }
    final dir = _demDirPath;
    if (dir == null) {
      if (_elevSource == 'auto' && gpsAlt != null && mounted) {
        setState(() => _elevation = gpsAlt);
      }
      return;
    }
    final elev = await _elevationAt(lat, lon, dir);
    if (elev != null) {
      if (mounted) setState(() => _elevation = elev);
    } else if (_elevSource == 'auto' && gpsAlt != null && mounted) {
      setState(() => _elevation = gpsAlt);
    }
  }

  /// Ketinggian dari DEM lokal (zoom 13) di koordinat mana pun.
  /// null kalau tile tidak tersedia / gagal dibaca.
  Future<double?> _elevationAt(double lat, double lon, String dir) async {
    try {
      const z = 13; // zoom tertinggi DEM yang didownload
      final t = tileCoords(lat, lon, z);
      final path =
          '$dir$z${Platform.pathSeparator}${t.x}${Platform.pathSeparator}${t.y}.png';
      img.Image? tile = _demTileCache[path];
      if (tile == null) {
        final f = File(path);
        if (!f.existsSync()) return null;
        tile = img.decodePng(f.readAsBytesSync());
        if (tile == null) return null;
        _demTileCache[path] = tile;
        if (_demTileCache.length > 4) {
          _demTileCache.remove(_demTileCache.keys.first);
        }
      }
      // Posisi pixel dalam tile 256x256
      final n = (1 << z).toDouble();
      final tileLonMin = t.x / n * 360 - 180;
      final latRadMax = math.atan(
          (math.exp(math.pi * (1 - 2 * t.y / n)) -
                  math.exp(-math.pi * (1 - 2 * t.y / n))) /
              2);
      final latRadMax1 = math.atan(
          (math.exp(math.pi * (1 - 2 * (t.y + 1) / n)) -
                  math.exp(-math.pi * (1 - 2 * (t.y + 1) / n))) /
              2);
      final tileLatMax = latRadMax * 180 / math.pi;
      final tileLatMin = latRadMax1 * 180 / math.pi;
      final px = (((lon - tileLonMin) / (360 / n)) * 256)
          .floor()
          .clamp(0, 255);
      final py = (((tileLatMax - lat) / (tileLatMax - tileLatMin)) * 256)
          .floor()
          .clamp(0, 255);
      final pixel = tile.getPixel(px, py);
      return (pixel.r * 256 + pixel.g + pixel.b / 256) - 32768;
    } catch (_) {
      return null;
    }
  }

  double haversine(double lat1, double lon1, double lat2, double lon2) {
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

  /// Peringatan keluar jalur (Notifikasi Jalur) — aktif kalau toggle di
  /// Pengaturan menyala. Bandingkan posisi GPS dengan 30 titik terakhir
  /// rekaman; >120 m = dianggap keluar jalur. Maks 1 notifikasi/menit.
  void _checkOffRoute(Position pos) {
    if (!_routeAlertsOn || !_recordingRef || fullPath.length < 30) return;
    final now = DateTime.now();
    final lastAlert = _lastOffRouteAlert;
    if (lastAlert != null &&
        now.difference(lastAlert).inSeconds < 60) {
      return;
    }
    final window = fullPath.length > 30
        ? fullPath.sublist(fullPath.length - 30)
        : fullPath;
    var minD = double.infinity;
    for (final q in window) {
      final d =
          haversine(pos.latitude, pos.longitude, q.latitude, q.longitude) *
              1000;
      if (d < minD) minD = d;
    }
    if (minD > 120) {
      _lastOffRouteAlert = now;
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('Sepertinya keluar jalur (~${minD.round()} m)'),
          backgroundColor: theme.theme.notification,
          duration: const Duration(seconds: 4),
        ));
    }
  }

  String getTimeStr(int s) {
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    return h > 0 ? '${h}j ${m}m' : '${m}m ${sec}s';
  }

  String getAvgPace() {
    if (distanceKm < 0.001) return "00'00\"";
    final paceMin = (timer / 60) / distanceKm;
    final m = paceMin.floor();
    final s = ((paceMin - m) * 60).round();
    return "$m'${s < 10 ? '0$s' : s}\"";
  }

  double getMaxElev() {
    var mx = 0.0;
    for (final p in fullPath) {
      final e = p.elevation ?? 0;
      if (e > mx) mx = e;
    }
    return mx;
  }

  double getCurrentSpeed() {
    if (fullPath.length < 2) return 0;
    final last = fullPath.last;
    final prev = fullPath[fullPath.length - 2];
    return haversine(prev.latitude, prev.longitude, last.latitude, last.longitude) * 3600;
  }

  /// Ketinggian posisi kita: dari DEM lokal (akurat) atau altimeter GPS.
  double? get currentElevation => _elevation ?? currentLoc?.altitude;

  String get _idDate {
    final d = DateTime.now();
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  // MARK: - map

  Future<void> _onMapCreated(MapLibreMapController controller) async {
    _mapController = controller;
    await controller.addGeoJsonSource('track-source', _emptyCollection());
    await controller.addLineLayer('track-source', 'track-line',
        const LineLayerProperties(lineColor: '#007AFF', lineWidth: 6));
    // Penanda waypoint: lingkaran oranye (padanan flag di versi RN)
    await controller.addGeoJsonSource('waypoints-source', _emptyCollection());
    await controller.addCircleLayer('waypoints-source', 'waypoints-layer',
        const CircleLayerProperties(
          circleColor: '#FF9500',
          circleRadius: 7,
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 2,
        ));
    // Titik puncak gunung kustom: lingkaran emas
    await controller.addGeoJsonSource('peak-source', _emptyCollection());
    await controller.addCircleLayer('peak-source', 'peak-layer',
        const CircleLayerProperties(
          circleColor: '#FFD700',
          circleRadius: 9,
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 2.5,
        ));
    // Jalur GPX impor (jalur orang lain): garis oranye menyambung
    // (beda warna dari rekaman biru). Casing putih biar kontras di semua
    // latar — termasuk area tanpa tile (peta kosong/gelap).
    await controller.addGeoJsonSource('imported-source', _emptyCollection());
    await controller.addLineLayer('imported-source', 'imported-line-casing',
        const LineLayerProperties(
          lineColor: '#FFFFFF',
          lineWidth: 12,
        ));
    await controller.addLineLayer('imported-source', 'imported-line',
        const LineLayerProperties(
          lineColor: '#FF6B35',
          lineWidth: 7,
        ));
    // Penanda POI dari file GPX impor: lingkaran oranye kecil.
    // Keterangan (nama + kategori) muncul saat titik diklik di peta.
    await controller.addGeoJsonSource(
        'imported-wpt-source', _emptyCollection());
    await controller.addCircleLayer(
        'imported-wpt-source', 'imported-wpt-layer',
        const CircleLayerProperties(
          circleColor: '#FF6B35',
          circleRadius: 7,
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 2,
        ));
    _syncImported();
    _syncTrack();
    _syncWaypoints();
    _syncPeak();
  }

  Map<String, dynamic> _emptyCollection() =>
      {'type': 'FeatureCollection', 'features': <Object>[]};

  void _syncTrack() {
    final c = _mapController;
    if (c == null || fullPath.length < 2) return;
    final disp = _downsampleForDisplay(fullPath) ?? fullPath;
    c.setGeoJsonSource('track-source', {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'geometry': {
            'type': 'LineString',
            'coordinates':
                disp.map((p) => [p.longitude, p.latitude]).toList(),
          },
          'properties': <String, dynamic>{},
        }
      ],
    });
  }

  // MARK: - penanda (flag/waypoint)

  void _syncWaypoints() {
    final c = _mapController;
    if (c == null) return;
    c.setGeoJsonSource('waypoints-source', {
      'type': 'FeatureCollection',
      'features': [
        for (final w in _waypoints)
          {
            'type': 'Feature',
            'geometry': {
              'type': 'Point',
              'coordinates': [w.longitude, w.latitude],
            },
            'properties': <String, dynamic>{},
          }
      ],
    });
  }

  /// Dialog isi NAMA penanda saat menandai (flag / ketuk peta).
  /// Default "Tanda N" — user bisa edit (mis. "Pos 1", "Basecamp", dll).
  /// Return null kalau dibatalkan / nama kosong.
  Future<String?> _promptWaypointName(String defaultName) {
    final t = theme.theme;
    final controller = TextEditingController(text: defaultName);
    return showDialog<String>(
      context: context,
      // Dialog di ANCHOR ATAS layar — tidak pernah bergeser saat keyboard
      // muncul (tidak pakai viewInsets.bottom yang mengangkat dialog).
      builder: (ctx) => Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: 84),
          child: AlertDialog(
            backgroundColor: t.card,
            title: Text('Nama Penanda',
                style: TextStyle(color: t.text, fontSize: 16)),
            content: TextField(
              controller: controller,
              autofocus: true,
              maxLength: 30,
              style: TextStyle(color: t.text),
              cursorColor: t.accent,
              onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
              decoration: InputDecoration(
                hintText: 'mis. Pos 1, Basecamp, Puncak',
                hintStyle: TextStyle(color: t.textSecondary),
                filled: true,
                fillColor: t.background,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child:
                    Text('Batal', style: TextStyle(color: t.textSecondary)),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, controller.text.trim()),
                child: Text('Simpan',
                    style: TextStyle(
                        color: t.accent, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Tombol penanda diklik → minta nama (default "Tanda N") → tandai posisi
  /// GPS yang sedang dipijak.
  Future<void> _addWaypointHere() async {
    final loc = currentLoc;
    if (loc == null) {
      _showAlert('Info', 'Lokasi GPS belum tersedia.');
      return;
    }
    final name = await _promptWaypointName('Tanda ${_waypoints.length + 1}');
    if (!mounted || name == null || name.isEmpty) return; // dibatalkan
    setState(() {
      _waypoints = [
        ..._waypoints,
        Waypoint(
          id: 'wp-${DateTime.now().millisecondsSinceEpoch}',
          name: name,
          latitude: loc.latitude,
          longitude: loc.longitude,
        ),
      ];
    });
    _syncWaypoints();
  }

  void _undoWaypoint() {
    if (_waypoints.isEmpty) return;
    setState(() => _waypoints = _waypoints.sublist(0, _waypoints.length - 1));
    _syncWaypoints();
  }

  // MARK: - jalur GPX impor

  /// Gambar ulang jalur & penanda impor di peta (atau kosongkan kalau
  /// disembunyikan / tidak ada).
  void _syncImported() {
    final c = _mapController;
    if (c == null) return;
    if (!showImported) {
      c.setGeoJsonSource('imported-source', _emptyCollection());
      return;
    }
    final path = importedPath;
    if (path != null && path.length >= 2) {
      c.setGeoJsonSource('imported-source', {
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'geometry': {
              'type': 'LineString',
              'coordinates':
                  path.map((p) => [p.longitude, p.latitude]).toList(),
            },
            'properties': <String, dynamic>{},
          }
        ],
      });
    } else {
      c.setGeoJsonSource('imported-source', _emptyCollection());
    }
    // Penanda POI dari file GPX: lingkaran + data nama (label overlay).
    final markers = importedWaypoints
        .where((w) => w.name != null && w.name!.trim().isNotEmpty)
        .take(40)
        .toList();
    c.setGeoJsonSource('imported-wpt-source', {
      'type': 'FeatureCollection',
      'features': [
        for (final w in markers)
          {
            'type': 'Feature',
            'geometry': {
              'type': 'Point',
              'coordinates': [w.longitude, w.latitude],
            },
            'properties': {'name': w.name!.trim()},
          }
      ],
    });
  }

  /// Mode 3D: miringkan kamera 60° — gunung terlihat dari samping,
  /// posisi bisa diatur dengan jari (2 jari geser = miring/putar).
  Future<void> _toggle3D() async {
    final c = _mapController;
    if (c == null) return;
    final on = !_view3D;
    setState(() => _view3D = on);
    final p = await c.queryCameraPosition();
    if (p == null) return;
    await c.animateCamera(
      CameraUpdate.newCameraPosition(CameraPosition(
        target: p.target,
        zoom: p.zoom,
        tilt: on ? 60 : 0,
        bearing: p.bearing,
      )),
      duration: const Duration(milliseconds: 900),
    );
  }

  /// Pilih file .gpx dari penyimpanan → parse → simpan salinan ke paket
  /// gunung ini (offline) → tampilkan di peta.
  Future<void> _importGpx() async {
    if (_importingGpx) return; // proteksi double-klik
    _importingGpx = true;
    try {
      // XTypeGroup KOSONG (tanpa ekstensi/mime) → picker Android pakai
      // setType("*/*") → SEMUA file tampil. JANGAN pakai extensions:
      // ['gpx', 'xml'] — Android MimeTypeMap TIDAK kenal ekstensi 'gpx'
      // (di-skip), sisa 'xml' → setType("text/xml") → file .gpx asli
      // DISEMBUNYIKAN dari picker (gejala: "kalau xml bisa, gpx tidak").
      // Validasi isi file tetap dilakukan parseGpx (non-GPX → alert jelas).
      const group = XTypeGroup(label: 'GPX');
      final file = await openFile(acceptedTypeGroups: const [group]);
      if (file == null) return;
      final content = await file.readAsString();
      final data = parseGpx(content, fallbackName: file.name);
      final best = longestTrack(data);
      if (best == null && data.waypoints.isEmpty) {
        if (mounted) {
          _showAlert('Gagal Impor',
              'File GPX tidak memiliki jalur (trk) atau penanda (wpt).');
        }
        return;
      }
      // Simpan salinan di paket gunung — hilang hanya kalau peta dihapus.
      final packDir = await mountainPackDir(widget.mountain.slug);
      await Directory(packDir).create(recursive: true);
      await File('$packDir${Platform.pathSeparator}jalur.gpx')
          .writeAsString(content);
      if (!mounted) return;
      setState(() {
        importedName = data.name;
        importedPathFull = best;
        importedPath = _downsampleForDisplay(best);
        importedWaypoints = data.waypoints;
        showImported = true;
      });
      _syncImported();
      if (best != null && best.isNotEmpty) {
        await _mapController?.animateCamera(
          _fitTrackCamera(best),
          duration: const Duration(milliseconds: 800),
        );
      }
      if (!mounted) return;
      // Hint: jalur sangat pendek (rekaman diam/GPS jitter) → garis ada
      // tapi mikrokopis, kasih tahu user supaya tidak bingung.
      final short = best != null && _trackSpanMeters(best) < 30;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(short
              ? 'Jalur diimpor, tapi sangat pendek (< 30 m) — garis mungkin tak terlihat'
              : 'Jalur diimpor: ${data.name}'),
        ),
      );
    } catch (_) {
      if (mounted) {
        _showAlert('Gagal Impor', 'File tidak bisa dibaca sebagai GPX.');
      }
    } finally {
      _importingGpx = false;
    }
  }

  /// Rentang jalur dalam METER (dari bounding box lat/lng) — untuk deteksi
  /// jalur "mikrokopis" hasil rekaman diam.
  double _trackSpanMeters(List<GpxPoint> pts) {
    var minLat = double.infinity, maxLat = -double.infinity;
    var minLng = double.infinity, maxLng = -double.infinity;
    for (final p in pts) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    final dLat = (maxLat - minLat) * 111000;
    final dLng = (maxLng - minLng) *
        111000 *
        math.cos(minLat * math.pi / 180).abs();
    return math.sqrt(dLat * dLat + dLng * dLng);
  }

  /// Kamera ke TENGAH jalur `pts` dengan zoom disesuaikan rentang rutenya
  /// (rute pendek → zoom dalam, rute panjang → zoom luar). Sebelumnya cuma
  /// lompat ke titik pertama zoom 14 — kalau rute panjang, ujung lain
  /// di luar layar; kalau rute di area tanpa tile, terlihat "kosong".
  CameraUpdate _fitTrackCamera(List<GpxPoint> pts) {
    if (pts.length == 1) {
      return CameraUpdate.newLatLngZoom(
          LatLng(pts.first.latitude, pts.first.longitude), 14);
    }
    var minLat = double.infinity, maxLat = -double.infinity;
    var minLng = double.infinity, maxLng = -double.infinity;
    for (final p in pts) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    final cLat = (minLat + maxLat) / 2;
    final cLng = (minLng + maxLng) / 2;
    final span = math.max(maxLat - minLat, maxLng - minLng);
    if (span <= 0) {
      return CameraUpdate.newLatLngZoom(LatLng(cLat, cLng), 15);
    }
    // ~0.0005° ≈ 50 m → zoom 16; tiap span 2× → zoom turun 1.
    final zoom = (16 - (math.log(span / 0.0005) / math.ln2))
        .clamp(10.0, 16.0)
        .toDouble();
    return CameraUpdate.newLatLngZoom(LatLng(cLat, cLng), zoom);
  }

  /// Hapus jalur impor (file + tampilan).
  Future<void> _removeImportedGpx() async {
    try {
      final packDir = await mountainPackDir(widget.mountain.slug);
      final f = File('$packDir${Platform.pathSeparator}jalur.gpx');
      if (f.existsSync()) await f.delete();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      importedPath = null;
      importedWaypoints = [];
      importedName = null;
      showImported = false;
    });
    _syncImported();
  }

  // MARK: - cuaca (offline, ikut paket peta)

  /// Sheet perkiraan cuaca 2 hari — kondisi sekarang + hari ini + besok.
  void _showWeatherSheet() {
    final t = theme.theme;
    showModalBottomSheet(
      context: context,
      backgroundColor: t.card,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final w = _weather;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Perkiraan Cuaca',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: t.text)),
                      GestureDetector(
                        onTap: _loadingWeather
                            ? null
                            : () => _refreshWeather(setSheet),
                        child: Row(
                          children: [
                            if (_loadingWeather)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: t.accent),
                                ),
                              ),
                            Icon(Icons.refresh, color: t.accent, size: 20),
                            const SizedBox(width: 4),
                            Text('Perbarui',
                                style: TextStyle(
                                    color: t.accent,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(widget.mountain.name,
                      style:
                          TextStyle(fontSize: 13, color: t.textSecondary)),
                  const SizedBox(height: 16),
                  if (w == null)
                    const Text(
                        'Belum ada data cuaca untuk gunung ini.\n'
                        'Download ulang peta atau tekan Perbarui (butuh internet).',
                        style: TextStyle(
                            fontSize: 13, color: Color(0xFF888888)))
                  else ...[
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _dayCard(
                            t, w.days.isNotEmpty ? w.days[0] : null,
                            'Hari ini', w),
                        const SizedBox(height: 12),
                        _dayCard(
                            t, w.days.length > 1 ? w.days[1] : null,
                            'Besok', w),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // ⚠️ Peringatan cuaca: badai, hujan lebat, angin, dll
                    if (w.hours.isNotEmpty) ...[
                      _warningsCard(t, w),
                      const SizedBox(height: 14),
                    ],
                    // Breakdown per jam (24 jam ke depan)
                    if (w.hours.isNotEmpty) ...[
                      Text('PER JAM', style: t.labelCaps(size: 10)),
                      const SizedBox(height: 8),
                      _buildHourlyStrip(t, w),
                      const SizedBox(height: 10),
                    ],
                    Text('Diperbarui: ${_fmtTime(w.fetchedAt)}',
                        style: TextStyle(
                            fontSize: 11, color: t.textSecondary)),
                    const SizedBox(height: 6),
                    Text(
                      '⚠️ Disclaimer: ini hanya prakiraan cuaca (data Open-Meteo), '
                      'bisa berbeda dengan kondisi aktual di lapangan.',
                      style: TextStyle(fontSize: 10, color: t.textSecondary, height: 1.3),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Ambil ulang prakiraan cuaca (butuh internet), simpan, tampilkan.
  /// GAGAL → data lama tetap dipakai (tidak ditimpa).
  Future<void> _refreshWeather(StateSetter setSheet) async {
    if (_loadingWeather) return;
    setSheet(() => _loadingWeather = true);
    final w = await refreshWeather(
        widget.mountain.slug, widget.mountain.lat, widget.mountain.lng);
    if (!mounted) return;
    if (w != null) setState(() => _weather = w);
    setSheet(() => _loadingWeather = false);
    if (w == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Gagal memperbarui cuaca — masih pakai data lama.')));
    }
  }

  Widget _seaRow(AppTheme t, String slotLabel,
      ({String label, bool good, String hours}) s) {
    return Row(
      children: [
        SizedBox(
          width: 70,
          child: Text(slotLabel,
              style: TextStyle(fontSize: 11, color: t.textSecondary)),
        ),
        const SizedBox(width: 8),
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: s.good ? t.success : t.textSecondary,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(s.label,
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: s.good ? t.success : t.text)),
        ),
        if (s.hours.isNotEmpty) ...[
          const SizedBox(width: 6),
          Text(s.hours,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: (s.good && s.hours != 'sudah lewat')
                      ? t.accent
                      : t.textSecondary)),
        ],
      ],
    );
  }

  /// Peringatan cuaca dari data per jam (badai, hujan lebat, angin kencang,
  /// salju, kabut tebal) — hanya jam yang masih di masa depan.
  List<({String label, IconData icon, String window})> _weatherWarnings(
      MountainWeather w) {
    final now = DateTime.now();
    const cats = [
      (k: 'badai es', label: 'Badai petir & hujan es', icon: Icons.thunderstorm),
      (k: 'badai', label: 'Badai petir', icon: Icons.thunderstorm),
      (k: 'hujan lebat', label: 'Hujan lebat', icon: Icons.water_drop),
      (k: 'salju', label: 'Salju', icon: Icons.ac_unit),
      (k: 'hujan', label: 'Hujan', icon: Icons.water_drop),
      (k: 'angin', label: 'Angin kencang', icon: Icons.air),
      (k: 'kabut', label: 'Kabut tebal', icon: Icons.dehaze),
    ];
    final first = <String, String>{};
    final last = <String, String>{};
    for (final h in w.hours) {
      final t = DateTime.tryParse(h.time);
      if (t == null || t.isBefore(now)) continue;
      final code = h.weatherCode;
      final precip = h.precipProb ?? 0;
      String? key;
      if (code == 96 || code == 99) {
        key = 'badai es';
      } else if (code == 95) {
        key = 'badai';
      } else if (code == 65 ||
          code == 67 ||
          code == 82) {
        // Hujan DERAS: dari KODE WMO (intensitas tertanam di kode), bukan
        // probabilitas. (Bug lama: code==80 [hujan ringan] & precip>=80
        // dianggap "hujan lebat" — probabilitas ≠ intensitas.)
        key = 'hujan lebat';
      } else if (code == 71 ||
          code == 73 ||
          code == 75 ||
          code == 77 ||
          code == 85 ||
          code == 86) {
        key = 'salju';
      } else if (code == 51 ||
          code == 53 ||
          code == 55 ||
          code == 61 ||
          code == 63 ||
          code == 66 ||
          code == 80 ||
          code == 81) {
        // Hujan ringan/sedang + gerimis + hujan beku + hujan deras ringan
        key = 'hujan';
      } else if (precip >= 70) {
        // Probabilitas sangat tinggi meski kode "cerah/berawan" → waspada hujan
        key = 'hujan';
      } else if (h.windSpeed >= 45) {
        key = 'angin';
      } else if (code == 45 || code == 48 || (h.cloudLow ?? 0) >= 90) {
        key = 'kabut';
      }
      if (key == null) continue;
      first.putIfAbsent(key, () => h.time);
      last[key] = h.time;
    }
    final out = <({String label, IconData icon, String window})>[];
    for (final c in cats) {
      final f = first[c.k];
      if (f == null) continue;
      out.add(
          (label: c.label, icon: c.icon, window: _warnWindow(f, last[c.k]!)));
    }
    return out;
  }

  String _warnWindow(String first, String last) {
    String hh(String t) => t.length >= 16 ? t.substring(11, 16) : t;
    final d = DateTime.tryParse(first);
    final today = DateTime.now();
    final isToday = d != null &&
        d.year == today.year &&
        d.month == today.month &&
        d.day == today.day;
    final label = isToday ? 'Hari ini' : 'Besok';
    if (first == last) return '$label ${hh(first)}';
    return '$label ${hh(first)}–${hh(last)}';
  }

  /// Kartu peringatan cuaca (tampil hanya kalau ada peringatan).
  Widget _warningsCard(AppTheme t, MountainWeather w) {
    final ws = _weatherWarnings(w);
    if (ws.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.notification.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber, size: 15, color: t.notification),
              const SizedBox(width: 6),
              Text('PERINGATAN CUACA',
                  style: t.labelCaps(size: 10, color: t.notification)),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < ws.length; i++) ...[
            Row(
              children: [
                Icon(ws[i].icon, size: 16, color: t.notification),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(ws[i].label,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: t.text)),
                ),
                Text(ws[i].window,
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: t.textSecondary)),
              ],
            ),
            if (i < ws.length - 1) const SizedBox(height: 8),
          ],
          const SizedBox(height: 10),
          Text(_seasonNote(),
              style: TextStyle(
                  fontSize: 10, color: t.textSecondary, height: 1.3)),
        ],
      ),
    );
  }

  /// Catatan konteks musim untuk peringatan cuaca: prakiraan hujan/badai
  /// kurang akurat di musim kemarau dibanding musim hujan.
  String _seasonNote() {
    // Kemarau: April–Sep (bulan 4-9). Hujan: Okt–Maret.
    final month = DateTime.now().month;
    const dry = [4, 5, 6, 7, 8, 9];
    if (dry.contains(month)) {
      return 'Konteks musim kemarau: prakiraan hujan/badai kurang akurat — '
          'awan bisa berubah tanpa hujan. Tetap waspada.';
    }
    return 'Konteks musim hujan: hujan/badai lebih sering & cepat berubah. '
        'Pastikan bawaan jas hujan & perlengkapan tahan air.';
  }

  /// Strip per jam (24 jam ke depan): waktu, ikon, suhu, peluang hujan.
  Widget _buildHourlyStrip(AppTheme t, MountainWeather w) {
    final hours = w.hours.take(24).toList();
    return SizedBox(
      height: 118,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: hours.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final h = hours[i];
          final info = weatherCodeInfo(h.weatherCode);
          final tstr =
              h.time.length >= 16 ? h.time.substring(11, 16) : h.time;
          final now = i == 0;
          return Container(
            width: 62,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: now ? t.accent.withValues(alpha: 0.12) : t.background,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: now ? t.accent : t.border),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(now ? 'Sekarang' : tstr,
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: now ? t.accent : t.textSecondary)),
                Text(info.emoji, style: const TextStyle(fontSize: 20)),
                Text('${h.temp.round()}°',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: t.text)),
                Text(
                    h.precipProb != null && h.precipProb! > 0
                        ? '${h.precipProb!.round()}% 💧'
                        : '—',
                    style: TextStyle(fontSize: 10, color: t.textSecondary)),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _dayCard(AppTheme t, WeatherDay? d, String label, MountainWeather w) {
    if (d == null) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: t.background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: t.border),
        ),
        child: Text('—', style: TextStyle(color: t.textSecondary)),
      );
    }
    // Kondisi & suhu diambil dari data PER JAM (konsisten dgn strip "PER JAM").
    // Kode harian Open-Meteo (d.weatherCode) sering beda dari per jam
    // (kode harian cenderung nyatet kondisi paling parah sepanjang hari).
    final hr = w.hours.where((h) => h.time.startsWith(d.date)).toList();
    final code = _dominantCode(hr, d.weatherCode);
    final info = weatherCodeInfo(code);
    double? tMin, tMax;
    for (final h in hr) {
      if (tMin == null || h.temp < tMin) tMin = h.temp;
      if (tMax == null || h.temp > tMax) tMax = h.temp;
    }
    final minT = tMin ?? d.tempMin;
    final maxT = tMax ?? d.tempMax;
    final pagi = seaCloudRangeInfo(w.hours, d.date, 5, 9); // pagi 05–09
    final sore = seaCloudRangeInfo(w.hours, d.date, 15, 19); // sore 15–19
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(label.toUpperCase(), style: t.labelCaps(size: 9)),
              const Spacer(),
              Text(_fmtDay(d.date),
                  style: TextStyle(fontSize: 9.5, color: t.textSecondary)),
            ],
          ),
          const SizedBox(height: 6),
          Text('${info.emoji} ${info.label}',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: t.text)),
          const SizedBox(height: 4),
          Row(
            children: [
              Text('${minT.round()}° / ${maxT.round()}°C',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: t.text)),
              const Spacer(),
              Text('💧${d.precipProb?.round() ?? 0}% 🌬${d.windSpeed.round()}',
                  style: TextStyle(fontSize: 11, color: t.textSecondary)),
            ],
          ),
          const SizedBox(height: 10),
          Text('LAUTAN AWAN', style: t.labelCaps(size: 9, color: t.textSecondary)),
          const SizedBox(height: 6),
          _seaRow(t, 'Pagi 05–09', pagi),
          const SizedBox(height: 4),
          _seaRow(t, 'Sore 15–19', sore),
        ],
      ),
    );
  }

  /// Kode cuaca yang paling sering muncul pada data per jam `hr` (mode).
  /// `fallback` = kode harian Open-Meteo kalau `hr` kosong.
  int _dominantCode(List<WeatherHour> hr, int fallback) {
    if (hr.isEmpty) return fallback;
    final freq = <int, int>{};
    var best = hr.first.weatherCode;
    var bestCount = 0;
    for (final h in hr) {
      final c = h.weatherCode;
      final n = (freq[c] ?? 0) + 1;
      freq[c] = n;
      if (n > bestCount) {
        bestCount = n;
        best = c;
      }
    }
    return best;
  }

  String _fmtDay(String iso) {
    try {
      final d = DateTime.parse(iso);
      const days = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
        'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'
      ];
      return '${days[d.weekday - 1]}, ${d.day} ${months[d.month - 1]}';
    } catch (_) {
      return iso;
    }
  }

  String _fmtTime(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return '${d.day} ${_monthName(d.month)} $h:$m';
  }

  String _monthName(int m) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'
    ];
    return months[m - 1];
  }

  // MARK: - titik puncak (gunung kustom)

  void _syncPeak() {
    final c = _mapController;
    final a = _area;
    if (c == null || a == null || !a.hasPeak) return;
    c.setGeoJsonSource('peak-source', {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [a.peakLng, a.peakLat],
          },
          'properties': <String, dynamic>{},
        }
      ],
    });
  }

  /// Simpan titik puncak (dari ketukan manual di peta).
  void _setPeakAt(double lat, double lng) {
    setState(() {
      _area = _area?.copyWith(peakLat: lat, peakLng: lng);
      _peakManualMode = false;
    });
    _syncPeak();
    widget.onPeakSet?.call(lat, lng);
    _loadSummitElev();
    _showAlert('Puncak Tersimpan',
        'Titik puncak disimpan: ${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}');
  }

  /// Koordinat puncak: gunung katalog = dari data, gunung kustom = titik
  /// puncak yang ditandai user (null kalau belum ditandai).
  ({double lat, double lng})? get _peakCoords {
    final a = _area;
    if (a != null) {
      if (!a.hasPeak) return null;
      return (lat: a.peakLat!, lng: a.peakLng!);
    }
    return (lat: widget.mountain.lat, lng: widget.mountain.lng);
  }

  /// Jarak horizontal dari posisi GPS ke puncak (meter), null kalau belum
  /// ada GPS / puncak belum diketahui.
  double? get _distToPeakM {
    final loc = currentLoc;
    final p = _peakCoords;
    if (loc == null || p == null) return null;
    return haversine(loc.latitude, loc.longitude, p.lat, p.lng) * 1000;
  }

  /// Ketinggian puncak: gunung katalog dari data; gunung kustom diestimasi
  /// dari DEM lokal di titik puncak (null kalau tidak bisa).
  Future<void> _loadSummitElev() async {
    final p = _peakCoords;
    if (p == null) {
      if (mounted) setState(() => _summitElevCache = null);
      return;
    }
    double? e;
    if (widget.customArea == null) {
      e = widget.mountain.elevation.toDouble();
    } else {
      final dir = _demDirPath;
      if (dir != null) e = await _elevationAt(p.lat, p.lng, dir);
    }
    if (!mounted) return;
    setState(() => _summitElevCache = e);
  }

  /// Ketukan di peta: mode puncak manual → tandai puncak.
  /// Selain itu → cek apakah ketukan mengenai POI (titik oranye dari file
  /// GPX impor) → tampilkan keterangannya.
  Future<void> _onMapTap(Point<double> point, LatLng coordinates) async {
    if (_peakManualMode && _area != null) {
      _setPeakAt(coordinates.latitude, coordinates.longitude);
      return;
    }
    if (!showImported || importedWaypoints.isEmpty) return;
    final c = _mapController;
    if (c == null) return;
    // POI terdekat dengan ketukan (toleransi ~56 px — gampang diklik)
    Waypoint? best;
    var bestD = 56.0 * 56.0;
    for (final w in importedWaypoints) {
      if (w.name == null || w.name!.trim().isEmpty) continue;
      try {
        final pt = await c.toScreenLocation(LatLng(w.latitude, w.longitude));
        final dx = pt.x - point.x;
        final dy = pt.y - point.y;
        final d = dx * dx + dy * dy;
        if (d < bestD) {
          bestD = d;
          best = w;
        }
      } catch (_) {
        // Di luar viewport — lewati.
      }
    }
    if (best != null) {
      _showPoiInfo(best);
    }
  }

  /// Indeks titik terdekat di track (jalur full) terhadap sebuah waypoint.
  int _nearestTrackIndex(Waypoint w, List<GpxPoint> track) {
    var bi = 0;
    var bd = double.infinity;
    for (var i = 0; i < track.length; i++) {
      final d =
          haversine(w.latitude, w.longitude, track[i].latitude, track[i].longitude);
      if (d < bd) {
        bd = d;
        bi = i;
      }
    }
    return bi;
  }

  /// Format jarak: < 1000 m → "50 m", ≥ 1000 m → "1.2 km".
  String _fmtDist(double meters) {
    if (meters >= 1000) {
      return '${(meters / 1000).toStringAsFixed(1)} km';
    }
    return '${meters.round()} m';
  }

  /// Jarak ANTAR DUA TITIK mengikuti GARIS jalur GPX (bukan garis lurus).
  /// Pakai jalur FULL resolusi (akurat di tikungan). Tanpa jalur impor →
  /// fallback jarak garis lurus.
  double _trackDistBetween(Waypoint a, Waypoint b) {
    final path = importedPathFull ?? importedPath;
    if (path == null || path.length < 2) {
      return haversine(
          a.latitude, a.longitude, b.latitude, b.longitude);
    }
    int nearestIndex(Waypoint w) {
      var bi = 0;
      var bd = double.infinity;
      for (var i = 0; i < path.length; i++) {
        final d = haversine(
            w.latitude, w.longitude, path[i].latitude, path[i].longitude);
        if (d < bd) {
          bd = d;
          bi = i;
        }
      }
      return bi;
    }

    var i1 = nearestIndex(a);
    var i2 = nearestIndex(b);
    if (i1 > i2) {
      final tmp = i1;
      i1 = i2;
      i2 = tmp;
    }
    if (i1 == i2) {
      return haversine(
          a.latitude, a.longitude, b.latitude, b.longitude);
    }
    var d = 0.0;
    for (var i = i1; i < i2; i++) {
      d += haversine(path[i].latitude, path[i].longitude,
          path[i + 1].latitude, path[i + 1].longitude);
    }
    return d;
  }

  /// Sheet keterangan POI: nama + kategori + jarak ke tetangga SEPANJANG
  /// JALUR (bukan urutan file GPX) + koordinat.
  void _showPoiInfo(Waypoint w) {
    final t = theme.theme;
    final name = (w.name ?? '').trim();
    final upper = name.toUpperCase();
    String kategori = 'Titik penanda';
    if (upper.contains('PUNCAK')) {
      kategori = 'Puncak';
    } else if (upper.contains('CAMP') || upper.contains('POS')) {
      kategori = 'Area camp / pos';
    } else if (upper.contains('MATA AIR') || upper.contains('AIR')) {
      kategori = 'Sumber air';
    } else if (upper.contains('GERBANG') || upper.contains('GATE')) {
      kategori = 'Gerbang masuk';
    } else if (upper.contains('SIMPANG')) {
      kategori = 'Persimpangan';
    }
    // Tetangga SEPANJANG JALUR: maks 2 POI per arah (sebelum & sesudah),
    // urut: kedekatan indeks track, lalu kedekatan geografis dari titik ini.
    // (Bukan urutan file GPX — file sering diurut alfabetis.)
    final track = importedPathFull ?? importedPath;
    final behind = <(int, Waypoint)>[];
    final ahead = <(int, Waypoint)>[];
    var i0 = -1;
    if (track != null && track.length >= 2) {
      i0 = _nearestTrackIndex(w, track);
      for (final wj in importedWaypoints) {
        if (identical(wj, w)) continue;
        final nmj = wj.name;
        if (nmj == null || nmj.trim().isEmpty) continue;
        final ij = _nearestTrackIndex(wj, track);
        if (ij > i0) {
          ahead.add((ij, wj));
        } else if (ij < i0) {
          behind.add((ij, wj));
        }
      }
      // Urut: JARAK GEOGRAFIS dari titik ini — "berdekatan" = dekat di
      // lapangan (indeks track tidak bisa diandalkan: track berkelok &
      // file punya banyak track). Indeks hanya menentukan arah Dari/Ke.
      int cmpGeo((int, Waypoint) a, (int, Waypoint) b) {
        final ga = haversine(
            w.latitude, w.longitude, a.$2.latitude, a.$2.longitude);
        final gb = haversine(
            w.latitude, w.longitude, b.$2.latitude, b.$2.longitude);
        return ga.compareTo(gb);
      }

      ahead.sort(cmpGeo);
      behind.sort(cmpGeo);
    }
    final behind2 = behind.take(2).toList();
    final ahead2 = ahead.take(2).toList();
    showModalBottomSheet(
      context: context,
      backgroundColor: t.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF6B35).withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.place,
                        color: Color(0xFFFF6B35), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: t.title(17)),
                        const SizedBox(height: 2),
                        Text('Penanda dari file GPX',
                            style: TextStyle(
                                fontSize: 12, color: t.textSecondary)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: t.accent.withValues(
                          alpha: t.isDark ? 0.18 : 0.10),
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                    child: Text(kategori,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: t.accent)),
                  ),
                  const Spacer(),
                  Text(
                      '${w.latitude.toStringAsFixed(5)}, ${w.longitude.toStringAsFixed(5)}',
                      style: TextStyle(
                          fontSize: 11, color: t.textSecondary)),
                ],
              ),
              // Tetangga sepanjang jalur (maks 5 per arah, sudah dihitung)
              // Jarak = garis lurus (haversine) antar POI — akurat untuk
              // semua POI, tidak bergantung pada track mana mereka berada.
              for (final e in behind2) ...[
                const SizedBox(height: 14),
                _poiDistRow(
                    t,
                    Icons.south_west,
                    'Dari ${e.$2.name}',
                    _fmtDist(haversine(
                            e.$2.latitude,
                            e.$2.longitude,
                            w.latitude,
                            w.longitude) *
                        1000)),
              ],
              for (final e in ahead2) ...[
                const SizedBox(height: 8),
                _poiDistRow(
                    t,
                    Icons.north_east,
                    'Ke ${e.$2.name}',
                    _fmtDist(haversine(
                            w.latitude,
                            w.longitude,
                            e.$2.latitude,
                            e.$2.longitude) *
                        1000)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _poiDistRow(AppTheme t, IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, color: t.textSecondary, size: 15),
        const SizedBox(width: 8),
        Expanded(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: t.textSecondary)),
        ),
        Text(value,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w800, color: t.text)),
      ],
    );
  }

  /// Sumber kontur profil 2D: rekaman aktif dulu, fallback jalur GPX impor,
  /// lalu dihaluskan (smoothing) biar kontur tidak noise.
  List<GpxPoint> get _profileSource2D {
    final src = fullPath.length >= 2
        ? fullPath
        : (importedPath ?? const <GpxPoint>[]);
    return _smoothProfile(src);
  }

  /// Haluskan data profil: rata-rata setiap N titik (target ~200 segmen).
  /// Menghilangkan noise GPS & data elevasi rusak (<= 0) dari file GPX.
  List<GpxPoint> _smoothProfile(List<GpxPoint> pts) {
    if (pts.length < 50) return pts;
    final window = (pts.length / 200).round().clamp(3, 50);
    final out = <GpxPoint>[];
    for (var i = 0; i < pts.length; i += window) {
      var lat = 0.0, lon = 0.0, elev = 0.0;
      var n = 0;
      for (var j = 0; j < window && i + j < pts.length; j++) {
        lat += pts[i + j].latitude;
        lon += pts[i + j].longitude;
        final e = pts[i + j].elevation;
        if (e != null && e > 0) {
          elev += e;
          n++;
        }
      }
      // Segmen tanpa satu pun elevasi valid → lewati (hindari kontur 0 m)
      if (n == 0) continue;
      final cnt = window.clamp(0, pts.length - i);
      out.add(GpxPoint(
        latitude: lat / cnt,
        longitude: lon / cnt,
        elevation: elev / n,
      ));
    }
    return out;
  }

  /// Posisi user (km kumulatif) di sepanjang sumber kontur.
  /// Hanya bermakna kalau user DEKAT jalur (< 500 m) — jauh dari jalur
  /// (mis. GPS di rumah padahal trail di gunung) marker disembunyikan.
  double? _positionKmAlong(List<GpxPoint> src) {
    final loc = currentLoc;
    if (loc == null || src.length < 2) return null;
    final dist = ElevationProfile2D.cumulativeKm(src);
    var bi = 0;
    var bd = double.infinity;
    for (var i = 0; i < src.length; i++) {
      final d =
          haversine(loc.latitude, loc.longitude, src[i].latitude, src[i].longitude);
      if (d < bd) {
        bd = d;
        bi = i;
      }
    }
    if (bd > 0.5) return null; // > 500 m dari jalur → bukan di jalur
    return dist[bi];
  }

  /// Label kemiringan saat ini (dari ekor rekaman / jalur impor).
  String get _slopeLabel2D => ElevationProfile2D.formatSlopeLabel(
      ElevationProfile2D.slopeDegrees(_profileSource2D));

  /// Strip PENANDA + jarak antar titik — tertanam di toolbar bawah.
  /// Header: jumlah penanda + tombol Undo. List jarak mengikuti jalur GPX.
  Widget _buildWaypointsStrip(AppTheme t, bool isDark) {
    final tablet = MediaQuery.sizeOf(context).width >= 600;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(tablet ? 12 : 10),
      decoration: BoxDecoration(
        // Solid cukup gelap/terang (seperti chip GPX) — jangan transparan,
        // teks & kartu harus jelas kelihatan di atas peta.
        color: isDark ? const Color(0xE61E1E1E) : const Color(0xE6FFFFFF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.border),
        boxShadow: const [
          BoxShadow(
              color: Colors.black26, blurRadius: 8, offset: Offset(0, 3))
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child:
                    Text('PENANDA (${_waypoints.length})', style: t.labelCaps(size: 9)),
              ),
              GestureDetector(
                onTap: _undoWaypoint,
                behavior: HitTestBehavior.opaque,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.undo, size: 14, color: t.notification),
                    const SizedBox(width: 3),
                    Text('Undo',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: t.notification)),
                  ],
                ),
              ),
            ],
          ),
          if (_waypoints.length >= 2) ...[
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 84),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < _waypoints.length - 1; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                  color: const Color(0xFFFF9500),
                                  shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${_waypoints[i].name} → ${_waypoints[i + 1].name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 11, color: t.textSecondary),
                              ),
                            ),
                            Text(
                                _fmtDist(_trackDistBetween(
                                        _waypoints[i], _waypoints[i + 1])),
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: t.text)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Terbang ke puncak: gunung kustom → puncak yang DITANDAI manual (kalau
  /// sudah ada), selain itu → titik pusat gunung.
  Future<void> goToSummit() async {
    final c = _mapController;
    if (c == null) return;
    final p =
        _peakCoords ?? (lat: widget.mountain.lat, lng: widget.mountain.lng);
    await c.animateCamera(
      CameraUpdate.newLatLngZoom(LatLng(p.lat, p.lng), 14),
      duration: const Duration(milliseconds: 1200),
    );
  }

  /// Terbang ke POSISI USER (bukan puncak gunung).
  Future<void> goToMyLocation() async {
    final c = _mapController;
    if (c == null) return;
    var loc = currentLoc;
    if (loc == null) {
      try {
        final perm = await Geolocator.checkPermission();
        if (perm == LocationPermission.denied ||
            perm == LocationPermission.deniedForever) {
          _showAlert('Lokasi Tidak Tersedia',
              'Aktifkan GPS dan izinkan akses lokasi, lalu coba lagi.');
          return;
        }
        loc = await Geolocator.getCurrentPosition(
          locationSettings: AndroidSettings(
            accuracy: LocationAccuracy.best,
            intervalDuration: const Duration(seconds: 1),
          ),
        );
        if (mounted) setState(() => currentLoc = loc);
      } catch (_) {
        _showAlert('Lokasi Tidak Tersedia',
            'Gagal membaca GPS. Pastikan kamu di luar ruangan / sinyal GPS terbuka.');
        return;
      }
    }
    await c.animateCamera(
      CameraUpdate.newLatLngZoom(LatLng(loc.latitude, loc.longitude), 16),
      duration: const Duration(milliseconds: 1200),
    );
  }

  // MARK: - recording

  void toggleRecording() {
    if (activeRecording) {
      _recordingRef = false;
      _ticker?.cancel(); // ⚠️ penting: stop timer saat berhenti merekam
      setState(() => activeRecording = false);
      if (fullPath.length >= 2) {
        setState(() => showSummaryModal = true);
      } else {
        _showAlert('Info', 'Rute terlalu singkat.');
        _resetTrip();
      }
    } else {
      _recordingRef = true;
      setState(() => activeRecording = true);
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => timer++));
    }
  }

  void _resetTrip() {
    setState(() {
      fullPath = [];
      timer = 0;
      distanceKm = 0;
      elevationGain = 0;
      flexImage = null;
    });
    _syncTrack();
  }

  Future<void> saveTrip() async {
    try {
      final trip = Trip(
        id: DateTime.now().millisecondsSinceEpoch,
        date: _idDate,
        distance: distanceKm,
        durationStr: getTimeStr(timer),
        paceStr: getAvgPace(),
        path: fullPath,
        waypoints: _waypoints,
        maxElev: getMaxElev(),
        mountainName: widget.mountain.name,
      );
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString('saved_trips');
      final trips = stored != null
          ? (jsonDecode(stored) as List).cast<Map<String, dynamic>>()
          : <Map<String, dynamic>>[];
      trips.add(trip.toJson());
      await prefs.setString('saved_trips', jsonEncode(trips));
      _showAlert('Sukses', 'Riwayat tersimpan.');
      setState(() => showSummaryModal = false);
      _resetTrip();
    } catch (e) {
      _showAlert('Error', '$e');
    }
  }

  Future<void> pickImage(bool useCamera) async {
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(
        source: useCamera ? ImageSource.camera : ImageSource.gallery,
        imageQuality: 80,
      );
      if (file != null) setState(() => flexImage = file.path);
    } catch (_) {}
  }

  Future<Uint8List?> _captureJpeg() async {
    final png = await _shotController.capture();
    if (png == null) return null;
    final decoded = img.decodePng(png);
    if (decoded == null) return null;
    return img.encodeJpg(decoded, quality: 90);
  }

  Future<void> saveFlexPhoto() async {
    try {
      final jpg = await _captureJpeg();
      if (jpg == null) return;
      final params = SaveFileDialogParams(
        fileName: 'HikingCard_${DateTime.now().millisecondsSinceEpoch}.jpg',
        mimeTypesFilter: const ['image/jpeg'],
        data: jpg,
      );
      final saved = await FlutterFileDialog.saveFile(params: params);
      if (!mounted) return;
      if (saved != null) {
        _showAlert('Sukses!', 'Hiking Card berhasil disimpan ke folder pilihan Anda.');
        setState(() => flexImage = null);
      }
    } catch (e) {
      _showAlert('Gagal Simpan', '$e');
    }
  }

  Future<void> shareFlexPhoto() async {
    try {
      final jpg = await _captureJpeg();
      if (jpg == null) return;
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(jpg, mimeType: 'image/jpeg', name: 'HikingCard.jpg')],
      ));
    } catch (e) {
      _showAlert('Gagal Berbagi', '$e');
    }
  }

  void _showAlert(String title, String msg) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(title: Text(title), content: Text(msg)),
    );
  }

  // MARK: - build

  @override
  Widget build(BuildContext context) {
    final t = theme.theme;
    final isDark = theme.isDark;
    final style = _style;
    // Responsive: HP kecil (< 380), HP besar, tablet (>= 600)
    final mq = MediaQuery.sizeOf(context);
    final isTablet = mq.width >= 600;
    final isSmall = mq.width < 380;
    return Scaffold(
      backgroundColor: t.background,
      // JANGAN resize body saat keyboard muncul (dialog nama penanda dll) —
      // MapLibre/GL map jadi "gepeng/meleyot" kalau widget peta ke-resize
      // (aspect ratio berubah). Dialog mengurus insets-nya sendiri.
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        backgroundColor: t.background,
        foregroundColor: t.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(widget.mountain.name,
            style: t.title(18)),
        // Semua tombol pindah ke toolbar bawah (Cuaca, Impor, Puncak, Lokasi)
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: style == null
                ? Container(color: t.background)
                : MapLibreMap(
                    key: ValueKey('mountain-map-$compassMode'),
                    styleString: jsonEncode(style),
                    onMapCreated: _onMapCreated,
                    onCameraIdle: () async {
                      final p = await _mapController?.queryCameraPosition();
                      if (p != null && mounted) {
                        setState(() => _bearing = p.bearing);
                      }
                    },
                    initialCameraPosition: CameraPosition(
                      target: LatLng(widget.mountain.lat, widget.mountain.lng),
                      zoom: 13,
                      tilt: 0,
                    ),
                    minMaxZoomPreference: const MinMaxZoomPreference(5, 15),
                    myLocationEnabled: true,
                    // Statis: peta diam di gunung, tidak ikut GPS.
                    // Kalau mau lihat posisi, ketuk tombol lokasi (goToMyLocation).
                    myLocationTrackingMode: MyLocationTrackingMode.none,
                    myLocationRenderMode: MyLocationRenderMode.compass,
                    onMapClick: _onMapTap,
                    // PENTING: tanpa ini, ketukan yang kena persis di
                    // titik POI (feature layer) TIDAK mengirim map#onMapClick
                    // → titik oranye tidak bisa diklik.
                    featureTapsTriggersMapClick: true,
                  ),
          ),
          // Header stats (responsif: layar kecil → 2 baris)
          Positioned(
            top: 12,
            left: 16,
            right: 16,
            child: LayoutBuilder(
              builder: (ctx, constraints) {
                final radius = isTablet ? 26.0 : 22.0;
                return Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 20,
                          offset: const Offset(0, 8)),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                            vertical: isSmall ? 10 : 13,
                            horizontal: isSmall ? 8 : (isTablet ? 22 : 14)),
                        decoration: BoxDecoration(
                          color: (isDark
                                  ? const Color(0xFF12160E)
                                  : Colors.white)
                              .withValues(alpha: isDark ? 0.72 : 0.78),
                          borderRadius: BorderRadius.circular(radius),
                          border: Border.all(
                            color: Colors.white.withValues(
                                alpha: isDark ? 0.14 : 0.45),
                          ),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                _infoCol(t, 'JARAK',
                                    '${distanceKm.toStringAsFixed(2)} km', t.text,
                                    tablet: isTablet),
                                _infoCol(
                                    t,
                                    'KECEPATAN',
                                    '${getCurrentSpeed().toStringAsFixed(1)} km/j',
                                    t.text,
                                    tablet: isTablet),
                                _infoCol(
                                    t,
                                    'ELEVASI',
                                    _elevation != null
                                        ? '${_elevation!.round()} m'
                                        : '--',
                                    t.text,
                                    tablet: isTablet),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                const Spacer(flex: 1),
                                Expanded(
                                  flex: 2,
                                  child: _infoCol(
                                      t, 'WAKTU', getTimeStr(timer), t.text,
                                      tablet: isTablet),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: _infoCol(
                                      t,
                                      'ELEV+',
                                      '${elevationGain.toStringAsFixed(0)} m',
                                      t.accent,
                                      tablet: isTablet),
                                ),
                                const Spacer(flex: 1),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          // Kompas pindah ke toolbar bawah (item "Kompas")
          // Chip jalur GPX impor (sisi kiri, di bawah card stats — tidak mepet)
          if ((importedPath != null && importedPath!.isNotEmpty) ||
              importedWaypoints.isNotEmpty)
            Positioned(
              top: 130,
              left: 16,
                        child: Container(
                          constraints: BoxConstraints(
                              maxWidth: MediaQuery.of(context).size.width * 0.5),
                          padding:
                              const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color:
                                isDark ? const Color(0xE61E1E1E) : const Color(0xE6FFFFFF),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                                color: t.accent.withValues(alpha: 0.35), width: 1),
                            boxShadow: const [
                              BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 8,
                                  offset: Offset(0, 2))
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.route, color: t.accent, size: 16),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  importedName ?? 'Jalur impor',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: t.text),
                                ),
                              ),
                              const SizedBox(width: 6),
                              GestureDetector(
                                onTap: () {
                                  setState(() => showImported = !showImported);
                                  _syncImported();
                                },
                                child: Icon(
                                  showImported
                                      ? Icons.visibility
                                      : Icons.visibility_off,
                                  size: 16,
                                  color: t.accent,
                                ),
                              ),
                              const SizedBox(width: 2),
                              GestureDetector(
                                onTap: _removeImportedGpx,
                                child: Icon(Icons.close,
                                    color: t.notification, size: 16),
                              ),
                            ],
                          ),
                        ),
                      ),
                    // Kartu keterangan penanda (sisi kanan, sejajar chip GPX)
                    if (_waypoints.isNotEmpty)
                      Positioned(
                        top: 130,
                        right: 16,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 210),
                          child: _buildWaypointsStrip(t, isDark),
                        ),
                      ),
          // Panel profil elevasi 2D realtime (posisi user + kemiringan)
          if (_showProfile2D)
            Positioned(
              top: 118,
              left: 16,
              right: 16,
              height: isTablet ? 162 : 138,
              child: Container(
                padding: EdgeInsets.all(isTablet ? 14 : 10),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xF21E1E1E)
                      : const Color(0xF2FFFFFF),
                  borderRadius: BorderRadius.circular(isTablet ? 22 : 18),
                  border: Border.all(color: t.border),
                  boxShadow: const [
                    BoxShadow(
                        color: Colors.black26,
                        blurRadius: 12,
                        offset: Offset(0, 4))
                  ],
                ),
                child: ElevationProfile2D(
                  profile: _profileSource2D,
                  positionKm: _positionKmAlong(_profileSource2D),
                  slopeLabel: _slopeLabel2D,
                  isDark: isDark,
                  onClose: () => setState(() => _showProfile2D = false),
                ),
              ),
            ),
          // Banner mode puncak manual
          if (_peakManualMode)
            Positioned(
              top: 120,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [t.accent, const Color(0xFFD9531F)],
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: const [
                      BoxShadow(
                          color: Colors.black38,
                          blurRadius: 10,
                          offset: Offset(0, 4))
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.touch_app,
                          color: Colors.white, size: 16),
                      const SizedBox(width: 6),
                      Text('Ketuk peta untuk menandai puncak',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () =>
                            setState(() => _peakManualMode = false),
                        child: const Icon(Icons.close,
                            color: Colors.white, size: 16),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          // Toolbar bawah: SEMUA kontrol peta (header + sisi + rekam) di sini
          _buildBottomToolbar(t, isDark),
          // Info sisa jarak ke puncak (real-time, di atas toolbar)
          Positioned(
            bottom: 180,
            left: 0,
            right: 0,
            child: Center(child: _buildPeakInfoChip(t, isDark)),
          ),
          if (showSummaryModal) _buildSummaryModal(t, isDark),
        ],
      ),
    );
  }

  /// Chip "berapa meter lagi ke puncak" — jarak real-time + sisa naik
  /// elevasi. Sembunyi kalau GPS mati / puncak belum diketahui.
  Widget _buildPeakInfoChip(AppTheme t, bool isDark) {
    final p = _peakCoords;
    final dist = _distToPeakM;
    if (p == null || dist == null) return const SizedBox.shrink();
    final elev = _summitElevCache;
    final cur = _elevation ?? currentLoc?.altitude;
    final parts = <String>[];
    final distTxt = dist < 1000
        ? '${dist.round()} m'
        : '${(dist / 1000).toStringAsFixed(1)} km';
    parts.add('Puncak: $distTxt lagi');
    if (elev != null && cur != null) {
      final diff = (elev - cur).round();
      if (diff > 0) parts.add('naik +$diff m');
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xE61E1E1E) : const Color(0xE6FFFFFF),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: t.accent.withValues(alpha: 0.4), width: 1),
        boxShadow: const [
          BoxShadow(
              color: Colors.black26, blurRadius: 10, offset: Offset(0, 3))
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: t.accent.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.flag, color: t.accent, size: 14),
          ),
          const SizedBox(width: 8),
          Text(parts.join(' · '),
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: t.text)),
        ],
      ),
    );
  }

  // MARK: - toolbar bawah (semua kontrol peta)

  /// Toolbar glass di bawah peta: tombol header + tombol sisi + rekam,
  /// masing-masing ikon + label. Kondisional: baris custom area & penanda.
  Widget _buildBottomToolbar(AppTheme t, bool isDark) {
    return Positioned(
      bottom: 10,
      left: 10,
      right: 10,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
            decoration: BoxDecoration(
              color:
                  isDark ? const Color(0x8A12160E) : const Color(0x8AFFFFFF),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.14)
                    : Colors.black.withValues(alpha: 0.10),
                width: 1,
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: const [
                BoxShadow(
                    color: Colors.black38, blurRadius: 20, offset: Offset(0, 8))
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _toolbarItem(
                        icon: Icons.cloud_outlined,
                        label: 'Cuaca',
                        onTap: _showWeatherSheet,
                        active: false,
                        t: t),
                    _toolbarItem(
                        icon: Icons.route_outlined,
                        label: 'Impor',
                        onTap: _importGpx,
                        active: showImported,
                        t: t),
                    _recItem(t),
                    _toolbarItem(
                        icon: Icons.flag_outlined,
                        label: 'Tandai Pos',
                        onTap: _addWaypointHere,
                        // Menyala saat sudah ada penanda (pos) yang ditandai
                        active: _waypoints.isNotEmpty,
                        t: t),
                    _toolbarItem(
                        icon: Icons.threed_rotation,
                        label: '3D',
                        onTap: _toggle3D,
                        active: _view3D,
                        t: t),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _toolbarItem(
                        icon: Icons.show_chart,
                        label: 'Elevasi',
                        onTap: () => setState(
                            () => _showProfile2D = !_showProfile2D),
                        active: _showProfile2D,
                        t: t),
                    _toolbarItem(
                        icon: Icons.flag,
                        label: 'Puncak',
                        onTap: goToSummit,
                        active: false,
                        t: t),
                    _toolbarItem(
                        icon: Icons.my_location,
                        label: 'Lokasi',
                        onTap: goToMyLocation,
                        active: false,
                        t: t),
                    _compassItem(t),
                    // Tombol ketuk peta → tandai puncak manual (khusus gunung kustom)
                    if (widget.customArea != null)
                      _toolbarItem(
                          icon: Icons.touch_app,
                          label: 'Tandai Puncak',
                          onTap: () => setState(
                              () => _peakManualMode = !_peakManualMode),
                          // Menyala saat mode ketuk aktif ATAU puncak sudah
                          // ditandai manual.
                          active:
                              _peakManualMode || _area?.hasPeak == true,
                          t: t),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Item toolbar: ikon bulat + label kecil di bawahnya.
  Widget _toolbarItem({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    required bool active,
    required AppTheme t,
    Color? activeColor,
    double iconSize = 21,
  }) {
    final col = activeColor ?? t.accent;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 58,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color:
                    active ? col.withValues(alpha: 0.22) : Colors.transparent,
                border: Border.all(
                    color: active ? col : t.border.withValues(alpha: 0.6),
                    width: active ? 1.6 : 1),
                boxShadow: active
                    ? [
                        BoxShadow(
                            color: col.withValues(alpha: 0.35),
                            blurRadius: 8,
                            offset: Offset(0, 2))
                      ]
                    : null,
              ),
              child: Icon(icon,
                  size: iconSize, color: active ? col : t.textSecondary),
            ),
            const SizedBox(height: 3),
            Text(label,
                maxLines: 2, // label panjang ("Tandai Puncak") wrap 2 baris
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 9.5,
                    height: 1.15,
                    fontWeight: FontWeight.w600,
                    color: active ? col : t.textSecondary)),
          ],
        ),
      ),
    );
  }

  /// Item REKAM di tengah toolbar — tombol gradien, label = timer saat
  /// merekam / "Rekam" saat idle.
  Widget _recItem(AppTheme t) {
    final rec = activeRecording;
    return GestureDetector(
      onTap: toggleRecording,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 62,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: rec
                      ? const [Color(0xFFE5484D), Color(0xFFB91C1C)]
                      : t.primaryGradient.colors,
                ),
                border: Border.all(
                    color: Colors.white.withValues(alpha: 0.4), width: 2.5),
                boxShadow: const [
                  BoxShadow(
                      color: Colors.black38,
                      blurRadius: 12,
                      offset: Offset(0, 4))
                ],
              ),
              child: Icon(rec ? Icons.stop : Icons.play_arrow,
                  color: Colors.white, size: 26),
            ),
            const SizedBox(height: 3),
            Text(
              rec ? getTimeStr(timer) : 'Rekam',
              maxLines: 1,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: rec ? t.notification : t.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Item KOMPAS di toolbar — jarum berputar mengikuti bearing, tap = utara.
  Widget _compassItem(AppTheme t) {
    const s = 42.0;
    return GestureDetector(
      onTap: _resetNorth,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 58,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: s,
              height: s,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: compassMode
                    ? t.accent.withValues(alpha: 0.16)
                    : Colors.transparent,
                border: Border.all(
                    color: compassMode
                        ? t.accent
                        : t.border.withValues(alpha: 0.6),
                    width: 1),
              ),
              child: Transform.rotate(
                angle: -_bearing * math.pi / 180,
                child: CustomPaint(
                    painter: _CompassPainter(), size: const Size(s, s)),
              ),
            ),
            const SizedBox(height: 3),
            Text('Kompas',
                style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: compassMode ? t.accent : t.textSecondary)),
          ],
        ),
      ),
    );
  }

  Widget _infoCol(AppTheme t, String label, String value, Color valueColor,
      {bool small = false, bool tablet = false}) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: t.labelCaps(size: small ? 8 : 9)),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              fontSize: small ? 15 : (tablet ? 21 : 18),
              fontWeight: FontWeight.w800,
              color: valueColor,
              fontFeatures: const [FontFeature.tabularFigures()],
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }

  // MARK: - summary modal

  Widget _buildSummaryModal(AppTheme t, bool isDark) {
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: () => setState(() => showSummaryModal = false),
            child: Container(color: Colors.black.withValues(alpha: 0.8)),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            padding: const EdgeInsets.all(25),
            decoration: BoxDecoration(
              color: t.card,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(35)),
              border: Border.all(color: t.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Ringkasan Trip',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold, color: t.text)),
                    GestureDetector(
                      onTap: () {
                        setState(() => showSummaryModal = false);
                        _resetTrip();
                      },
                      child: Icon(Icons.close, color: t.textSecondary, size: 24),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (flexImage != null)
                  _buildFlexPreview(t, isDark)
                else ...[
                  Row(
                    children: [
                      _sumItem(t, 'JARAK', '${distanceKm.toStringAsFixed(2)} km'),
                      _sumItem(t, 'WAKTU', getTimeStr(timer)),
                      _sumItem(t, 'AVG PACE', getAvgPace()),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _sumItem(
                          t,
                          'KEC. RATA',
                          timer > 0
                              ? '${(distanceKm / (timer / 3600)).toStringAsFixed(1)} km/j'
                              : '0.0 km/j'),
                      _sumItem(t, 'ELEVASI MAKS',
                          '${getMaxElev().toStringAsFixed(0)} m'),
                      _sumItem(t, 'ELEV+',
                          '${elevationGain.toStringAsFixed(0)} m'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _sumItem(t, 'PENANDA', '${_waypoints.length}'),
                      _sumItem(t, 'TITIK', '${fullPath.length}'),
                      _sumItem(t, 'RUTE', fullPath.length >= 2 ? 'Tersimpan' : '—'),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _flexBtn(t.primary, Icons.photo_camera, 'Kamera', () => pickImage(true)),
                      const SizedBox(width: 15),
                      _flexBtn(t.accent, Icons.photo_library, 'Galeri', () => pickImage(false)),
                    ],
                  ),
                  const SizedBox(height: 20),
                  GestureDetector(
                    onTap: saveTrip,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        border: Border.all(color: t.accent),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.check_circle, color: t.accent, size: 20),
                          const SizedBox(width: 10),
                          Text('Simpan Riwayat',
                              style: TextStyle(
                                  color: t.accent, fontWeight: FontWeight.bold, fontSize: 14)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _sumItem(AppTheme t, String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Text(label,
              style: const TextStyle(fontSize: 10, color: Color(0xFF888888))),
          Text(value,
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.bold, color: t.text)),
        ],
      ),
    );
  }

  Widget _flexBtn(Color color, IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Text(label,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Widget _buildFlexPreview(AppTheme t, bool isDark) {
    final imageFile = FileImageFallback.file(flexImage!);
    final preview = HikingCard(
      controller: _shotController,
      imageFile: imageFile,
      title: 'HIKING ADVENTURE',
      date: _idDate.toUpperCase(),
      distance: '${distanceKm.toStringAsFixed(2)} km',
      pace: getAvgPace(),
      maxElev: '${getMaxElev().toStringAsFixed(0)} m',
      duration: getTimeStr(timer),
      points: fullPath,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(borderRadius: BorderRadius.circular(20), child: preview),
        const SizedBox(height: 15),
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: saveFlexPhoto,
                child: Container(
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(color: t.primary, borderRadius: BorderRadius.circular(15)),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.download, color: Colors.white, size: 20),
                      SizedBox(width: 8),
                      Text('Simpan',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: GestureDetector(
                onTap: shareFlexPhoto,
                child: Container(
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(color: t.success, borderRadius: BorderRadius.circular(15)),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.share, color: Colors.white, size: 20),
                      SizedBox(width: 8),
                      Text('Bagikan',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        GestureDetector(
          onTap: () => setState(() => flexImage = null),
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('Ganti Foto', style: TextStyle(color: t.textSecondary)),
          ),
        ),
      ],
    );
  }

  // MARK: - kompas

  /// Kompas sudah pindah ke toolbar bawah (item "Kompas", `_compassItem`).
  /// Kembalikan kamera ke utara (mode statis).
  Future<void> _resetNorth() async {
    final c = _mapController;
    setState(() => compassMode = false);
    if (c == null) return;
    final p = await c.queryCameraPosition();
    if (p == null) return;
    await c.animateCamera(
      CameraUpdate.newCameraPosition(CameraPosition(
        target: p.target,
        zoom: p.zoom,
        tilt: p.tilt,
        bearing: 0,
      )),
      duration: const Duration(milliseconds: 600),
    );
  }
}

/// Panah kompas: merah = utara (dengan huruf N), abu-abu = selatan.
class _CompassPainter extends CustomPainter {
  const _CompassPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 5;

    // Panah utara (merah)
    final north = Path()
      ..moveTo(c.dx, c.dy - r)
      ..lineTo(c.dx - 5, c.dy + 4)
      ..lineTo(c.dx + 5, c.dy + 4)
      ..close();
    canvas.drawPath(north,
        Paint()..color = ThemeController.instance.theme.notification);

    // Panah selatan (abu-abu)
    final south = Path()
      ..moveTo(c.dx, c.dy + r)
      ..lineTo(c.dx - 5, c.dy - 4)
      ..lineTo(c.dx + 5, c.dy - 4)
      ..close();
    canvas.drawPath(south, Paint()..color = const Color(0xFF9E9E9E));

    // Huruf N di ujung utara
    final tp = TextPainter(
      text: const TextSpan(
        text: 'N',
        style: TextStyle(
            color: Colors.white,
            fontSize: 9,
            fontWeight: FontWeight.bold),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - r - 10));
  }

  @override
  bool shouldRepaint(covariant _CompassPainter oldDelegate) => false;
}
