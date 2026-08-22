import 'dart:math';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../services/mountain_pack.dart';
import '../services/mountains.dart';
import '../services/weather.dart';
import '../theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/calendar_home.dart';
import '../widgets/mini_mountain_map.dart';
import 'checklist_screen.dart';
import 'compass_screen.dart';
import 'history_screen.dart';
import 'mountain_map_screen.dart';
import 'weather_screen.dart';

/// Tab "Home" — halaman beranda kurasi bergaya referensi.
///
/// Meniru layout contoh (header sapaan + cuaca, judul besar, pill filter,
/// kartu unggulan besar dengan stats + tombol Start Trip, dan deretan
/// gunung populer). Semua angka/konten dari katalog nyata (mountains.json)
/// + cuaca Open-Meteo — tidak ada placeholder palsu.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ThemeController theme = ThemeController.instance;
  List<Mountain>? _mountains; // diurutkan ketinggian turun
  Mountain? _lastOpened; // gunung yang peta terakhir dibuka (mini-peta)
  Mountain? _featured; // gunung acak (showcase) saat belum ada riwayat
  final Random _rng = Random();
  MountainWeather? _weather; // cuaca di LOKASI SEKARANG (GPS), bukan puncak

  @override
  void initState() {
    super.initState();
    // Refresh kartu mini-peta realtime ketika MountainMapScreen membuka
    // peta gunung lain (notifier global di mountains.dart).
    lastOpenedMountainNotifier.addListener(_onLastOpenedChanged);
    _load();
  }

  @override
  void dispose() {
    lastOpenedMountainNotifier.removeListener(_onLastOpenedChanged);
    super.dispose();
  }

  void _onLastOpenedChanged() {
    if (!mounted) return;
    setState(() => _lastOpened = lastOpenedMountainNotifier.value);
  }

  Future<void> _load() async {
    final all = await loadMountains();
    final sorted = [...all]..sort((a, b) => b.elevation.compareTo(a.elevation));
    // Gunung peta terakhir dibuka: pilih notifier (live) atau disk (cold start).
    final last = lastOpenedMountainNotifier.value ?? await lastOpenedMountain();
    lastOpenedMountainNotifier.value = last; // sinkron + picu listener
    if (!mounted) return;
    setState(() {
      _mountains = sorted;
      _lastOpened = last;
      // Showcase gunung acak hanya relevan saat belum ada riwayat peta.
      _featured = sorted.isEmpty ? null : sorted[_rng.nextInt(sorted.length)];
    });
    _loadWeather();
  }

  /// Cuaca untuk posisi pengguna SAAT INI (bukan puncak gunung).
  /// Kalau GPS tidak tersedia/tidak diizinkan, jangan tampilkan suhu
  /// puncak yang menyesatkan — biarkan null (chip tampil "--°").
  Future<void> _loadWeather() async {
    MountainWeather? w;
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.whileInUse ||
          perm == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 12),
          ),
        );
        w = await fetchWeather(pos.latitude, pos.longitude);
      }
    } catch (_) {
      w = null;
    }
    if (mounted) setState(() => _weather = w);
  }

  List<Mountain> get _populer {
    // Kecualikan gunung yang lagi tampil di kartu atas (mini-peta saat ada
    // riwayat, atau showcase acak saat belum ada) biar tidak dobel.
    final shown = _lastOpened?.slug ?? _featured?.slug;
    final all = (_mountains ?? const <Mountain>[])
        .where((m) => m.slug != shown)
        .toList();
    return all.take(8).toList();
  }

  String _level(int e) {
    if (e >= 3500) return 'Expert';
    if (e >= 3000) return 'Sulit';
    if (e >= 2000) return 'Menengah';
    return 'Mudah';
  }

  @override
  Widget build(BuildContext context) {
    final t = theme.theme;
    final m = _mountains;
    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: m == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 110),
                children: [
                  _header(t),
                  const SizedBox(height: 16),
                  if (_lastOpened != null)
                    _lastOpenedCard(t, _lastOpened!)
                  else
                    _featuredCard(t),
                  const SectionHeader(
                      title: 'Fitur Lainnya',
                      padding: EdgeInsets.fromLTRB(0, 20, 20, 10)),
                  _logisticsRow(t),
                  const SizedBox(height: 4),
                  const SectionHeader(
                      title: 'Kalender Pendaki',
                      padding: EdgeInsets.fromLTRB(0, 20, 20, 10)),
                  const HomeCalendar(),
                  const SizedBox(height: 14),
                  const SectionHeader(
                      title: 'Gunung Populer',
                      padding: EdgeInsets.fromLTRB(0, 20, 20, 10)),
                  _populerRow(t),
                ],
              ),
      ),
    );
  }

  // ==== Header: judul + chip cuaca ====
  Widget _header(AppTheme t) {
    final info = _weather != null ? weatherCodeInfo(_weather!.codeNow) : null;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('JEJAK',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 4,
                      color: t.accent)),
              const SizedBox(height: 4),
              Text('Jelajah Gunung Indonesia', style: t.display(24)),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: t.card,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(color: t.textSecondary.withValues(alpha: 0.6), width: 1.2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(info?.emoji ?? '☀️', style: const TextStyle(fontSize: 14)),
              const SizedBox(width: 6),
              Text('Weather', style: t.labelCaps(size: 9.5)),
              const SizedBox(width: 6),
              Text(
                _weather != null ? '${_weather!.tempNow.round()}°' : '--°',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: t.text),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ==== Kartu gunung acak (showcase, TIDAK bisa diklik) ====
  // Muncul hanya saat BELUM ada riwayat peta terakhir dibuka. Kembali ke
  // gaya awal: panel hutan tua + siluet, label provinsi, nama putih, chip
  // elevasi+level. Tanpa GestureDetector / tombol — murni showcase.
  Widget _featuredCard(AppTheme t) {
    final m = _featured;
    if (m == null) return const SizedBox.shrink();
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -20,
            bottom: -16,
            width: 200,
            child: MountainBackdrop(
              height: 120,
              layers: [
                AppColors.primaryDark.withValues(alpha: 0.55),
                Colors.white.withValues(alpha: 0.06),
                Colors.white.withValues(alpha: 0.10),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.region.toUpperCase(),
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                      color: t.accent),
                ),
                const SizedBox(height: 6),
                Text(
                  m.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 22,
                      height: 1.1,
                      fontWeight: FontWeight.w800,
                      color: Colors.white),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _chip2(t, '${m.elevation} mdpl'),
                    const SizedBox(width: 6),
                    _chip2(t, _level(m.elevation)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==== Kartu gunung peta terakhir dibuka (info kiri + mini-peta kanan) ====
  Widget _lastOpenedCard(AppTheme t, Mountain m) {
    return GestureDetector(
      onTap: () => _openMountainMap(m),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.all(Radius.circular(20)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            // Siluet hutan di pojok kanan-bawah (sama seperti kartu unggulan dulu)
            Positioned(
              right: -16,
              bottom: -16,
              width: 200,
              child: MountainBackdrop(
                height: 140,
                layers: [
                  AppColors.primaryDark.withValues(alpha: 0.55),
                  Colors.white.withValues(alpha: 0.06),
                  Colors.white.withValues(alpha: 0.10),
                ],
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // KIRI: info gunung. Padding tebal biar tidak mepet tepi; teks
                // di atas + hint 'Buka peta' di bawah (mengisi ruang vertikal).
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 18, 12, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PETA TERAKHIR',
                          style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.4,
                              color: t.accent),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          m.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 19,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
                              color: Colors.white),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          m.region,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11.5,
                              color: Colors.white.withValues(alpha: 0.75)),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            _chip2(t, '${m.elevation} mdpl'),
                            _chip2(t, _level(m.elevation)),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Buka peta',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: t.accent)),
                            Icon(Icons.chevron_right, size: 16, color: t.accent),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                // KANAN: mini peta gunung, dibingkai garis putih tipis.
                // IgnorePointer: biar tap di area peta tembus ke GestureDetector
                // kartu (langsung buka peta), tidak tertelan platform view MapLibre.
                Padding(
                  padding:
                      const EdgeInsets.only(right: 12, top: 12, bottom: 12),
                  child: IgnorePointer(
                    child: SizedBox(
                      width: 138,
                      height: 138,
                      // ClipRRect membulatkan peta biar tidak kotak-kotak tegas.
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Stack(
                          children: [
                            Positioned.fill(child: MiniMountainMap(mountain: m)),
                            Positioned.fill(
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                      color: Colors.white
                                          .withValues(alpha: 0.35),
                                      width: 1.5),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Buka peta gunung penuh dari kartu mini-peta. Kalau paket offline belum
  /// didownload, jangan buka peta kosong — arahkan untuk unduh dulu.
  Future<void> _openMountainMap(Mountain m) async {
    final status = await getMountainPackStatus(m.slug);
    if (!mounted) return;
    if (status.ready) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => MountainMapScreen(mountain: m)),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Unduh peta ${m.name} dulu di tab Gunung untuk membukanya.')),
      );
    }
  }

  Widget _chip2(AppTheme t, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: t.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
            fontSize: 10, fontWeight: FontWeight.w700, color: t.accent),
      ),
    );
  }

  // ==== Logistik & Bersama (Patungan + Peralatan) ====
  void _open(Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  Widget _logisticsRow(AppTheme t) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _featureTile(
                t,
                icon: Icons.explore,
                title: 'Kompas',
                subtitle: 'Arah & ketinggian',
                onTap: () => _open(const CompassScreen()),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _featureTile(
                t,
                icon: Icons.history,
                title: 'Riwayat Pendakian',
                subtitle: 'Lihat semua perjalananmu',
                onTap: () => _open(const HistoryScreen()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _featureTile(
                t,
                icon: Icons.checklist,
                title: 'Peralatan',
                subtitle: 'Packing list',
                onTap: () => _open(const ChecklistScreen()),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _featureTile(
                t,
                icon: Icons.cloud_outlined,
                title: 'Cuaca',
                subtitle: 'Prakiraan lokasi',
                onTap: () => _open(const WeatherScreen()),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _featureTile(AppTheme t,
      {required IconData icon,
      required String title,
      required String subtitle,
      required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: t.textSecondary.withValues(alpha: 0.6), width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: t.accent.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: t.accent, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: t.text)),
                  const SizedBox(height: 1),
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10, color: t.textSecondary)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==== Deretan gunung populer ====
  Widget _populerRow(AppTheme t) {
    final list = _populer;
    if (list.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text('Belum ada gunung.'),
      );
    }
    return SizedBox(
      height: 168,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: list.length,
        itemBuilder: (_, i) => _populerCard(t, list[i]),
      ),
    );
  }

  Widget _populerCard(AppTheme t, Mountain m) {
    return Container(
      width: 148,
      margin: const EdgeInsets.only(right: 12),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
            color: t.textSecondary.withValues(alpha: 0.6), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 60,
            width: double.infinity,
            decoration: const BoxDecoration(
              color: Color(0xFF16241A),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(20),
                topRight: Radius.circular(20),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: const MountainBackdrop(
              height: 60,
              layers: [Color(0xFF24452C), Color(0xFF2C5A38)],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.title(13.5)),
                const SizedBox(height: 2),
                Text('${m.elevation} mdpl',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: t.accent)),
                const SizedBox(height: 2),
                Text(m.region,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 10.5, color: t.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
