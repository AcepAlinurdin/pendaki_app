import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../models.dart';

/// Ekspor trip menjadi video MP4: replay rute beranimasi + statistik,
/// ala "flex video" hiking. Tanpa WebView — frame digambar OFFSCREEN via
/// dart:ui (PictureRecorder) lalu di-encode ke MP4 oleh ffmpeg.
///
/// ffmpeg: package `ffmpeg_kit_flutter_new_min` (fork komunitas ffmpeg-kit
/// yang artifact-nya masih ada di Maven Central: com.antonkarpenko:ffmpeg-kit-min).
/// Encoder `mpeg4` (bawaan FFmpeg, non-GPL) — hasil MP4 kompatibel galeri/WA.
class TripVideoExporter {
  TripVideoExporter({
    this.width = 720,
    this.height = 1280,
    this.fps = 30,
    this.duration = const Duration(seconds: 10),
  });

  final int width;
  final int height;
  final int fps;
  final Duration duration;

  /// Ekspor video. Mengembalikan path file MP4 (frame PNG sementara sudah
  /// dibersihkan), atau null bila gagal/dibatalkan. Panggil [isCancelled]
  /// untuk membatalkan dari luar; file MP4 tetap ada sampai pemanggil
  /// menghapusnya sendiri.
  Future<String?> export({
    required Trip trip,
    bool Function()? isCancelled,
    void Function(String phase, double progress, String detail)? onProgress,
  }) async {
    final cancelled = isCancelled ?? () => false;
    final progressCb = onProgress;
    final tmp = await getTemporaryDirectory();
    final workDir = Directory(
      '${tmp.path}${Platform.pathSeparator}trip_video_${DateTime.now().millisecondsSinceEpoch}',
    );
    final framesDir = Directory('${workDir.path}${Platform.pathSeparator}frames');
    final outFile = File(
      '${workDir.path}${Platform.pathSeparator}Jejak_Trip_${trip.id}.mp4',
    );
    final totalFrames = (fps * duration.inMilliseconds / 1000).round();

    try {
      framesDir.createSync(recursive: true);

      // ---- Siapkan geometri rute sekali untuk SEMUA frame ----
      final pts = _projectPath(_downsample(trip.path));
      if (pts.length < 2) return null;
      final path = ui.Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      final metrics = path.computeMetrics().toList();
      if (metrics.isEmpty) return null;
      final metric = metrics.first;
      final totalLen = metric.length;

      final title = trip.mountainName ?? 'Perjalanan';
      final date = trip.date;
      final dist = '${trip.distance.toDouble().toStringAsFixed(2)} km';
      final dur = trip.durationStr;
      final maxElev = _maxElevOf(trip);
      final elev = '$maxElev m';

      // ---- Render frame PNG ----
      for (var i = 0; i < totalFrames; i++) {
        if (cancelled()) return _cleanup(workDir, null);
        final progress = totalFrames <= 1 ? 1.0 : i / (totalFrames - 1);
        final png = await _renderFrame(
          pts: pts,
          path: path,
          metric: metric,
          totalLen: totalLen,
          progress: progress,
          title: title,
          date: date,
          dist: dist,
          dur: dur,
          elev: elev,
        );
        final file = File(
          '${framesDir.path}${Platform.pathSeparator}frame_${i.toString().padLeft(4, '0')}.png',
        );
        await file.writeAsBytes(png, flush: true);
        progressCb?.call(
          'Membuat frame',
          (i + 1) / totalFrames,
          'frame ${i + 1}/$totalFrames',
        );
      }

      // ---- Encode MP4 ----
      progressCb?.call('Mengenkode video', 0, '0.0 MB');
      final args = <String>[
        '-y',
        '-framerate', '$fps',
        '-i', '${framesDir.path}${Platform.pathSeparator}frame_%04d.png',
        '-c:v', 'mpeg4',
        '-q:v', '4',
        '-pix_fmt', 'yuv420p',
        '-movflags', '+faststart',
        outFile.path,
      ];
      final encodeOk = await _encode(args, totalFrames, cancelled, progressCb);
      if (!encodeOk) return _cleanup(workDir, null);

      if (!outFile.existsSync() || outFile.lengthSync() == 0) {
        return _cleanup(workDir, null);
      }
      // Hapus frame PNG (file MP4 dibiarkan untuk pemanggil/galeri).
      try {
        framesDir.deleteSync(recursive: true);
      } catch (_) {}
      return outFile.path;
    } catch (_) {
      return _cleanup(workDir, null);
    }
  }

  String? _cleanup(Directory workDir, String? keep) {
    try {
      final framesDir = Directory(
        '${workDir.path}${Platform.pathSeparator}frames',
      );
      if (framesDir.existsSync()) framesDir.deleteSync(recursive: true);
      if (keep == null && workDir.existsSync()) workDir.deleteSync(recursive: true);
    } catch (_) {}
    return keep;
  }

  /// Jalankan ffmpeg; progress dari statistics callback (frame ter-encode /
  /// total frame = bar asli) + ukuran file (MB) sebagai angka nyata.
  Future<bool> _encode(
    List<String> args,
    int totalFrames,
    bool Function() cancelled,
    void Function(String phase, double progress, String detail)? onProgress,
  ) {
    final completer = Completer<bool>();
    var lastStat = 0.0;
    Timer? sizeTimer;
    FFmpegSession? session;
    final outPath = args.last;

    try {
      sizeTimer = Timer.periodic(const Duration(milliseconds: 400), (_) {
        if (cancelled()) {
          FFmpegKit.cancel(session?.getSessionId());
          return;
        }
        try {
          final f = File(outPath);
          if (f.existsSync()) {
            final mb = f.lengthSync() / (1024 * 1024);
            if (mb > lastStat) {
              lastStat = mb;
              onProgress?.call(
                'Mengenkode video',
                -1,
                '${mb.toStringAsFixed(1)} MB',
              );
            }
          }
        } catch (_) {}
      });

      session = null;
      FFmpegKit
          .executeWithArgumentsAsync(
        args,
        (s) async {
          sizeTimer?.cancel();
          final rc = await s.getReturnCode();
          completer.complete(ReturnCode.isSuccess(rc));
        },
        null,
        (stats) {
          final frame = stats.getVideoFrameNumber();
          if (frame >= 0 && totalFrames > 0) {
            final p = (frame / totalFrames).clamp(0.0, 1.0);
            onProgress?.call(
              'Mengenkode video',
              p,
              'frame $frame/$totalFrames',
            );
          }
        },
      ).then((s) => session = s);
    } catch (_) {
      sizeTimer?.cancel();
      completer.complete(false);
    }
    return completer.future;
  }

  // ------------------------------------------------------------------
  // Render frame (dart:ui murni — tanpa widget tree)
  // ------------------------------------------------------------------

  Future<Uint8List> _renderFrame({
    required List<ui.Offset> pts,
    required ui.Path path,
    required ui.PathMetric metric,
    required double totalLen,
    required double progress,
    required String title,
    required String date,
    required String dist,
    required String dur,
    required String elev,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // Latar: gradien hutan (tema app)
    final bg = ui.Paint()
      ..shader = ui.Gradient.linear(
        ui.Offset(0, 0),
        ui.Offset(0, height.toDouble()),
        const [Color(0xFF245A39), Color(0xFF0C1F12)],
      );
    canvas.drawRect(ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), bg);

    // Header (di LUAR clip panel — selalu terlihat)
    final headerAlpha = (0.35 + 0.65 * progress).clamp(0.0, 1.0); // fade-in awal
    _paintText(
      canvas,
      'JEJAK',
      44,
      44,
      TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 3,
        color: Colors.white.withValues(alpha: 0.55 * headerAlpha),
      ),
    );
    _paintText(
      canvas,
      title,
      44,
      70,
      TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 34,
        fontWeight: FontWeight.w800,
        color: Colors.white.withValues(alpha: headerAlpha),
      ),
    );
    _paintText(
      canvas,
      date,
      44,
      118,
      TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: Colors.white.withValues(alpha: 0.6 * headerAlpha),
      ),
    );

    // Panel PETA (terang ala OSM) tempat rute digambar — semua isi di-clip
    // ke sudut membulat supaya grid/tekstur/garis tidak keluar panel.
    const panel = ui.Rect.fromLTWH(48, 176, 624, 778);
    canvas.save();
    canvas.clipRRect(
      ui.RRect.fromRectAndRadius(panel, const ui.Radius.circular(36)),
    );
    // daratan (warna peta OSM)
    final land = ui.Paint()..color = const Color(0xFFEDEAE0);
    canvas.drawRect(panel, land);
    // graticule grid halus
    final grid = ui.Paint()
      ..color = const Color(0x1AD8D4C6)
      ..strokeWidth = 1;
    for (var x = 48.0; x <= 672; x += 80) {
      canvas.drawLine(
          ui.Offset(x, panel.top), ui.Offset(x, panel.bottom), grid);
    }
    for (var y = 176.0; y <= 954; y += 80) {
      canvas.drawLine(
          ui.Offset(panel.left, y), ui.Offset(panel.right, y), grid);
    }
    // tekstur terrain (hutan) + air halus — biar terbaca sebagai peta
    final terrain = ui.Paint()..color = const Color(0x24A9C09B);
    canvas.drawCircle(const ui.Offset(210, 330), 170, terrain);
    canvas.drawCircle(const ui.Offset(560, 640), 140, terrain);
    canvas.drawCircle(const ui.Offset(120, 830), 120, terrain);
    final water = ui.Paint()..color = const Color(0x339FC3E2);
    canvas.drawCircle(const ui.Offset(580, 240), 100, water);

    // Rute: ghost (seluruh jalur samar) + garis aktif yang "menggambar".
    // WARNA BIRU #007AFF — sama dengan jalur replay di peta Leaflet.
    final drawLen = totalLen * progress;
    final activePath = drawLen <= 0 ? null : metric.extractPath(0, drawLen);
    if (activePath != null) {
      // casing putih (kontras di peta terang)
      final casing = ui.Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 15
        ..strokeCap = ui.StrokeCap.round
        ..strokeJoin = ui.StrokeJoin.round;
      canvas.drawPath(activePath, casing);
      // garis utama biru
      final line = ui.Paint()
        ..color = const Color(0xFF007AFF)
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 9
        ..strokeCap = ui.StrokeCap.round
        ..strokeJoin = ui.StrokeJoin.round;
      canvas.drawPath(activePath, line);
    }
    // ghost seluruh rute (biru translusen)
    final ghost = ui.Paint()
      ..color = const Color(0x4D3B7DDA)
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round;
    canvas.drawPath(path, ghost);

    // Marker posisi saat ini (putih + inti biru)
    if (drawLen > 0 && totalLen > 0) {
      final tangent = metric.getTangentForOffset(
        math.min(drawLen, totalLen),
      );
      if (tangent != null) {
        final p = tangent.position;
        final ring = ui.Paint()..color = const Color(0xFFFFFFFF);
        canvas.drawCircle(p, 18, ring);
        final core = ui.Paint()..color = const Color(0xFF007AFF);
        canvas.drawCircle(p, 11, core);
      }
    }
    canvas.restore();

    // Border panel peta
    final panelBorder = ui.Paint()
      ..color = const Color(0x33FFFFFF)
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        panel.deflate(1),
        const ui.Radius.circular(35),
      ),
      panelBorder,
    );

    // Statistik (bawah)
    final rule = ui.Paint()..color = const Color(0x26FFFFFF);
    canvas.drawRect(
      ui.Rect.fromLTWH(44, 1010, (width - 88).toDouble(), 2),
      rule,
    );
    _statColumn(canvas, 'JARAK', dist, 0.18);
    _statColumn(canvas, 'WAKTU', dur, 0.5);
    _statColumn(canvas, 'ELEV MAKS', elev, 0.82);

    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) throw StateError('toByteData null');
    return byteData.buffer.asUint8List();
  }

  void _statColumn(ui.Canvas canvas, String label, String value, double cx) {
    final x = width * cx;
    _paintText(
      canvas,
      label,
      x,
      1040,
      TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.2,
        color: const Color(0x8CFFFFFF),
      ),
      center: true,
    );
    _paintText(
      canvas,
      value,
      x,
      1078,
      TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 30,
        fontWeight: FontWeight.w800,
        fontFeatures: const [ui.FontFeature.tabularFigures()],
        color: Colors.white,
      ),
      center: true,
    );
  }

  void _paintText(
    ui.Canvas canvas,
    String text,
    double x,
    double y,
    TextStyle style, {
    bool center = false,
  }) {
    // dart:ui murni — TextPainter/TextSpan widget-layer TIDAK bisa dipakai
    // di sini (beda library), jadi pakai ParagraphBuilder level rendah.
    final pb = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        fontFamily: style.fontFamily,
        fontSize: style.fontSize,
        fontWeight: style.fontWeight,
        fontStyle: style.fontStyle,
        textDirection: ui.TextDirection.ltr,
      ),
    )..pushStyle(
        ui.TextStyle(
          color: style.color,
          letterSpacing: style.letterSpacing,
          fontFeatures: style.fontFeatures,
        ),
      );
    pb.addText(text);
    final paragraph = pb.build()
      ..layout(const ui.ParagraphConstraints(width: 2000));
    final dx = center ? x - paragraph.longestLine / 2 : x;
    canvas.drawParagraph(paragraph, ui.Offset(dx, y));
  }

  // ------------------------------------------------------------------
  // Geometri rute
  // ------------------------------------------------------------------

  /// Proyeksi jalur (lat/lng) ke koordinat layar, fit ke panel rute.
  List<ui.Offset> _projectPath(List<GpxPoint> path) {
    double minLat = double.infinity, maxLat = -double.infinity;
    double minLng = double.infinity, maxLng = -double.infinity;
    for (final p in path) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    final bw = math.max(maxLng - minLng, 1e-9);
    final bh = math.max(maxLat - minLat, 1e-9);
    // area gambar: panel (48,176)-(672,954) minus padding dalam
    const drawW = 600.0;
    const drawH = 700.0;
    // fit penuh: dimensi pembatas mengisi kotak, dimensi lain proporsional.
    // JANGAN clamp scale — input dalam DERAJAT (rute 0.1° butuh scale ribuan;
    // clamp dulu di sini membuat rute jadi titik 1 px).
    final scale = math.min(drawW / bw, drawH / bh);
    final ox = 48 + (624 - bw * scale) / 2;
    final oy = 176 + (778 - bh * scale) / 2;
    final pts = <ui.Offset>[];
    for (final p in path) {
      final x = ox + (p.longitude - minLng) * scale;
      // lat naik = ke atas → flip Y
      final y = oy + (maxLat - p.latitude) * scale;
      pts.add(ui.Offset(x, y));
    }
    return pts;
  }

  /// Downsample maks 1200 titik untuk render (tampilan sama di 720px).
  List<GpxPoint> _downsample(List<GpxPoint> path) {
    const maxPoints = 1200;
    if (path.length <= maxPoints) return path;
    final step = (path.length / maxPoints).ceil();
    final out = <GpxPoint>[];
    for (var i = 0; i < path.length; i += step) {
      out.add(path[i]);
    }
    if (out.last != path.last) out.add(path.last);
    return out;
  }

  num _maxElevOf(Trip trip) {
    if (trip.maxElev != null) return trip.maxElev!;
    if (trip.path.isEmpty) return 0;
    var mx = 0.0;
    for (final p in trip.path) {
      final e = p.elevation ?? 0;
      if (e > mx) mx = e;
    }
    return mx.round();
  }
}
