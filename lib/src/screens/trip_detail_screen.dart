import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:gal/gal.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:screenshot/screenshot.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models.dart';
import '../theme.dart';
import '../widgets/hiking_card.dart';

/// Port dari src/screens/TripDetailScreen.tsx — peta Leaflet di WebView
/// (HTML sama persis), replay animasi, statistik, Hiking Card Flex, export GPX.
const _mapHtml = '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
<style>
* { margin:0; padding:0; } html,body,#map { width:100%; height:100vh; }
.leaflet-control-attribution { font-size:9px !important; }
</style>
</head>
<body>
<div id="map"></div>
<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
<script>
var map = L.map('map', { zoomControl: true, attributionControl: true }).setView([-7.4, 109.85], 14);
L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
  maxZoom: 19,
  attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
}).addTo(map);

var pathLine = null;
var replayHeadMarker = null;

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

function flyTo(lat, lng, zoom, pitch) { map.flyTo([lat, lng], zoom, { duration: 2 }); }
function easeTo(lat, lng) { map.panTo([lat, lng], { duration: 0.4 }); }

document.addEventListener('message', function(e) {
  var d = JSON.parse(e.data);
  if (d.action === 'path') updatePath(d.coords);
  if (d.action === 'replayHead') updateReplayHead(d.lat, d.lng);
  if (d.action === 'flyTo') flyTo(d.lat, d.lng, d.zoom, d.pitch);
  if (d.action === 'easeTo') easeTo(d.lat, d.lng);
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
  List<GpxPoint> replayPath = [];
  GpxPoint? replayHead;
  String? flexImage;
  bool _replayCancelled = false;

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
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _webReady = true;
            _sendPath();
          },
        ),
      )
      ..loadHtmlString(_mapHtml);
  }

  void _runJs(String js) {
    final c = _webController;
    if (c == null || !_webReady) return;
    c.runJavaScript(js);
  }

  void _sendPath() {
    final path = isReplaying ? replayPath : widget.trip.path;
    _runJs('updatePath(${jsonEncode(path.map((p) => [p.latitude, p.longitude]).toList())});');
  }

  void _sendReplayHead() {
    final h = replayHead;
    _runJs(
        'updateReplayHead(${h?.latitude ?? 'null'}, ${h?.longitude ?? 'null'});');
  }

  Future<void> startReplay() async {
    if (isReplaying || widget.trip.path.length < 2) return;
    setState(() {
      isReplaying = true;
      replayPath = [];
    });
    _replayCancelled = false;
    final path = widget.trip.path;
    _runJs(
        'flyTo(${path.first.latitude}, ${path.first.longitude}, 16, 45);');
    await Future.delayed(const Duration(milliseconds: 2200));
    if (!mounted || _replayCancelled) return;
    for (var i = 0; i < path.length; i++) {
      if (!mounted || _replayCancelled) return;
      setState(() {
        replayPath = [...replayPath, path[i]];
        replayHead = path[i];
      });
      _sendPath();
      _sendReplayHead();
      _runJs('easeTo(${path[i].latitude}, ${path[i].longitude});');
      await Future.delayed(const Duration(milliseconds: 400));
    }
    if (!mounted) return;
    setState(() {
      isReplaying = false;
      replayHead = null;
    });
    _sendReplayHead();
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

  Future<void> downloadGpx() async {
    final trip = widget.trip;
    var gpx = '<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1" creator="PendakiApp">';
    for (final wp in trip.waypoints) {
      gpx +=
          '<wpt lat="${wp.latitude}" lon="${wp.longitude}"><name>${wp.name ?? ''}</name></wpt>';
    }
    gpx += '<trk><name>Trip ${trip.date}</name><trkseg>';
    for (final p in trip.path) {
      gpx += '<trkpt lat="${p.latitude}" lon="${p.longitude}"></trkpt>';
    }
    gpx += '</trkseg></trk></gpx>';
    try {
      final params = SaveFileDialogParams(
        fileName: 'Trip_${trip.id}.gpx',
        mimeTypesFilter: const ['text/xml'],
        data: utf8.encode(gpx),
      );
      final saved = await FlutterFileDialog.saveFile(params: params);
      if (!mounted) return;
      if (saved != null) _showAlert('Sukses', 'GPX Tersimpan.');
    } catch (_) {
      _showAlert('Gagal', 'Error.');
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
        title: Text('Detail Perjalanan',
            style: TextStyle(fontWeight: FontWeight.bold, color: t.text)),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Icon(Icons.chevron_left, color: t.text, size: 28),
                  ),
                  Expanded(
                    child: Text('Detail Trip',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: t.text)),
                  ),
                  Row(
                    children: [
                      GestureDetector(
                        onTap: downloadGpx,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 7),
                          child: Icon(Icons.download,
                              color: t.text, size: 22),
                        ),
                      ),
                      GestureDetector(
                        onTap: () {},
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 7),
                          child: Icon(Icons.share, color: t.text, size: 22),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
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
                              child: WebViewWidget(
                                  controller: _webController!),
                            ),
                            Positioned(
                              bottom: 20,
                              right: 20,
                              child: GestureDetector(
                                onTap: startReplay,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 15, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF007AFF),
                                    borderRadius: BorderRadius.circular(20),
                                    boxShadow: const [
                                      BoxShadow(
                                          color: Colors.black26,
                                          blurRadius: 5),
                                    ],
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.replay,
                                          color: Colors.white, size: 20),
                                      SizedBox(width: 8),
                                      Text('Replay',
                                          style: TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold)),
                                    ],
                                  ),
                                ),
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
                        Text(trip.date,
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: t.textSecondary)),
                        const SizedBox(height: 15),
                        Row(
                          mainAxisAlignment:
                              MainAxisAlignment.spaceBetween,
                          children: [
                            _statBox(t, 'JARAK',
                                '${trip.distance.toDouble().toStringAsFixed(2)} km'),
                            _statBox(t, 'WAKTU', trip.durationStr),
                            _statBox(t, 'ELEV MAKS', '$_maxElev m',
                                valueColor: t.accent),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // Hiking card section
                  Container(
                    padding: const EdgeInsets.all(25),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: t.border),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Hiking Card Flex \u{1F4F8}',
                            style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: t.text)),
                        const SizedBox(height: 5),
                        const Text(
                          'Pamerkan rute siluet dan statistik rekap pendakianmu.',
                          style: TextStyle(fontSize: 12, color: Color(0xFF888888)),
                        ),
                        const SizedBox(height: 20),
                        if (flexImage != null)
                          _buildFlexPreview(t, trip)
                        else
                          Row(
                            children: [
                              Expanded(
                                child: _flexBtn(t.primary,
                                    Icons.photo_camera, 'Kamera',
                                    () => pickImage(true)),
                              ),
                              const SizedBox(width: 15),
                              Expanded(
                                child: _flexBtn(t.accent,
                                    Icons.photo_library, 'Galeri',
                                    () => pickImage(false)),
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

  Widget _statBox(AppTheme t, String label, String value,
      {Color? valueColor}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: Color(0xFF888888))),
        const SizedBox(height: 5),
        Text(value,
            style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: valueColor ?? t.text)),
      ],
    );
  }

  Widget _flexBtn(
      Color color, IconData icon, String label, VoidCallback onTap) {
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
            Text(label,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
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
            imageFile: FileImageFallback.file(flexImage!),            title: 'HIKING ADVENTURE',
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
                      Icon(Icons.check_circle,
                          color: Colors.white, size: 20),
                      SizedBox(width: 10),
                      Text('Simpan & Pamerkan',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 16)),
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
                child: Icon(Icons.close,
                    color: t.textSecondary, size: 20),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
