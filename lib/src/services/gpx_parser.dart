import 'package:xml/xml.dart';

import '../models.dart';

/// Parser file GPX (format 1.0/1.1) — dipakai untuk IMPOR jalur pendakian
/// dari file .gpx orang lain, ditampilkan di atas peta offline.
///
/// Tahan namespace: `xmlns` di root GPX diabaikan, pencarian elemen
/// berdasarkan nama lokal (`name.local`) supaya file dari sumber mana pun
/// (Strava, Wikiloc, AllTrails, dll) bisa dibaca.

/// Ambil elemen anak berdasarkan nama lokal (abaikan prefix namespace).
Iterable<XmlElement> _childrenNamed(XmlElement parent, String local) =>
    parent.childElements.where((e) => e.name.local == local);

String? _childText(XmlElement parent, String local) {
  for (final e in _childrenNamed(parent, local)) {
    final t = e.innerText.trim();
    if (t.isNotEmpty) return t;
  }
  return null;
}

double? _attrLatLon(XmlElement e, String attr) {
  final v = e.getAttribute(attr);
  if (v == null) return null;
  return double.tryParse(v.trim());
}

/// Parse konten GPX menjadi [GpxData].
/// [fallbackName] dipakai kalau file tidak punya nama track.
///
/// Throws [XmlParserException] kalau konten bukan XML/GPX valid.
GpxData parseGpx(String content, {String fallbackName = 'Jalur GPX'}) {
  final doc = XmlDocument.parse(content);
  final root = doc.rootElement;

  // Nama: metadata > name, atau name di root, atau nama track pertama.
  String? name;
  final metadata = _childrenNamed(root, 'metadata').firstOrNull;
  final metaName = metadata != null ? _childText(metadata, 'name') : null;
  final rootName = _childText(root, 'name');
  name = metaName ?? rootName;

  // Track: trk > trkseg > trkpt
  final tracks = <List<GpxPoint>>[];
  String? trackName;
  for (final trk in _childrenNamed(root, 'trk')) {
    final tn = _childText(trk, 'name');
    trackName ??= tn;
    for (final seg in _childrenNamed(trk, 'trkseg')) {
      final pts = <GpxPoint>[];
      for (final pt in _childrenNamed(seg, 'trkpt')) {
        final lat = _attrLatLon(pt, 'lat');
        final lon = _attrLatLon(pt, 'lon');
        if (lat == null || lon == null) continue;
        final ele = _childText(pt, 'ele');
        final time = _childText(pt, 'time');
        pts.add(GpxPoint(
          latitude: lat,
          longitude: lon,
          elevation: ele != null ? double.tryParse(ele) : null,
          time: time,
        ));
      }
      if (pts.isNotEmpty) tracks.add(pts);
    }
  }

  // Waypoints: wpt (dan rte > rtept dianggap waypoint juga)
  final waypoints = <Waypoint>[];
  for (final wpt in _childrenNamed(root, 'wpt')) {
    final lat = _attrLatLon(wpt, 'lat');
    final lon = _attrLatLon(wpt, 'lon');
    if (lat == null || lon == null) continue;
    waypoints.add(Waypoint(
      latitude: lat,
      longitude: lon,
      name: _childText(wpt, 'name'),
    ));
  }
  for (final rte in _childrenNamed(root, 'rte')) {
    final rn = _childText(rte, 'name');
    name ??= rn;
    for (final rpt in _childrenNamed(rte, 'rtept')) {
      final lat = _attrLatLon(rpt, 'lat');
      final lon = _attrLatLon(rpt, 'lon');
      if (lat == null || lon == null) continue;
      waypoints.add(Waypoint(
        latitude: lat,
        longitude: lon,
        name: _childText(rpt, 'name'),
      ));
    }
  }

  return GpxData(
    name: name ?? trackName ?? fallbackName,
    tracks: tracks,
    waypoints: waypoints,
  );
}

/// Ambil track terpanjang (paling mungkin jalur utama).
List<GpxPoint>? longestTrack(GpxData data) {
  List<GpxPoint>? best;
  for (final t in data.tracks) {
    if (best == null || t.length > best.length) best = t;
  }
  return best;
}
