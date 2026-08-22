import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/mountain_pack.dart';
import '../services/mountains.dart';
import '../theme.dart';
import '../widgets/app_widgets.dart';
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
  bool _kustomExpanded = true; // dropdown daftar gunung kustom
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
    // Kalau dropdown sedang minimize, buka dulu biar progress & daftar
    // area terlihat (bug: terlihat "tidak berfungsi" saat collapsed).
    if (!_kustomExpanded) setState(() => _kustomExpanded = true);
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
              child: Text('Hapus',
                  style: TextStyle(color: ThemeController.instance.theme.notification))),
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
              Text(
                p.total > 0
                    ? '${(p.done / p.total * 100).round().clamp(0, 100)}%'
                    : '...',
                style:
                    TextStyle(fontSize: 12, color: theme.theme.textSecondary),
              ),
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
    // Catat sebagai "peta terakhir dibuka" supaya kartu mini-peta di Home
    // otomatis ter-update (notifier global + prefs) saat user membuka gunung.
    saveLastOpenedMountain(m);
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
    final totalMountains =
        groups?.fold<int>(0, (s, g) => s + g.mountains.length) ?? 0;
    final totalProvinces = groups?.length ?? 0;
    return Scaffold(
      backgroundColor: t.background,
      body: groups == null
          ? const Center(child: CircularProgressIndicator())
          : filtered.isEmpty
              ? const EmptyState(
                  icon: Icons.landscape_outlined,
                  title: 'Gunung tidak ditemukan',
                  message: 'Coba kata kunci lain atau nama provinsi.',
                )
              : ListView(
                  // bottom 110 = ruang konten terakhir di bawah navbar kaca
                  padding: const EdgeInsets.fromLTRB(0, 0, 0, 110),
                  children: [
                    _buildHero(t, totalMountains, totalProvinces),
                    // Beri jarak lebih lega dari search pill
                    Transform.translate(
                      offset: const Offset(0, 8),
                      child: Padding(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 16),
                        child: _myAreasCard(t),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
                      child: Column(
                        children: [
                          for (final g in filtered) _provinceSection(g),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }

  /// Hero header imersif: gradien hutan + siluet gunung + wordmark +
  /// statistik + pencarian (search pill putih di dalam hero).
  Widget _buildHero(AppTheme t, int totalMountains, int totalProvinces) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: MountainBackdrop(
              height: 150,
              layers: [
                AppColors.primaryDark.withValues(alpha: 0.55),
                Colors.white.withValues(alpha: 0.05),
                Colors.white.withValues(alpha: 0.10),
              ],
            ),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('JEJAK',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 4)),
                      const Spacer(),
                      Text(
                          '$totalMountains gunung · $totalProvinces provinsi',
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.7),
                              fontSize: 11,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text('Cari gunung yang akan anda kunjungi',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 27,
                          height: 1.08,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5)),
                  const SizedBox(height: 8),
                  Text('Unduh peta offline & catat perjalananmu.',
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 13)),
                  const SizedBox(height: 18),
                  // Search pill putih (teks gelap tetap di mode gelap)
                  TextField(
                    controller: _searchCtrl,
                    style: const TextStyle(color: Color(0xFF161B17)),
                    decoration: InputDecoration(
                      hintText: 'Cari gunung atau provinsi...',
                      hintStyle:
                          const TextStyle(color: Color(0xFF8A918B)),
                      prefixIcon: const Icon(Icons.search,
                          color: Color(0xFF8A918B)),
                      suffixIcon: _query.isEmpty
                          ? null
                          : GestureDetector(
                              onTap: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                              },
                              child: const Icon(Icons.close,
                                  color: Color(0xFF8A918B), size: 18),
                            ),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(AppRadii.pill),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(AppRadii.pill),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(AppRadii.pill),
                        borderSide:
                            const BorderSide(color: AppColors.accent, width: 2),
                      ),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ],
              ),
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

  /// Card "Gunung Kustom": hero gradien hutan + tambah area + daftar area.
  Widget _myAreasCard(AppTheme t) {
    return AppCard(
      hero: true,
      radius: AppRadii.lg,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            // Saat collapsed card berakhir di header → padding atas/bawah
            // simetris (16/16) biar teks & tombol CENTER, tidak mepet bawah.
            padding: EdgeInsets.fromLTRB(16, _kustomExpanded ? 14 : 16, 14,
                _kustomExpanded ? 6 : 16),
            child: Row(
              children: [
                Icon(Icons.near_me, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Gunung Kustom',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text('Download peta di posisi GPS-mu',
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.7),
                              fontSize: 11.5)),
                    ],
                  ),
                ),
                PillButton(
                  label: 'Tambah',
                  icon: Icons.add,
                  accent: true,
                  busy: _addingArea,
                  onTap: downloadMyArea,
                ),
                const SizedBox(width: 4),
                // Dropdown: sembunyikan/tampilkan daftar area kustom
                GestureDetector(
                  onTap: () => setState(() => _kustomExpanded = !_kustomExpanded),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _kustomExpanded ? Icons.expand_less : Icons.expand_more,
                      color: Colors.white, size: 20),
                  ),
                ),
              ],
            ),
          ),
          if (_kustomExpanded) ...[
          if (_addingArea)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white.withValues(alpha: 0.8)),
                  ),
                  const SizedBox(width: 8),
                  Text('Mencari lokasi GPS...',
                      style: TextStyle(
                          fontSize: 11,
                          color: Colors.white.withValues(alpha: 0.8))),
                ],
              ),
            ),
          if (myAreas.isEmpty && !_addingArea)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
              child: Text(
                'Gunung yang tidak ada di katalog: download peta di posisi GPS, beri nama, tandai puncaknya.',
                style: TextStyle(
                    fontSize: 11,
                    height: 1.4,
                    color: Colors.white.withValues(alpha: 0.65)),
              ),
            ),
          for (final area in myAreas)
            Container(
              margin: const EdgeInsets.fromLTRB(10, 4, 10, 16),
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(Icons.terrain,
                      color: Colors.white.withValues(alpha: 0.8), size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(area.name,
                            style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Colors.white)),
                        Text(
                          area.hasPeak
                              ? 'Puncak: ${area.peakLat!.toStringAsFixed(4)}, ${area.peakLng!.toStringAsFixed(4)}'
                              : 'Belum ada titik puncak',
                          style: TextStyle(
                              fontSize: 10.5,
                              color: Colors.white.withValues(alpha: 0.6)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.map,
                        color: Colors.white.withValues(alpha: 0.9), size: 20),
                    tooltip: 'Buka peta',
                    onPressed: () => openMyAreaMap(area),
                  ),
                  IconButton(
                    icon: Icon(Icons.edit_outlined,
                        color: Colors.white.withValues(alpha: 0.7), size: 18),
                    tooltip: 'Ganti nama',
                    onPressed: () => renameMyArea(area),
                  ),
                  IconButton(
                    icon: Icon(Icons.delete_outline,
                        color: Colors.white.withValues(alpha: 0.7), size: 18),
                    tooltip: 'Hapus',
                    onPressed: () => deleteMyArea(area),
                  ),
                ],
              ),
            ),
          ], // tutup if (_kustomExpanded)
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
      margin: const EdgeInsets.only(bottom: 10),
      decoration: t.cardDeco(),
      clipBehavior: Clip.antiAlias,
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
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                children: [
                  Icon(Icons.location_city, color: t.accent, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(g.region,
                        style: t.title(15)),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: t.accent.withValues(
                          alpha: t.isDark ? 0.18 : 0.10),
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                    child: Text('${g.mountains.length}',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: t.accent)),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    isOpen
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.border, width: 0.5)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: t.accent.withValues(alpha: t.isDark ? 0.16 : 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.terrain, color: t.accent, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _showDetail(m),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.name,
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: t.text)),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(Icons.straighten,
                          color: t.textSecondary, size: 12),
                      const SizedBox(width: 4),
                      Text('${m.elevation} mdpl',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: t.accent)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (downloading)
            const Padding(
              padding: EdgeInsets.all(7),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (ready) ...[
            IconChip(
              icon: Icons.map,
              color: t.success,
              size: 36,
              onTap: () => _openMap(m),
            ),
            const SizedBox(width: 6),
            IconChip(
              icon: Icons.delete_outline,
              color: t.notification,
              size: 36,
              onTap: () => _deletePack(m),
            ),
          ] else
            PillButton(
              label: 'Unduh',
              icon: Icons.download,
              accent: true,
              onTap: () => _downloadPack(m),
            ),
        ],
      ),
    );
  }
}
