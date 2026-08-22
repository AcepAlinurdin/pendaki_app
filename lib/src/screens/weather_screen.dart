import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../services/mountains.dart';
import '../services/weather.dart';
import '../theme.dart';

/// Halaman Cuaca: kondisi saat ini + prakiraan per jam + per hari.
///
/// Data bisa dari LOKASI PENGGUNA (GPS) atau GUNUNG pilihan (cari di bar
/// pencarian). Sumber: Open-Meteo (dijalankan saat online). Termasuk
/// prediksi "lautan awan" per hari (pagi & sore) dari tutupan awan
/// rendah/sedang/tinggi. Gagal → keterangan + tombol coba lagi — jangan
/// angka palsu.
class WeatherScreen extends StatefulWidget {
  const WeatherScreen({super.key});

  @override
  State<WeatherScreen> createState() => _WeatherScreenState();
}

class _WeatherScreenState extends State<WeatherScreen> {
  final ThemeController theme = ThemeController.instance;

  MountainWeather? _w;
  bool _loading = true;
  String? _error;
  Mountain? _mountain; // null = posisi GPS user
  double? _gpsAlt; // ketinggian GPS (mdpl), kalau tersedia
  List<Mountain> _mountains = [];

  @override
  void initState() {
    super.initState();
    loadMountains().then((m) {
      if (mounted) setState(() => _mountains = m);
    });
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      MountainWeather w;
      if (_mountain != null) {
        // Cuaca gunung pilihan — koordinat puncak dari katalog
        w = await fetchWeather(_mountain!.lat, _mountain!.lng);
      } else {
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
          _gpsAlt = pos.altitude.isFinite && pos.altitude > 0
              ? pos.altitude
              : null;
          w = await fetchWeather(pos.latitude, pos.longitude);
        } else {
          if (mounted) {
            setState(() {
              _loading = false;
              _error =
                  'Izin lokasi ditolak. Pilih gunung di atas untuk tetap melihat cuaca.';
            });
          }
          return;
        }
      }
      if (mounted) {
        setState(() {
          _w = w;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Gagal mengambil cuaca. Pastikan online & izin lokasi aktif.';
        });
      }
    }
  }

  void _resetToGps() {
    setState(() => _mountain = null);
    _load();
  }

  Future<void> _openSearch() async {
    final picked = await showModalBottomSheet<Mountain>(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.theme.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _MountainSearchSheet(mountains: _mountains),
    );
    if (picked != null) {
      setState(() => _mountain = picked);
      _load();
    }
  }

  static const _wd = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
  static const _monthNames = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];

  String _hmm(String t) => t.length >= 16 ? t.substring(11, 16) : t;

  String _dayLabel(String date) {
    final d = DateTime.tryParse(date);
    if (d == null) return date;
    final wd = _wd[d.weekday - 1];
    return '$wd, ${d.day} ${_monthNames[d.month - 1]}';
  }

  String _fmtClock(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Arah mata angin dari derajat (0 = Utara, 90 = Timur, ...).
  String _windDir(double deg) {
    const dirs = [
      'Utara', 'Timur Laut', 'Timur', 'Tenggara',
      'Selatan', 'Barat Daya', 'Barat', 'Barat Laut',
    ];
    final idx = ((deg % 360) + 22.5) ~/ 45;
    return dirs[idx % 8];
  }

  String _uvLabel(double uv) {
    if (uv < 3) return 'Rendah';
    if (uv < 6) return 'Sedang';
    if (uv < 8) return 'Tinggi';
    if (uv < 11) return 'Sangat tinggi';
    return 'Ekstrem';
  }

  String _km(double meters) {
    final km = meters / 1000;
    return km >= 10 ? '${km.round()} km' : '${km.toStringAsFixed(1)} km';
  }

  /// Dekorasi kartu khas Home: card gelap + stroke muted (bukan t.accent).
  BoxDecoration _cardDeco(AppTheme t, double radius) => BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
            color: t.textSecondary.withValues(alpha: 0.6), width: 1.2),
      );

  @override
  Widget build(BuildContext context) {
    final t = theme.theme;
    return Scaffold(
      backgroundColor: t.background,
      appBar: AppBar(
        backgroundColor: t.background,
        foregroundColor: t.text,
        elevation: 0,
        centerTitle: false,
        title: Text('Cuaca', style: t.title(20)),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Row(
                children: [
                  Expanded(child: _searchBar(t)),
                  const SizedBox(width: 8),
                  _gpsButton(t),
                ],
              ),
            ),
            Expanded(child: _content(t)),
          ],
        ),
      ),
    );
  }

  // ==== Bar pencarian gunung ====
  Widget _searchBar(AppTheme t) {
    final m = _mountain;
    return GestureDetector(
      onTap: _openSearch,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: _cardDeco(t, AppRadii.md),
        child: Row(
          children: [
            Icon(m == null ? Icons.search : Icons.terrain,
                size: 18, color: t.textSecondary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                m == null ? 'Cari gunung untuk lihat cuacanya' : m.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: m == null ? FontWeight.w500 : FontWeight.w700,
                  color: m == null ? t.textSecondary : t.text,
                ),
              ),
            ),
            if (m != null) ...[
              Text('${m.elevation} mdpl',
                  style: TextStyle(fontSize: 11, color: t.textSecondary)),
            ],
          ],
        ),
      ),
    );
  }

  // ==== Tombol posisi GPS (di sebelah bar pencarian) ====
  Widget _gpsButton(AppTheme t) {
    final gpsActive = _mountain == null; // sedang di posisi GPS
    return GestureDetector(
      onTap: gpsActive ? _load : _resetToGps,
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(AppRadii.md),
          border: Border.all(
            color: gpsActive
                ? t.accent.withValues(alpha: 0.7)
                : t.textSecondary.withValues(alpha: 0.6),
            width: 1.2,
          ),
        ),
        child: Icon(
          Icons.my_location,
          size: 20,
          color: gpsActive ? t.accent : t.textSecondary,
        ),
      ),
    );
  }

  Widget _content(AppTheme t) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off, color: t.textSecondary, size: 52),
              const SizedBox(height: 14),
              Text(_error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: t.textSecondary)),
              const SizedBox(height: 16),
              GestureDetector(
                onTap: _load,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  decoration: BoxDecoration(
                    color: t.accent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: t.accent),
                  ),
                  child: Text('Coba lagi',
                      style: TextStyle(
                          color: t.accent, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final w = _w;
    if (w == null) {
      return Center(
          child:
              Text('Tidak ada data', style: TextStyle(color: t.textSecondary)));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        _heroCard(t, w),
        const SizedBox(height: 16),
        _sectionLabel(t, 'Per Jam'),
        const SizedBox(height: 8),
        _hourlyRow(t, w),
        const SizedBox(height: 16),
        _sectionLabel(t, 'Harian'),
        const SizedBox(height: 8),
        _dailyList(t, w),
        const SizedBox(height: 16),
        Center(
          child: Column(
            children: [
              GestureDetector(
                onTap: _load,
                child: Text('Perbarui cuaca',
                    style: TextStyle(
                        color: t.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 6),
              Text(
                'Sumber: Open-Meteo · Diperbarui ${_fmtClock(w.fetchedAt)}',
                style: TextStyle(
                    fontSize: 10.5,
                    color: t.textSecondary.withValues(alpha: 0.7)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sectionLabel(AppTheme t, String s) =>
      Text(s, style: t.labelCaps(size: 11));

  // ==== Kartu kondisi saat ini + grid detail ====
  Widget _heroCard(AppTheme t, MountainWeather w) {
    final info = weatherCodeInfo(w.codeNow);
    final loc = _mountain != null ? _mountain!.name : 'Lokasi saat ini (GPS)';
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDeco(t, AppRadii.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(info.emoji, style: const TextStyle(fontSize: 52)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${w.tempNow.round()}°C', style: t.display(42)),
                    Text(info.label,
                        style: TextStyle(
                            fontSize: 14, color: t.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.my_location, size: 14, color: t.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(loc,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 12, color: t.textSecondary)),
              ),
              Text('Diperbarui ${_fmtClock(w.fetchedAt)}',
                  style: TextStyle(fontSize: 11, color: t.textSecondary)),
            ],
          ),
          const SizedBox(height: 14),
          _metricGrid(t, w),
        ],
      ),
    );
  }

  // ==== Grid detail 5×2: Terasa, Angin, Hembusan, Arah angin, dst ====
  Widget _metricGrid(AppTheme t, MountainWeather w) {
    final alt = _mountain != null
        ? '${_mountain!.elevation} mdpl'
        : (_gpsAlt != null ? '${_gpsAlt!.round()} mdpl' : 'GPS');

    Widget cell(IconData icon, String label, String value) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 13, color: t.textSecondary),
                  const SizedBox(width: 5),
                  Text(label, style: t.labelCaps(size: 8.5)),
                ],
              ),
              const SizedBox(height: 5),
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: t.text)),
            ],
          ),
        );

    Widget vdiv() =>
        Container(width: 1, height: 40, color: t.textSecondary.withValues(alpha: 0.15));
    Widget hdiv() =>
        Container(height: 1, color: t.textSecondary.withValues(alpha: 0.15));

    final gust = w.windGustsNow != null ? '${w.windGustsNow!.round()} km/h' : '—';
    final uv = w.uvNow != null
        ? '${w.uvNow!.round()} · ${_uvLabel(w.uvNow!)}'
        : '—';

    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            cell(Icons.thermostat, 'TERASA',
                w.apparentNow != null ? '${w.apparentNow!.round()}°' : '—'),
            vdiv(),
            cell(Icons.air, 'ANGIN', '${w.windNow.round()} km/h'),
          ],
        ),
        hdiv(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            cell(Icons.air, 'HEMBUSAN', gust),
            vdiv(),
            cell(Icons.explore_outlined, 'ARAH ANGIN',
                w.windDirNow != null ? _windDir(w.windDirNow!) : '—'),
          ],
        ),
        hdiv(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            cell(Icons.water_drop, 'KELEMBAPAN',
                w.humidityNow != null ? '${w.humidityNow!.round()}%' : '—'),
            vdiv(),
            cell(Icons.speed, 'TEKANAN',
                w.pressureNow != null ? '${w.pressureNow!.round()} hPa' : '—'),
          ],
        ),
        hdiv(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            cell(Icons.wb_sunny_outlined, 'INDEKS UV', uv),
            vdiv(),
            cell(Icons.visibility_outlined, 'JARAK PANDANG',
                w.visibilityNow != null ? _km(w.visibilityNow!) : '—'),
          ],
        ),
        hdiv(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            cell(Icons.cloud_outlined, 'AWAN',
                w.cloudNow != null ? '${w.cloudNow!.round()}%' : '—'),
            vdiv(),
            cell(Icons.terrain, 'KETINGGIAN', alt),
          ],
        ),
      ],
    );
  }

  // ==== Strip per jam (24 jam ke depan) ====
  Widget _hourlyRow(AppTheme t, MountainWeather w) {
    final now = DateTime.now();
    final hours = w.hours
        .where((h) {
          final d = DateTime.tryParse(h.time);
          return d != null &&
              !d.isBefore(now.subtract(const Duration(hours: 1)));
        })
        .take(24)
        .toList();
    return SizedBox(
      height: 112,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: hours.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final h = hours[i];
          final info = weatherCodeInfo(h.weatherCode);
          final p = h.precipProb;
          return Container(
            width: 62,
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: _cardDeco(t, AppRadii.md),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(_hmm(h.time),
                    style: t.labelCaps(size: 9, color: t.textSecondary)),
                const SizedBox(height: 5),
                Text(info.emoji, style: const TextStyle(fontSize: 17)),
                const SizedBox(height: 5),
                Text('${h.temp.round()}°',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: t.text)),
                const SizedBox(height: 2),
                SizedBox(
                  height: 12,
                  child: p != null && p >= 20
                      ? Text('💧${p.round()}%',
                          style: TextStyle(
                              fontSize: 8.5, color: t.textSecondary))
                      : null,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ==== Kartu harian (3 hari) ====
  Widget _dailyList(AppTheme t, MountainWeather w) {
    final days = w.days.take(3).toList();
    return Column(
      children: [
        for (var i = 0; i < days.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _dayCard(t, days[i], w),
        ],
      ],
    );
  }

  Widget _dayCard(AppTheme t, WeatherDay d, MountainWeather w) {
    // Kondisi & suhu dari data PER JAM (konsisten dengan strip "Per Jam" —
    // kode harian Open-Meteo sering beda & cenderung mencatat kondisi
    // terparah sepanjang hari).
    final hr = w.hours.where((h) => h.time.startsWith(d.date)).toList();
    final code = _dominantCode(hr, d.weatherCode);
    final info = weatherCodeInfo(code);
    double? tMin, tMax;
    for (final h in hr) {
      if (tMin == null || h.temp < tMin) tMin = h.temp;
      if (tMax == null || h.temp > tMax) tMax = h.temp;
    }
    final minT = tMin ?? d.tempMin;
    final maxT = tMax ?? d.tempMax;

    final pagi = rangeSummary(w.hours, d.date, 5, 9); // pagi 05–09
    final sore = rangeSummary(w.hours, d.date, 15, 19); // sore 15–19
    final seaPagi = seaCloudRangeInfo(w.hours, d.date, 5, 9);
    final seaSore = seaCloudRangeInfo(w.hours, d.date, 15, 19);

    double avgCloud(double? Function(WeatherHour) pick) {
      final v = hr.map(pick).whereType<double>().toList();
      if (v.isEmpty) return 0;
      return v.reduce((a, b) => a + b) / v.length;
    }

    final lo = avgCloud((h) => h.cloudLow).round();
    final mid = avgCloud((h) => h.cloudMid).round();
    final hi = avgCloud((h) => h.cloudHigh).round();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: _cardDeco(t, AppRadii.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_dayLabel(d.date), style: t.title(13.5)),
                    const SizedBox(height: 2),
                    Text('${info.emoji} ${info.label}',
                        style:
                            TextStyle(fontSize: 12, color: t.textSecondary)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${maxT.round()}° / ${minT.round()}°',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: t.text)),
                  const SizedBox(height: 2),
                  Text('Hujan ${d.precipProb?.round() ?? '—'}%',
                      style:
                          TextStyle(fontSize: 11.5, color: t.textSecondary)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _slot(t, 'Pagi 05–09', pagi, w, d.date)),
              const SizedBox(width: 10),
              Expanded(child: _slot(t, 'Sore 15–19', sore, w, d.date)),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: t.textSecondary.withValues(alpha: 0.15)),
          const SizedBox(height: 10),
          Text('LAUTAN AWAN', style: t.labelCaps(size: 9, color: t.textSecondary)),
          const SizedBox(height: 6),
          _seaRow(t, 'Pagi 05–09', seaPagi),
          const SizedBox(height: 4),
          _seaRow(t, 'Sore 15–19', seaSore),
          const SizedBox(height: 10),
          Divider(height: 1, color: t.textSecondary.withValues(alpha: 0.15)),
          const SizedBox(height: 8),
          _detailRow(t, Icons.air, 'Angin maks',
              '${d.windSpeed.round()} km/h · hembusan ${d.windGustsMax?.round() ?? '—'}'),
          _detailRow(t, Icons.thermostat, 'Terasa',
              d.apparentMin != null && d.apparentMax != null
                  ? '${d.apparentMin!.round()}° – ${d.apparentMax!.round()}°'
                  : '—'),
          _detailRow(t, Icons.water_drop, 'Curah hujan',
              d.precipMm != null ? '${d.precipMm!.toStringAsFixed(1)} mm' : '—'),
          _detailRow(t, Icons.wb_sunny_outlined, 'Indeks UV',
              d.uvMax != null
                  ? '${d.uvMax!.round()} · ${_uvLabel(d.uvMax!)}'
                  : '—'),
          _detailRow(
              t,
              Icons.wb_twilight,
              'Matahari',
              (d.sunrise ?? '—') == '—' && (d.sunset ?? '—') == '—'
                  ? '—'
                  : '${d.sunrise ?? '—'} – ${d.sunset ?? '—'}'),
          _detailRow(t, Icons.cloud_outlined, 'Awan R/S/T', '$lo% / $mid% / $hi%'),
        ],
      ),
    );
  }

  /// Slot kecil kondisi per RENTANG: label + suhu + emoji + hujan & angin.
  /// `s.code < 0` = rentang kosong (tidak ada data).
  Widget _slot(AppTheme t, String label, ({double temp, int code}) s,
      MountainWeather w, String date) {
    if (s.code < 0) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: t.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: t.textSecondary.withValues(alpha: 0.25)),
        ),
        child: Text(label,
            style: t.labelCaps(size: 9, color: t.textSecondary)),
      );
    }
    final info = weatherCodeInfo(s.code);
    final range = w.hours.where((h) {
      if (!h.time.startsWith(date)) return false;
      final x = DateTime.tryParse(h.time);
      return x != null && x.hour >= 5 && x.hour <= 19;
    }).toList();
    var precip = 0.0;
    for (final h in range) {
      final p = h.precipProb;
      if (p != null && p > precip) precip = p;
    }
    final wind = range.isEmpty
        ? null
        : range.map((h) => h.windSpeed).reduce((a, b) => a + b) / range.length;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
      decoration: BoxDecoration(
        color: t.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.textSecondary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t.labelCaps(size: 8.5, color: t.textSecondary)),
          const SizedBox(height: 5),
          Row(
            children: [
              Text('${s.temp.round()}°',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: t.text)),
              const SizedBox(width: 5),
              Text(info.emoji, style: const TextStyle(fontSize: 15)),
            ],
          ),
          const SizedBox(height: 3),
          Text('💧${precip.round()}% · 🌬${wind?.round() ?? '—'} km/h',
              style: TextStyle(fontSize: 9.5, color: t.textSecondary)),
        ],
      ),
    );
  }

  /// Baris prediksi lautan awan (dot hijau = berpeluang, abu = tidak).
  Widget _seaRow(AppTheme t, String slotLabel,
      ({String label, bool good, String hours}) s) {
    return Row(
      children: [
        SizedBox(
          width: 70,
          child: Text(slotLabel,
              style: TextStyle(fontSize: 11, color: t.textSecondary)),
        ),
        const SizedBox(width: 8),
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: s.good ? t.success : t.textSecondary,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(s.label,
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: s.good ? t.success : t.text)),
        ),
        if (s.hours.isNotEmpty) ...[
          const SizedBox(width: 6),
          Text(s.hours,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: (s.good && s.hours != 'sudah lewat')
                      ? t.accent
                      : t.textSecondary)),
        ],
      ],
    );
  }

  Widget _detailRow(AppTheme t, IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        children: [
          Icon(icon, size: 13.5, color: t.textSecondary),
          const SizedBox(width: 8),
          Text(label,
              style: TextStyle(fontSize: 12, color: t.textSecondary)),
          const Spacer(),
          Text(value,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w700, color: t.text)),
        ],
      ),
    );
  }

  /// Kode cuaca paling sering muncul pada data per jam `hr` (mode).
  /// `fallback` = kode harian Open-Meteo kalau `hr` kosong.
  int _dominantCode(List<WeatherHour> hr, int fallback) {
    if (hr.isEmpty) return fallback;
    final freq = <int, int>{};
    var best = hr.first.weatherCode;
    var bestCount = 0;
    for (final h in hr) {
      final c = h.weatherCode;
      final n = (freq[c] ?? 0) + 1;
      freq[c] = n;
      if (n > bestCount) {
        bestCount = n;
        best = c;
      }
    }
    return best;
  }
}

/// Bottom sheet pencarian gunung dari katalog (nama / provinsi).
class _MountainSearchSheet extends StatefulWidget {
  final List<Mountain> mountains;
  const _MountainSearchSheet({required this.mountains});

  @override
  State<_MountainSearchSheet> createState() => _MountainSearchSheetState();
}

class _MountainSearchSheetState extends State<_MountainSearchSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final t = ThemeController.instance.theme;
    final q = _q.trim().toLowerCase();
    final results = q.isEmpty
        ? widget.mountains
        : widget.mountains
            .where((m) =>
                m.name.toLowerCase().contains(q) ||
                m.region.toLowerCase().contains(q))
            .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Column(
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              decoration: BoxDecoration(
                color: t.textSecondary.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
              child: TextField(
                autofocus: true,
                onChanged: (v) => setState(() => _q = v),
                style: TextStyle(color: t.text),
                cursorColor: t.accent,
                decoration: InputDecoration(
                  hintText: 'Cari gunung...',
                  hintStyle: TextStyle(color: t.textSecondary),
                  prefixIcon:
                      Icon(Icons.search, color: t.textSecondary, size: 20),
                  filled: true,
                  fillColor: t.background,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: results.isEmpty
                  ? Center(
                      child: Text('Gunung tidak ditemukan',
                          style: TextStyle(color: t.textSecondary)))
                  : ListView.builder(
                      itemCount: results.length,
                      itemBuilder: (_, i) {
                        final m = results[i];
                        return ListTile(
                          dense: true,
                          leading: Icon(Icons.terrain,
                              color: t.accent.withValues(alpha: 0.8), size: 20),
                          title: Text(m.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: t.text)),
                          subtitle: Text('${m.elevation} mdpl · ${m.region}',
                              style: TextStyle(
                                  fontSize: 11.5, color: t.textSecondary)),
                          onTap: () => Navigator.pop(context, m),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
