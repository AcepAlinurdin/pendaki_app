import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';

/// Utility tile peta: hitung koordinat tile, download tile ke disk.
/// Dipakai oleh paket peta gunung (OpenTopoMap + DEM terrarium).

const String openTopoMapUrl = 'https://tile.opentopomap.org/{z}/{x}/{y}.png';
const String terrariumDemUrl =
    'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png';

class TileCoords {
  final int x;
  final int y;
  final int z;
  TileCoords({required this.x, required this.y, required this.z});
}

TileCoords tileCoords(double lat, double lon, int zoom) {
  final n = (1 << zoom).toDouble();
  final x = ((lon + 180) / 360 * n).floor();
  final latRad = lat * math.pi / 180;
  final y = ((1 -
              (math.log(math.tan(latRad) + 1 / math.cos(latRad)) / math.pi)) /
          2 *
          n)
      .floor();
  return TileCoords(x: x, y: y, z: zoom);
}

List<TileCoords> getTilesForBounds(
  double minLat,
  double minLon,
  double maxLat,
  double maxLon,
  int minZoom,
  int maxZoom,
) {
  final tiles = <TileCoords>[];
  for (var z = minZoom; z <= maxZoom; z++) {
    final topLeft = tileCoords(maxLat, minLon, z);
    final bottomRight = tileCoords(minLat, maxLon, z);
    for (var x = topLeft.x; x <= bottomRight.x; x++) {
      for (var y = topLeft.y; y <= bottomRight.y; y++) {
        tiles.add(TileCoords(x: x, y: y, z: z));
      }
    }
  }
  return tiles;
}

/// Download satu tile ke [baseDir]/z/x/y.png (skip kalau sudah ada).
Future<bool> downloadTileTo(
  String urlTemplate,
  String baseDir,
  int z,
  int x,
  int y,
) async {
  final url = urlTemplate
      .replaceAll('{z}', '$z')
      .replaceAll('{x}', '$x')
      .replaceAll('{y}', '$y');
  final dir =
      '$baseDir$z${Platform.pathSeparator}$x${Platform.pathSeparator}';
  final filePath = '$dir$y.png';

  if (File(filePath).existsSync()) return true;

  try {
    await Directory(dir).create(recursive: true);
    final dio = Dio();
    await dio.download(
      url,
      filePath,
      options: Options(
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
      ),
    );
    return true;
  } catch (_) {
    return false;
  }
}

/// Hitung jumlah file .png di bawah baseDir.
Future<int> countPngTiles(String baseDir) async {
  try {
    final root = Directory(baseDir);
    if (!root.existsSync()) return 0;
    var count = 0;
    await for (final zEnt in root.list()) {
      if (zEnt is! Directory) continue;
      await for (final xEnt in zEnt.list()) {
        if (xEnt is! Directory) continue;
        await for (final f in xEnt.list()) {
          if (f is File && f.path.endsWith('.png')) count++;
        }
      }
    }
    return count;
  } catch (_) {
    return 0;
  }
}

/// file:// URL untuk raster source MapLibre (tile offline dari disk).
String fileTileUrl(String baseDir) {
  var p = baseDir.replaceAll('\\', '/');
  if (!p.startsWith('/')) p = '/$p';
  return 'file://$p{z}/{x}/{y}.png';
}
