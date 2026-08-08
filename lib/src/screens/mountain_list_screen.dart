import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/mountain_pack.dart';
import '../services/mountains.dart';
import '../theme.dart';
import 'mountain_map_screen.dart';

/// Tab "Peta Gunung": katalog gunung Indonesia per provinsi.
/// Tiap gunung: Download Peta (OpenTopoMap + DEM 3D, offline) / Buka Peta.
class MountainListScreen extends StatefulWidget {
  const MountainListScreen({super.key});

  @override
  State<MountainListScreen> createState() => _MountainListScreenState();
}

class _MountainListScreenState extends State<MountainListScreen> {
  final ThemeController theme = ThemeController.instance;
  List<MountainGroup>? groups;
  final Map<String, MountainPackStatus> statuses = {};
  final List<MyArea> myAreas = [];
  bool _addingArea = false;
  final _searchCtrl = TextEditingController();
  String _query = '';
  final Set<String> _expanded = {};
  String? _downloadingSlug;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await loadMountains();
    final grouped = groupByRegion(list);
    await _loadMyAreas();
    if (!mounted) return;
    setState(() {
      groups = grouped;
      // Provinsi TERTUTUP default — user tap untuk membuka.
    });
    _refreshStatuses(list);
  }

  Future<void> _loadMyAreas() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('my_areas');
      if (raw == null) return;
      final list = jsonDecode(raw) as List;
      if (!mounted) return;
      setState(() {
        myAreas.clear();
        myAreas.addAll(
            list.map((e) => MyArea.fromJson(e as Map<String, dynamic>)));
      });
    } catch (_) {}
  }

  Future<void> _saveMyAreas() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'my_areas', jsonEncode(myAreas.map((a) => a.toJson()).toList()));
  }

  Future<void> _refreshStatuses([List<Mountain>? list]) async {
    final mountains = list ?? (await loadMountains());
    for (final m in mountains) {
      getMountainPackStatus(m.slug).then((s) {
        if (mounted) setState(() => statuses[m.slug] = s);
      });
    }
    // Status paket area bebas (Peta Lokasi Saya)
    for (final a in myAreas) {
      getMountainPackStatus(a.slug).then((s) {
        if (mounted) setState(() => statuses[a.slug] = s);
      });
    }
  }

  /// Download peta area sekitar posisi GPS (yang tidak ada di katalog gunung).
  Future<void> downloadMyArea() async {
    if (_addingArea) return; // proteksi double-klik
    setState(() => _addingArea = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Aktifkan izin lokasi untuk download area sekitar.')),
          );
        }
        return;
      }
      // Akurasi medium + batas waktu 10 detik biar cepat dapat posisi
      // (download area tidak butuh akurasi cm).
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 10),
        ),
      );
      // Area baru: slug unik per download (bisa download beberapa kali)
      final area = MyArea(
        slug: 'area-${DateTime.now().millisecondsSinceEpoch}',
        name: 'Area Saya ${myAreas.length + 1}',
        lat: pos.latitude,
        lng: pos.longitude,
      );
      setState(() => myAreas.add(area));
      await _saveMyAreas();
      final m = Mountain(
        slug: area.slug,
        name: area.name,
        lat: area.lat,
        lng: area.lng,
        elevation: 0,
        region: 'Area Saya',
        pdf: false,
      );
      await _downloadPack(m);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gagal mendapatkan lokasi GPS.')),
        );
      }
    } finally {
      if (mounted) setState(() => _addingArea = false);
    }
  }

  /// Ganti nama area.
  Future<void> renameMyArea(MyArea area) async {
    final ctrl = TextEditingController(text: area.name);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ganti Nama Area'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Nama area...'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('Simpan')),
        ],
      ),
    );
    if (result == null || result.trim().isEmpty) return;
    final i = myAreas.indexWhere((a) => a.slug == area.slug);
    if (i < 0) return;
    setState(() => myAreas[i] = MyArea(
        slug: area.slug, name: result.trim(), lat: area.lat, lng: area.lng));
    await _saveMyAreas();
  }

  /// Hapus area (paket + daftar).
  Future<void> deleteMyArea(MyArea area) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Hapus ${area.name}?'),
        content: const Text('File peta offline akan dihapus dari penyimpanan.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hapus',
                  style: TextStyle(color: Color(0xFFFF3B30)))),
        ],
      ),
    );
    if (confirmed != true) return;
    await deleteMountainPack(area.slug);
    setState(() => myAreas.removeWhere((a) => a.slug == area.slug));
    statuses.remove(area.slug);
    await _saveMyAreas();
  }

  List<MountainGroup> get _filtered {
    final all = groups ?? const <MountainGroup>[];
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return all;
    return all
        .map((g) => MountainGroup(
              region: g.region,
              mountains: g.mountains
                  .where((m) =>
                      m.name.toLowerCase().contains(q) ||
                      m.region.toLowerCase().contains(q))
                  .toList(),
            ))
        .where((g) => g.mountains.isNotEmpty)
        .toList();
  }

  Future<void> _downloadPack(Mountain m) async {
    setState(() => _downloadingSlug = m.slug);
    final progress =
        ValueNotifier<({int done, int total, String label})>(
            (done: 0, total: 1, label: 'Peta topo'));

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: Text('Download ${m.name}'),
        content: ValueListenableBuilder(
          valueListenable: progress,
          builder: (_, p, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p.label,
                  style:
                      TextStyle(fontSize: 13, color: theme.theme.textSecondary)),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: p.total > 0 ? p.done / p.total : null,
                minHeight: 8,
              ),
              const SizedBox(height: 8),
              Text('${p.done} / ${p.total}',
                  style:
                      TextStyle(fontSize: 12, color: theme.theme.textSecondary)),
              const SizedBox(height: 8),
              const Text(
                  'Download sekali, peta jalan offline selamanya (~2-5 MB).',
                  style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic)),
            ],
          ),
        ),
      ),
    );

    try {
      await downloadMountainPack(m, onProgress: (d, t, l) {
        progress.value = (done: d, total: t, label: l);
      });
    } catch (_) {
      // paket parsial tetap bisa dipakai
    }
    if (!mounted) return;
    Navigator.pop(context); // tutup dialog progres
    setState(() => _downloadingSlug = null);
    final s = await getMountainPackStatus(m.slug);
    if (!mounted) return;
    setState(() => statuses[m.slug] = s);
    if (s.ready) {
      _openMap(m);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Download ${m.name} gagal. Coba lagi.')),
      );
    }
  }

  void _openMap(Mountain m) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => MountainMapScreen(mountain: m)),
    );
  }

  Future<void> _deletePack(Mountain m) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Hapus Peta ${m.name}?'),
        content: const Text('File peta offline akan dihapus dari penyimpanan.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hapus',
                  style: TextStyle(color: Color(0xFFFF3B30)))),
        ],
      ),
    );
    if (confirmed != true) return;
    await deleteMountainPack(m.slug);
    final s = await getMountainPackStatus(m.slug);
    if (mounted) setState(() => statuses[m.slug] = s);
  }

  void _showDetail(Mountain m) {
    final t = theme.theme;
    showModalBottomSheet(
      context: context,
      backgroundColor: t.card,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(m.name,
                style: TextStyle(
                    fontSize: 20, fontWeight: FontWeight.bold, color: t.text)),
            const SizedBox(height: 4),
            Text(m.region,
                style: TextStyle(fontSize: 14, color: t.textSecondary)),
            const SizedBox(height: 16),
            _infoRow(t, Icons.straighten, 'Ketinggian', '${m.elevation} mdpl'),
            const SizedBox(height: 8),
            _infoRow(t, Icons.explore, 'Koordinat puncak',
                '${m.lat.toStringAsFixed(4)}, ${m.lng.toStringAsFixed(4)}'),
            const SizedBox(height: 20),
            const Text('Data: gunungbagging.com — referensi persiapan pendakian.',
                style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic)),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(AppTheme t, IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, color: t.accent, size: 18),
        const SizedBox(width: 10),
        Text('$label: ', style: TextStyle(fontSize: 14, color: t.textSecondary)),
        Text(value,
            style: TextStyle(
                fontSize: 14, fontWeight: FontWeight.w600, color: t.text)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = theme.theme;
    final filtered = _filtered;
    return Scaffold(
      backgroundColor: t.background,
      appBar: AppBar(
        backgroundColor: t.background,
        foregroundColor: t.text,
        title: Text('Peta Gunung',
            style: TextStyle(fontWeight: FontWeight.bold, color: t.text)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              style: TextStyle(color: t.text),
              decoration: InputDecoration(
                hintText: 'Cari gunung / provinsi...',
                hintStyle: TextStyle(color: t.textSecondary),
                prefixIcon: Icon(Icons.search, color: t.textSecondary),
                filled: true,
                fillColor: t.card,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: t.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: t.border),
                ),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: groups == null
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? Center(
                        child: Text('Gunung tidak ditemukan.',
                            style: TextStyle(color: t.textSecondary)))
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                        children: [
                          _myAreasCard(t),
                          const SizedBox(height: 8),
                          for (final g in filtered) _provinceSection(g),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  /// Buka peta gunung kustom + kirim callback puncak.
  void openMyAreaMap(MyArea area) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MountainMapScreen(
          mountain: Mountain(
            slug: area.slug,
            name: area.name,
            lat: area.lat,
            lng: area.lng,
            elevation: 0,
            region: 'Gunung Kustom',
            pdf: false,
          ),
          customArea: area,
          onPeakSet: (lat, lng) => _setPeak(area.slug, lat, lng),
        ),
      ),
    );
  }

  /// Simpan titik puncak ke area + prefs.
  Future<void> _setPeak(String slug, double lat, double lng) async {
    final i = myAreas.indexWhere((a) => a.slug == slug);
    if (i < 0) return;
    setState(() => myAreas[i] =
        myAreas[i].copyWith(peakLat: lat, peakLng: lng));
    await _saveMyAreas();
  }

  /// Card "Gunung Kustom": tambah area baru + daftar area (rename/buka/hapus).
  Widget _myAreasCard(AppTheme t) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.near_me, color: t.accent, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Gunung Kustom',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: t.text)),
                ),
                GestureDetector(
                  onTap: _addingArea ? null : downloadMyArea,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: t.accent,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: _addingArea
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.add, color: Colors.white, size: 16),
                              SizedBox(width: 4),
                              Text('Tambah',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold)),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ),
          if (_addingArea)
            const Padding(
              padding: EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Mencari lokasi GPS...',
                    style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic)),
              ),
            ),
          if (myAreas.isEmpty && !_addingArea)
            const Padding(
              padding: EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Gunung yang tidak ada di katalog: download peta di posisi GPS, beri nama, tandai puncaknya.',
                  style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic),
                ),
              ),
            ),
          for (final area in myAreas)
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                border: Border(
                    top: BorderSide(color: t.border, width: 0.5)),
              ),
              child: Row(
                children: [
                  Icon(Icons.terrain, color: t.textSecondary, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(area.name,
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: t.text)),
                        Text(
                          area.hasPeak
                              ? 'Puncak: ${area.peakLat!.toStringAsFixed(4)}, ${area.peakLng!.toStringAsFixed(4)}'
                              : 'Belum ada titik puncak',
                          style: TextStyle(
                              fontSize: 11, color: t.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.map, color: t.success, size: 22),
                    tooltip: 'Buka peta',
                    onPressed: () => openMyAreaMap(area),
                  ),
                  IconButton(
                    icon: Icon(Icons.edit_outlined,
                        color: t.textSecondary, size: 20),
                    tooltip: 'Ganti nama',
                    onPressed: () => renameMyArea(area),
                  ),
                  IconButton(
                    icon: Icon(Icons.delete_outline,
                        color: t.notification, size: 20),
                    tooltip: 'Hapus',
                    onPressed: () => deleteMyArea(area),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _provinceSection(MountainGroup g) {
    final t = theme.theme;
    // Saat search aktif: paksa semua section terbuka biar hasil terlihat.
    final searching = _query.trim().isNotEmpty;
    final isOpen = _expanded.contains(g.region) || searching;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() {
              if (_expanded.contains(g.region)) {
                _expanded.remove(g.region);
              } else {
                _expanded.add(g.region);
              }
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.location_city, color: t.accent, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(g.region,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: t.text)),
                  ),
                  Text('${g.mountains.length} gunung',
                      style:
                          TextStyle(fontSize: 12, color: t.textSecondary)),
                  Icon(
                    isOpen ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                    color: t.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (isOpen)
            for (final m in g.mountains) _mountainRow(t, m),
        ],
      ),
    );
  }

  Widget _mountainRow(AppTheme t, Mountain m) {
    final s = statuses[m.slug];
    final ready = s?.ready ?? false;
    final downloading = _downloadingSlug == m.slug;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.border, width: 0.5)),
      ),
      child: Row(
        children: [
          Icon(Icons.terrain, color: t.textSecondary, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _showDetail(m),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.name,
                      style: TextStyle(fontSize: 14, color: t.text)),
                  Text('${m.elevation} m',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: t.accent)),
                ],
              ),
            ),
          ),
          if (downloading)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else if (ready) ...[
            IconButton(
              icon: Icon(Icons.map, color: t.success, size: 22),
              tooltip: 'Buka peta offline',
              onPressed: () => _openMap(m),
            ),
            IconButton(
              icon: Icon(Icons.delete_outline, color: t.notification, size: 20),
              tooltip: 'Hapus peta',
              onPressed: () => _deletePack(m),
            ),
          ] else
            IconButton(
              icon: Icon(Icons.download, color: t.accent, size: 22),
              tooltip: 'Download peta',
              onPressed: () => _downloadPack(m),
            ),
        ],
      ),
    );
  }
}
