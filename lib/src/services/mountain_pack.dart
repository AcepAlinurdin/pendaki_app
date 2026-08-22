import 'dart:io';
import 'dart:math' as math;

import 'mountains.dart';
import 'offline_tiles.dart';
import 'storage_root.dart';
import 'weather.dart';

/// Download paket peta gunung: OpenTopoMap (z11-14 + z15 HD dekat puncak)
/// + DEM SRTM terrarium (z10-13) → disimpan di penyimpanan lokal, offline.
/// Ukuran per gunung sekitar 2-5 MB.
///
/// Download ADAPTIF: jumlah paralel menyesuaikan kecepatan sinyal.
/// - Sinyal kencang → otomatis naik sampai 20 tile bersamaan.
/// - Sinyal lambat → otomatis turun sampai 3 biar tetap stabil.

const int _minConcurrency = 3;
const int _maxConcurrency = 20;

Future<String> _packsRoot() async {
  final root = await getAppDataRoot();
  return '$root${Platform.pathSeparator}mountain_packs${Platform.pathSeparator}';
}

Future<String> mountainPackDir(String slug) async {
  final root = await _packsRoot();
  return '$root$slug${Platform.pathSeparator}';
}

Future<String> mountainTopoDir(String slug) async {
  return '${await mountainPackDir(slug)}topo${Platform.pathSeparator}';
}

Future<String> mountainDemDir(String slug) async {
  return '${await mountainPackDir(slug)}dem${Platform.pathSeparator}';
}

class MountainPackStatus {
  final int topoTiles;
  final int demTiles;
  bool get ready => topoTiles > 0;
  const MountainPackStatus({required this.topoTiles, required this.demTiles});
}

Future<MountainPackStatus> getMountainPackStatus(String slug) async {
  final topo = await countPngTiles(await mountainTopoDir(slug));
  final dem = await countPngTiles(await mountainDemDir(slug));
  return MountainPackStatus(topoTiles: topo, demTiles: dem);
}

/// Download tile adaptif: concurrency naik saat kencang, turun saat lambat.
Future<void> _downloadTilesAdaptive(
  String urlTemplate,
  String dir,
  List<TileCoords> tiles, {
  required void Function(int done) onDone,
}) async {
  var concurrency = 6; // mulai tengah, lalu menyesuaikan
  var done = 0;
  final stopwatch = Stopwatch();
  for (var i = 0; i < tiles.length; i += concurrency) {
    final batch = tiles.skip(i).take(concurrency).toList();
    stopwatch
      ..reset()
      ..start();
    await Future.wait(
        batch.map((t) => downloadTileTo(urlTemplate, dir, t.z, t.x, t.y)));
    stopwatch.stop();
    done += batch.length;
    onDone(done);
    final perTileMs = stopwatch.elapsedMilliseconds / batch.length;
    if (perTileMs < 250) {
      // Kencang: naikkan paralel (maks 20)
      concurrency = math.min(_maxConcurrency, concurrency + 2);
    } else if (perTileMs > 1500) {
      // Lambat: turunkan paralel (min 3) biar stabil
      concurrency = math.max(_minConcurrency, concurrency - 2);
    }
  }
}

/// Download paket peta gunung. [onProgress](done, total, label).
Future<void> downloadMountainPack(
  Mountain m, {
  required void Function(int done, int total, String label) onProgress,
}) async {
  final slug = m.slug;
  final minLat = m.lat - m.bboxHalf;
  final maxLat = m.lat + m.bboxHalf;
  final minLon = m.lng - m.bboxHalf;
  final maxLon = m.lng + m.bboxHalf;

  final topoDir = await mountainTopoDir(slug);
  final demDir = await mountainDemDir(slug);

  // Fase 1: OpenTopoMap z11-14 (area gunung)
  final topoTiles =
      getTilesForBounds(minLat, minLon, maxLat, maxLon, 11, 14);
  // Fase 1b: z15 HD khusus area dekat puncak (biar tidak blur saat zoom)
  final innerHalf = m.bboxHalf * 0.5;
  final hdTiles = getTilesForBounds(
      m.lat - innerHalf, m.lng - innerHalf, m.lat + innerHalf,
      m.lng + innerHalf, 15, 15);
  // Fase 2: DEM terrarium z10-13 (buat ELEVASI akurat)
  final demTiles =
      getTilesForBounds(minLat, minLon, maxLat, maxLon, 10, 13);

  final total = topoTiles.length + hdTiles.length + demTiles.length + 1;
  var done = 0;
  onProgress(done, total, 'Peta topo');
  await _downloadTilesAdaptive(openTopoMapUrl, topoDir, topoTiles,
      onDone: (d) {
    done = d;
    onProgress(done, total, 'Peta topo');
  });

  onProgress(done, total, 'Detail HD puncak');
  await _downloadTilesAdaptive(openTopoMapUrl, topoDir, hdTiles, onDone: (d) {
    done += d;
    onProgress(done, total, 'Detail HD puncak');
  });

  onProgress(done, total, 'Data 3D (DEM)');
  await _downloadTilesAdaptive(terrariumDemUrl, demDir, demTiles,
      onDone: (d) {
    done += d;
    onProgress(done, total, 'Data 3D (DEM)');
  });

  // Fase 3: prakiraan cuaca 2 hari (Open-Meteo) → weather.json di paket.
  // Gagal (offline/error) → paket tetap jadi, hanya tanpa data cuaca.
  onProgress(done, total, 'Perkiraan cuaca 2 hari');
  await refreshWeather(slug, m.lat, m.lng);
  done += 1;

  onProgress(total, total, 'Selesai');
}

Future<void> deleteMountainPack(String slug) async {
  try {
    final d = Directory(await mountainPackDir(slug));
    if (d.existsSync()) await d.delete(recursive: true);
  } catch (_) {}
}
