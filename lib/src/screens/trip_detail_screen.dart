import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:gal/gal.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:screenshot/screenshot.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models.dart';
import '../theme.dart';
import '../widgets/hiking_card.dart';

/// Port dari src/screens/TripDetailScreen.tsx — peta Leaflet di WebView
/// (HTML sama persis), replay animasi, statistik, Hiking Card Flex, export GPX.
///
/// Leaflet di-bundle LOKAL (assets) — peta & garis rute tetap tampil
/// OFFLINE (tile OSM butuh internet, garis rute tidak).
const _mapHtml = '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
<style>
{{LEAFLET_CSS}}
</style>
<style>
* { margin:0; padding:0; } html,body,#map { width:100%; height:100vh; }
.leaflet-control-attribution { font-size:9px !important; }
</style>
</head>
<body>
<div id="map"></div>
<script>
{{LEAFLET_JS}}
</script>
<script>
var map = L.map('map', { zoomControl: true, attributionControl: true }).setView([-7.4, 109.85], 14);
L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
  maxZoom: 19,
  attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
}).addTo(map);

var pathLine = null;
var replayHeadMarker = null;
var replayCoords = null;

function updatePath(coords) {
  if (pathLine) { map.removeLayer(pathLine); pathLine = null; }
  if (coords && coords.length > 1) {
    pathLine = L.polyline(coords, { color: '#007AFF', weight: 5 }).addTo(map);
  }
}

function updateReplayHead(lat, lng) {
  if (replayHeadMarker) { map.removeLayer(replayHeadMarker); replayHeadMarker = null; }
  if (lat != null && lng != null) {
    replayHeadMarker = L.circleMarker([lat, lng], { radius: 8, color: '#007AFF', fillColor: '#007AFF', fillOpacity: 1, weight: 2 }).addTo(map);
  }
}

// Simpan koordinat rute sekali, lalu replay cukup kirim counter (hemat
// kerja: tidak ada jsonEncode jalur penuh tiap langkah).
function setReplayCoords(coords) { replayCoords = coords || []; }
function replayTo(n) {
  if (!replayCoords || replayCoords.length < 2) return;
  var slice = replayCoords.slice(0, n);
  updatePath(slice);
  var last = slice[slice.length - 1];
  updateReplayHead(last ? last[0] : null, last ? last[1] : null);
}

function flyTo(lat, lng, zoom, pitch, durationMs) { map.flyTo([lat, lng], zoom, { duration: durationMs / 1000 }); }
function easeTo(lat, lng, durationMs) { map.panTo([lat, lng], { duration: durationMs / 1000 }); }

document.addEventListener('message', function(e) {
  var d = JSON.parse(e.data);
  if (d.action === 'path') updatePath(d.coords);
  if (d.action === 'replayHead') updateReplayHead(d.lat, d.lng);
  if (d.action === 'setReplayCoords') setReplayCoords(d.coords);
  if (d.action === 'replayTo') replayTo(d.n);
  if (d.action === 'flyTo') flyTo(d.lat, d.lng, d.zoom, d.pitch, d.duration);
  if (d.action === 'easeTo') easeTo(d.lat, d.lng, d.duration);
});
</script>
</body>
</html>
''';

class TripDetailScreen extends StatefulWidget {
  final Trip trip;
  const TripDetailScreen({super.key, required this.trip});

  @override
  State<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends State<TripDetailScreen> {
  final ThemeController theme = ThemeController.instance;
  final ScreenshotController _shotController = ScreenshotController();

  WebViewController? _webController;
  bool _webReady = false;
  bool isReplaying = false;
  String? flexImage;
  bool _replayCancelled = false;
  double _replaySpeed = 1.0; // pengali kecepatan replay (0.5x, 1x, 2x, 4x)
  List<List<double>>? _displayCoords; // cache jalur untuk tampilan

  num get _maxElev {
    final trip = widget.trip;
    if (trip.maxElev != null) return trip.maxElev!;
    if (trip.path.isEmpty) return 0;
    var mx = 0.0;
    for (final p in trip.path) {
      final e = p.elevation ?? 0;
      if (e > mx) mx = e;
    }
    return mx.round();
  }

  @override
  void initState() {
    super.initState();
    // Controller dibuat SINKRON supaya frame pertama WebViewWidget tidak
    // null-crash (sebelumnya async -> eror merah saat buka trip).
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _webReady = true;
            _sendPath();
          },
        ),
      );
    _loadHtmlAsync();
  }

  /// Muat Leaflet dari ASSET lokal (offline) lalu isi template HTML.
  /// Dipanggil async — controller sudah ada sejak initState.
  Future<void> _loadHtmlAsync() async {
    String html = _mapHtml;
    try {
      final css = await rootBundle.loadString(
        'assets/vendor/leaflet/leaflet.css',
      );
      final js = await rootBundle.loadString(
        'assets/vendor/leaflet/leaflet.js',
      );
      html = html
          .replaceAll('{{LEAFLET_CSS}}', css)
          .replaceAll('{{LEAFLET_JS}}', js);
    } catch (_) {
      // Asset tidak terbaca — biarkan template polos (Leaflet tidak
      // termuat, tapi halaman tetap tampil).
    }
    if (!mounted) return;
    _webController?.loadHtmlString(html);
  }

  void _runJs(String js) {
    final c = _webController;
    if (c == null || !_webReady) return;
    c.runJavaScript(js);
  }

  void _sendPath() {
    _runJs('updatePath(${jsonEncode(_displayCoordsCached)});');
  }

  /// Jalur untuk tampilan peta/replay — di-downsample maks 3000 titik
  /// (rekaman berjam-jam = puluhan ribu titik; tampilannya sama di zoom
  /// peta, tapi tidak membekukan UI / WebView).
  List<List<double>> get _displayCoordsCached =>
      _displayCoords ??= _downsample(widget.trip.path);

  List<List<double>> _downsample(List<GpxPoint> path) {
    const maxPoints = 3000;
    final out = <List<double>>[];
    if (path.length <= maxPoints) {
      for (final p in path) {
        out.add([p.latitude, p.longitude]);
      }
      return out;
    }
    final step = (path.length / maxPoints).ceil();
    for (var i = 0; i < path.length; i += step) {
      final p = path[i];
      out.add([p.latitude, p.longitude]);
    }
    final last = path.last;
    if (out.last[0] != last.latitude || out.last[1] != last.longitude) {
      out.add([last.latitude, last.longitude]);
    }
    return out;
  }

  Future<void> startReplay() async {
    if (isReplaying || widget.trip.path.length < 2) return;
    setState(() => isReplaying = true);
    _replayCancelled = false;
    final coords = _displayCoordsCached;
    final flyMs = (2200 / _replaySpeed).round();
    final stepMs = ((400 / _replaySpeed).round()).clamp(20, 5000).toInt();
    // Kirim koordinat SEKALI, lalu cukup counter per langkah (O(1)).
    _runJs('setReplayCoords(${jsonEncode(coords)});');
    _runJs('flyTo(${coords.first[0]}, ${coords.first[1]}, 16, 45, $flyMs);');
    await Future.delayed(Duration(milliseconds: flyMs));
    if (!mounted || _replayCancelled) return;
    for (var i = 0; i < coords.length; i++) {
      if (!mounted || _replayCancelled) return;
      _runJs('replayTo(${i + 1});');
      _runJs('easeTo(${coords[i][0]}, ${coords[i][1]}, $stepMs);');
      await Future.delayed(Duration(milliseconds: stepMs));
    }
    if (!mounted) return;
    _runJs('updateReplayHead(null, null);');
    setState(() => isReplaying = false);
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

  Future<void> saveFlexPhoto() async {
    try {
      if (!await Gal.hasAccess()) {
        await Gal.requestAccess();
      }
      final png = await _shotController.capture();
      if (png == null) return;
      final decoded = img.decodePng(png);
      if (decoded == null) return;
      final jpg = img.encodeJpg(decoded, quality: 90);
      await Gal.putImageBytes(jpg);
      if (!mounted) return;
      _showAlert('Sukses', 'Hiking Card tersimpan!');
      setState(() => flexImage = null);
    } catch (_) {
      _showAlert('Error', 'Gagal.');
    }
  }

  /// String GPX trip — dipakai untuk simpan & bagikan.
  String _buildGpx() {
    final trip = widget.trip;
    var gpx =
        '<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1" creator="Jejak">';
    for (final wp in trip.waypoints) {
      gpx +=
          '<wpt lat="${wp.latitude}" lon="${wp.longitude}"><name>${wp.name ?? ''}</name></wpt>';
    }
    gpx += '<trk><name>Trip ${trip.date}</name><trkseg>';
    for (final p in trip.path) {
      gpx += '<trkpt lat="${p.latitude}" lon="${p.longitude}"></trkpt>';
    }
    gpx += '</trkseg></trk></gpx>';
    return gpx;
  }

  Future<void> downloadGpx() async {
    try {
      final params = SaveFileDialogParams(
        fileName: 'Trip_${widget.trip.id}.gpx',
        mimeTypesFilter: const ['text/xml'],
        data: utf8.encode(_buildGpx()),
      );
      final saved = await FlutterFileDialog.saveFile(params: params);
      if (!mounted) return;
      if (saved != null) _showAlert('Sukses', 'GPX Tersimpan.');
    } catch (_) {
      _showAlert('Gagal', 'Error.');
    }
  }

  /// Bagikan GPX ke aplikasi lain (WhatsApp, Drive, dll).
  Future<void> shareTrip() async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              utf8.encode(_buildGpx()),
              mimeType: 'text/xml',
              name: 'Trip_${widget.trip.id}.gpx',
            ),
          ],
        ),
      );
    } catch (_) {
      _showAlert('Gagal', 'Gagal membagikan GPX.');
    }
  }

  void _showAlert(String title, String msg) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(title: Text(title), content: Text(msg)),
    );
  }

  @override
  void dispose() {
    _replayCancelled = true;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = theme.theme;
    final trip = widget.trip;
    return Scaffold(
      backgroundColor: t.background,
      appBar: AppBar(
        backgroundColor: t.background,
        foregroundColor: t.text,
        elevation: 0,
        title: Text(
          'Detail Perjalanan',
          style: TextStyle(fontWeight: FontWeight.bold, color: t.text),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.download, color: t.text),
            tooltip: 'Simpan GPX',
            onPressed: downloadGpx,
          ),
          IconButton(
            icon: Icon(Icons.share, color: t.text),
            tooltip: 'Bagikan GPX',
            onPressed: shareTrip,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                children: [
                  // Map container
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(25),
                      child: SizedBox(
                        height: 350,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: WebViewWidget(controller: _webController!),
                            ),
                            Positioned(
                              bottom: 20,
                              right: 20,
                              child: GestureDetector(
                                onTap: startReplay,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 15,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF007AFF),
                                    borderRadius: BorderRadius.circular(20),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Colors.black26,
                                        blurRadius: 5,
                                      ),
                                    ],
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.replay,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                      SizedBox(width: 8),
                                      Text(
                                        'Replay',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            // Pengatur kecepatan replay garis rute
                            Positioned(
                              bottom: 70,
                              right: 20,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final s in const [0.5, 1.0, 2.0, 4.0])
                                    GestureDetector(
                                      onTap: isReplaying
                                          ? null
                                          : () => setState(
                                              () => _replaySpeed = s,
                                            ),
                                      child: Container(
                                        margin: const EdgeInsets.only(left: 6),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _replaySpeed == s
                                              ? const Color(0xFF007AFF)
                                              : Colors.white.withValues(
                                                  alpha: 0.9,
                                                ),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          boxShadow: const [
                                            BoxShadow(
                                              color: Colors.black26,
                                              blurRadius: 4,
                                            ),
                                          ],
                                        ),
                                        child: Text(
                                          s == 0.5 ? '0.5x' : '${s.toInt()}x',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: _replaySpeed == s
                                                ? Colors.white
                                                : Colors.black87,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Stats
                  Padding(
                    padding: const EdgeInsets.all(25),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trip.date,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: t.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 15),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _statBox(
                              t,
                              'JARAK',
                              '${trip.distance.toDouble().toStringAsFixed(2)} km',
                            ),
                            _statBox(t, 'WAKTU', trip.durationStr),
                            _statBox(
                              t,
                              'ELEV MAKS',
                              '$_maxElev m',
                              valueColor: t.accent,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // Hiking card section
                  Container(
                    padding: const EdgeInsets.all(25),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: t.border)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hiking Card Flex \u{1F4F8}',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: t.text,
                          ),
                        ),
                        const SizedBox(height: 5),
                        const Text(
                          'Pamerkan rute siluet dan statistik rekap pendakianmu.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF888888),
                          ),
                        ),
                        const SizedBox(height: 20),
                        if (flexImage != null)
                          _buildFlexPreview(t, trip)
                        else
                          Row(
                            children: [
                              Expanded(
                                child: _flexBtn(
                                  t.primary,
                                  Icons.photo_camera,
                                  'Kamera',
                                  () => pickImage(true),
                                ),
                              ),
                              const SizedBox(width: 15),
                              Expanded(
                                child: _flexBtn(
                                  t.accent,
                                  Icons.photo_library,
                                  'Galeri',
                                  () => pickImage(false),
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
          ],
        ),
      ),
    );
  }

  Widget _statBox(AppTheme t, String label, String value, {Color? valueColor}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: Color(0xFF888888),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: valueColor ?? t.text,
          ),
        ),
      ],
    );
  }

  Widget _flexBtn(
    Color color,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white, size: 22),
            const SizedBox(width: 10),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFlexPreview(AppTheme t, Trip trip) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(30),
          child: HikingCard(
            controller: _shotController,
            imageFile: FileImageFallback.file(flexImage!),
            title: 'HIKING ADVENTURE',
            date: trip.date.toUpperCase(),
            distance: '${trip.distance.toDouble().toStringAsFixed(2)} km',
            pace: trip.paceStr,
            maxElev: '$_maxElev m',
            duration: trip.durationStr,
            points: trip.path,
            routeSize: 60,
          ),
        ),
        const SizedBox(height: 15),
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: saveFlexPhoto,
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: t.success,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.check_circle, color: Colors.white, size: 20),
                      SizedBox(width: 10),
                      Text(
                        'Simpan & Pamerkan',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: () => setState(() => flexImage = null),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(Icons.close, color: t.textSecondary, size: 20),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
