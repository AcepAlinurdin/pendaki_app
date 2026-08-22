import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
import '../services/trip_video.dart';
import '../theme.dart';
import '../widgets/app_widgets.dart';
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

// Langsung arahkan kamera ke area rute yang direkam (fit bounds) — dipanggil
// saat halaman selesai dimuat, tanpa perlu klik Replay dulu.
function fitPath(coords) {
  if (!coords || coords.length < 2) return;
  var latMin = 90, latMax = -90, lngMin = 180, lngMax = -180;
  for (var i = 0; i < coords.length; i++) {
    var c = coords[i];
    if (c[0] < latMin) latMin = c[0];
    if (c[0] > latMax) latMax = c[0];
    if (c[1] < lngMin) lngMin = c[1];
    if (c[1] > lngMax) lngMax = c[1];
  }
  map.fitBounds([[latMin, lngMin], [latMax, lngMax]], { padding: [30, 30], maxZoom: 16 });
}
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
  if (d.action === 'fitPath') fitPath(d.coords);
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
  // Rasio kartu foto (HikingCard): 1 = kotak, 4/3, 16/9, 3/4 (portrait)
  double _cardAspect = 1.0;
  // Token generasi replay: setiap klik tombol Replay menaikkan ini dan
  // replay lama dibatalkan — tombol bisa diklik BERULANG KALI (restart),
  // tidak macet "cuma sekali" saat loop lama nyangkut.
  int _replayGen = 0;
  double _replaySpeed = 1.0; // pengali kecepatan replay (0.5x, 1x, 2x, 4x)
  List<List<double>>? _displayCoords; // cache jalur untuk tampilan

  // State ekspor video (anti double-klik + progress angka nyata)
  bool _exportingVideo = false;
  bool _videoCancelled = false;
  String _videoPhase = '';
  double _videoProgress = -1;
  String _videoDetail = '';

  num get _maxElev {
    final trip = widget.trip;
    // Selalu bulatkan — nilai tersimpan bisa desimal panjang
    // (mis. 700.982392839283) yang tampil jelek di UI.
    if (trip.maxElev != null) return trip.maxElev!.round();
    if (trip.path.isEmpty) return 0;
    var mx = 0.0;
    for (final p in trip.path) {
      final e = p.elevation ?? 0;
      if (e > mx) mx = e;
    }
    return mx.round();
  }

  /// Kenaikan elevasi total (ELEV+) dari jalur rekaman: jumlah selisih
  /// POSITIF antar titik elevasi valid. Elevasi <= 0 dianggap data rusak
  /// (lewati tanpa memutus akumulasi).
  double get _elevGain {
    double gain = 0;
    double? prev;
    for (final p in widget.trip.path) {
      final e = p.elevation;
      if (e == null || e <= 0) {
        prev = null;
        continue;
      }
      if (prev != null && e > prev) gain += e - prev;
      prev = e;
    }
    return gain;
  }

  /// Kecepatan rata-rata (km/j) = jarak / durasi. Durasi tersimpan dalam
  /// format "Xj Ym" / "Ym Zs" (getTimeStr di halaman peta).
  double get _avgSpeedKmh {
    final h = _durationHours(widget.trip.durationStr);
    if (h <= 0) return 0;
    return widget.trip.distance.toDouble() / h;
  }

  /// Parse "2j 30m 15s" / "45m 30s" → jam (desimal). Aman untuk input
  /// tidak dikenal (return 0).
  double _durationHours(String s) {
    double min = 0;
    final h = RegExp(r'(\d+(?:\.\d+)?)j').firstMatch(s);
    final m = RegExp(r'(\d+(?:\.\d+)?)m').firstMatch(s);
    final sec = RegExp(r'(\d+(?:\.\d+)?)s').firstMatch(s);
    if (h != null) min += double.parse(h.group(1)!) * 60;
    if (m != null) min += double.parse(m.group(1)!);
    if (sec != null) min += double.parse(sec.group(1)!) / 60;
    return min / 60;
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
    final coords = _displayCoordsCached;
    _runJs('updatePath(${jsonEncode(coords)});');
    // Langsung arahkan peta ke lokasi rekaman + tampilkan jalurnya
    // (tanpa harus klik Replay dulu).
    _runJs('fitPath(${jsonEncode(coords)});');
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
    if (widget.trip.path.length < 2) return;
    // Setiap klik = replay BARU (bisa diulang / restart di tengah jalan).
    final gen = ++_replayGen;
    setState(() => isReplaying = true);
    final coords = _displayCoordsCached;
    final flyMs = (2200 / _replaySpeed).round();
    final stepMs = ((400 / _replaySpeed).round()).clamp(20, 5000).toInt();
    // Kirim koordinat SEKALI, lalu cukup counter per langkah (O(1)).
    _runJs('setReplayCoords(${jsonEncode(coords)});');
    _runJs('flyTo(${coords.first[0]}, ${coords.first[1]}, 16, 45, $flyMs);');
    try {
      await Future.delayed(Duration(milliseconds: flyMs));
      for (var i = 0; i < coords.length; i++) {
        // Replay lama berhenti kalau ada klik baru / halaman ditutup.
        if (!mounted || gen != _replayGen) break;
        _runJs('replayTo(${i + 1});');
        _runJs('easeTo(${coords[i][0]}, ${coords[i][1]}, $stepMs);');
        await Future.delayed(Duration(milliseconds: stepMs));
      }
    } finally {
      // Reset state SELALU terjadi (akhir normal, break, maupun error) —
      // inilah yang mencegah tombol macet "cuma bisa sekali".
      if (mounted && gen == _replayGen) {
        _runJs('updateReplayHead(null, null);');
        setState(() => isReplaying = false);
      }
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
      final n = _xmlEsc(wp.name ?? '');
      gpx +=
          '<wpt lat="${wp.latitude}" lon="${wp.longitude}"><name>$n</name></wpt>';
    }
    gpx += '<trk><name>Trip ${_xmlEsc(trip.date)}</name><trkseg>';
    for (final p in trip.path) {
      gpx += '<trkpt lat="${p.latitude}" lon="${p.longitude}">';
      final e = p.elevation;
      if (e != null && e > 0) gpx += '<ele>$e</ele>';
      final tt = p.time;
      if (tt != null && tt.isNotEmpty) gpx += '<time>${_xmlEsc(tt)}</time>';
      gpx += '</trkpt>';
    }
    gpx += '</trkseg></trk></gpx>';
    return gpx;
  }

  /// Escape karakter khusus XML supaya GPX selalu valid (nama/teks yang
  /// mengandung & < > " ' tidak merusak file → tetap bisa diimpor balik).
  String _xmlEsc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  Future<void> downloadGpx() async {
    try {
      // TANPA mimeTypesFilter: DocumentsUI Android memakai judul file
      // VERBATIM ("Trip_X.gpx") dan tidak menambah ekstensi apa pun.
      // (Filter 'text/xml' dulu membuat file jadi "Trip_X.gpx.xml";
      // 'application/gpx+xml' pun berisiko di-map ke .xml oleh sebagian
      // file manager karena akhiran +xml.)
      final params = SaveFileDialogParams(
        fileName: 'Trip_${widget.trip.id}.gpx',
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

  /// Render replay rute + statistik jadi video MP4 lalu simpan ke galeri.
  /// Anti double-klik (guard) + progress angka nyata (frame N/M, MB).
  Future<void> _exportVideo() async {
    if (_exportingVideo) return;
    if (widget.trip.path.length < 2) {
      _showAlert('Gagal', 'Jalur perjalanan kosong.');
      return;
    }
    setState(() {
      _exportingVideo = true;
      _videoCancelled = false;
      _videoPhase = 'Menyiapkan…';
      _videoProgress = 0;
      _videoDetail = '';
    });
    String? outPath;
    try {
      outPath = await TripVideoExporter().export(
        trip: widget.trip,
        isCancelled: () => _videoCancelled,
        onProgress: (phase, progress, detail) {
          if (!mounted) return;
          setState(() {
            _videoPhase = phase;
            _videoProgress = progress;
            _videoDetail = detail;
          });
        },
      );
    } catch (_) {
      outPath = null;
    }
    if (outPath == null) {
      if (!mounted) return;
      if (!_videoCancelled) _showAlert('Gagal', 'Gagal membuat video.');
      setState(() => _exportingVideo = false);
      return;
    }
    try {
      if (!await Gal.hasAccess()) await Gal.requestAccess();
      await Gal.putVideo(outPath, album: 'Jejak');
      if (!mounted) return;
      _showAlert('Sukses', 'Video tersimpan di galeri.');
    } catch (_) {
      if (!mounted) return;
      _showAlert('Gagal', 'Gagal menyimpan video ke galeri.');
    } finally {
      try {
        File(outPath).deleteSync();
      } catch (_) {}
      if (mounted) setState(() => _exportingVideo = false);
    }
  }

  void _cancelVideoExport() {
    _videoCancelled = true;
    if (mounted) {
      setState(() {
        _videoPhase = 'Membatalkan…';
        _videoDetail = '';
      });
    }
  }

  /// Kartu "Unduh Video Perjalanan" — idle atau progress real saat ekspor.
  Widget _buildVideoCard(AppTheme t) {
    if (_exportingVideo) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _videoPhase,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: t.text,
                  ),
                ),
              ),
              Text(
                _videoDetail,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: t.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: _videoProgress < 0 ? null : _videoProgress,
              minHeight: 6,
              backgroundColor: t.border,
              color: t.accent,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Jangan tutup aplikasi selama proses.',
                  style: TextStyle(fontSize: 10, color: t.textSecondary),
                ),
              ),
              GestureDetector(
                onTap: _cancelVideoExport,
                child: Text(
                  'Batal',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: t.notification,
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    }
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: t.primaryGradient,
          ),
          child: const Icon(Icons.movie_creation_outlined, color: Colors.white, size: 22),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Unduh Video Perjalanan',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: t.text,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Replay rute + statistik jadi MP4, tersimpan di galeri.',
                style: TextStyle(fontSize: 11, color: t.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        GestureDetector(
          onTap: _exportVideo,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              gradient: t.primaryGradient,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text(
              'Buat Video',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    // Batalkan replay yang masih jalan (loop mengecek gen != _replayGen).
    _replayGen++;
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
                                    horizontal: 16,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: t.primary,
                                    borderRadius:
                                        BorderRadius.circular(AppRadii.pill),
                                    boxShadow: [
                                      BoxShadow(
                                        color: t.primary
                                            .withValues(alpha: 0.35),
                                        blurRadius: 10,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.replay,
                                        color: Colors.white,
                                        size: 19,
                                      ),
                                      SizedBox(width: 7),
                                      Text(
                                        'Replay',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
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
                                              ? t.primary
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
                  // Video perjalanan (ekspor MP4)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: t.card,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: t.border),
                      ),
                      child: _buildVideoCard(t),
                    ),
                  ),
                  // Rekap perjalanan (statistik)
                  const SectionHeader(title: 'Rekap Perjalanan'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: AppCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Tanggal di TENGAH card (bukan rata kiri)
                          Center(
                            child: Text(
                              trip.date,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: t.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          // Expanded 1/3 + jarak tetap: tidak pernah
                          // berdempetan walau nilai panjang.
                          Row(
                            children: [
                              Expanded(
                                child: _statBox(
                                  t,
                                  'JARAK',
                                  '${trip.distance.toDouble().toStringAsFixed(2)} km',
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _statBox(
                                    t, 'WAKTU', trip.durationStr),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _statBox(
                                  t,
                                  'ELEV MAKS',
                                  '$_maxElev m',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: _statBox(
                                  t,
                                  'ELEV+',
                                  '${_elevGain.round()} m',
                                  valueColor: t.accent,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _statBox(t, 'PACE', trip.paceStr),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _statBox(
                                  t,
                                  'KEC. RATA',
                                  '${_avgSpeedKmh.toStringAsFixed(1)} km/j',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Hiking card
                  const SectionHeader(title: 'Hiking Card Flex'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: AppCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pamerkan rute siluet dan statistik rekap pendakianmu.',
                            style: TextStyle(
                              fontSize: 12,
                              color: t.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _aspectChips(t),
                          const SizedBox(height: 16),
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
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Chip pemilih rasio kartu foto: 1:1, 4:3, 16:9, 3:4, 9:16.
  Widget _aspectChips(AppTheme t) {
    const opts = <(String, double)>[
      ('1:1', 1.0),
      ('4:3', 4 / 3),
      ('16:9', 16 / 9),
      ('3:4', 3 / 4),
      ('9:16', 9 / 16),
    ];
    // Wrap (bukan Row): kalau layar sempit, chip turun ke baris berikut
    // tanpa overflow.
    return Wrap(
      spacing: 6,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('Rasio', style: t.labelCaps(size: 9)),
        const SizedBox(width: 4),
        for (final o in opts) ...[
          GestureDetector(
            onTap: () => setState(() => _cardAspect = o.$2),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: _cardAspect == o.$2 ? t.primary : t.card,
                borderRadius: BorderRadius.circular(10),
                border: _cardAspect == o.$2
                    ? null
                    : Border.all(color: t.border),
              ),
              child: Text(
                o.$1,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: _cardAspect == o.$2 ? Colors.white : t.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _statBox(AppTheme t, String label, String value, {Color? valueColor}) {
    return Column(
      // Center dalam 1/3 kolomnya: padding kiri/kanan seimbang (dulu rata
      // kiri → teks menggumpal di kiri, banyak ruang kosong di kanan).
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(label, style: t.labelCaps(size: 9)),
        const SizedBox(height: 5),
        Text(
          value,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: valueColor ?? t.text,
            fontFeatures: const [FontFeature.tabularFigures()],
            height: 1.1,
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
            elevGain: '${_elevGain.round()} m',
            avgSpeed: '${_avgSpeedKmh.toStringAsFixed(1)} km/j',
            points: trip.path,
            routeSize: 60,
            aspectRatio: _cardAspect,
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
