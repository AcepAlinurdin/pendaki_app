import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import 'storage_root.dart';

/// Prakiraan cuaca per gunung.
///
/// Diambil SAAT download paket peta gunung, disimpan sebagai `weather.json`
/// di dalam paket gunung (offline) — pendaki bisa cek kondisi & prediksi
/// cuaca besok selama pendakian tanpa sinyal.
///
/// Sumber: Open-Meteo (gratis, tanpa API key).
/// - `current`: kondisi saat data diambil (suhu, kode cuaca, angin)
/// - `days`: prakiraan 2 hari (hari ini & besok: suhu, peluang hujan, angin)
/// - `hours`: prakiraan PER JAM 2 hari (48 jam) — breakdown + deteksi
///   peluang "lautan awan" dari tutupan awan rendah/sedang/tinggi.
///
/// Data menjadi basi seiring waktu — viewer punya tombol "Perbarui"
/// yang mengambil ulang saat online. Gagal → data lama tetap dipakai.

class WeatherHour {
  final String time; // 'yyyy-MM-ddTHH:mm'
  final double temp;
  final int weatherCode;
  final double? precipProb; // 0-100
  final double windSpeed; // km/h
  final double? cloudLow; // 0-100, awan rendah (< 2 km)
  final double? cloudMid; // awan menengah (2-6 km)
  final double? cloudHigh; // awan tinggi (> 6 km)
  const WeatherHour({
    required this.time,
    required this.temp,
    required this.weatherCode,
    this.precipProb,
    required this.windSpeed,
    this.cloudLow,
    this.cloudMid,
    this.cloudHigh,
  });

  factory WeatherHour.fromJson(Map<String, dynamic> json) => WeatherHour(
        time: json['time'] as String,
        temp: (json['temp'] as num).toDouble(),
        weatherCode: (json['weatherCode'] as num).toInt(),
        precipProb: json['precipProb'] != null
            ? (json['precipProb'] as num).toDouble()
            : null,
        windSpeed: (json['windSpeed'] as num).toDouble(),
        cloudLow: json['cloudLow'] != null
            ? (json['cloudLow'] as num).toDouble()
            : null,
        cloudMid: json['cloudMid'] != null
            ? (json['cloudMid'] as num).toDouble()
            : null,
        cloudHigh: json['cloudHigh'] != null
            ? (json['cloudHigh'] as num).toDouble()
            : null,
      );

  Map<String, dynamic> toJson() => {
        'time': time,
        'temp': temp,
        'weatherCode': weatherCode,
        if (precipProb != null) 'precipProb': precipProb,
        'windSpeed': windSpeed,
        if (cloudLow != null) 'cloudLow': cloudLow,
        if (cloudMid != null) 'cloudMid': cloudMid,
        if (cloudHigh != null) 'cloudHigh': cloudHigh,
      };
}

class WeatherDay {
  final String date; // 'yyyy-MM-dd'
  final int weatherCode;
  final double tempMax;
  final double tempMin;
  final double? precipProb; // 0-100, null kalau tidak tersedia
  final double windSpeed; // km/h
  const WeatherDay({
    required this.date,
    required this.weatherCode,
    required this.tempMax,
    required this.tempMin,
    this.precipProb,
    required this.windSpeed,
  });

  factory WeatherDay.fromJson(Map<String, dynamic> json) => WeatherDay(
        date: json['date'] as String,
        weatherCode: (json['weatherCode'] as num).toInt(),
        tempMax: (json['tempMax'] as num).toDouble(),
        tempMin: (json['tempMin'] as num).toDouble(),
        precipProb: json['precipProb'] != null
            ? (json['precipProb'] as num).toDouble()
            : null,
        windSpeed: (json['windSpeed'] as num).toDouble(),
      );

  Map<String, dynamic> toJson() => {
        'date': date,
        'weatherCode': weatherCode,
        'tempMax': tempMax,
        'tempMin': tempMin,
        if (precipProb != null) 'precipProb': precipProb,
        'windSpeed': windSpeed,
      };
}

class MountainWeather {
  final int fetchedAt; // epoch ms
  final double tempNow;
  final int codeNow;
  final double windNow;
  final List<WeatherDay> days;
  final List<WeatherHour> hours; // 48 jam
  const MountainWeather({
    required this.fetchedAt,
    required this.tempNow,
    required this.codeNow,
    required this.windNow,
    required this.days,
    this.hours = const [],
  });

  factory MountainWeather.fromJson(Map<String, dynamic> json) =>
      MountainWeather(
        fetchedAt: (json['fetchedAt'] as num).toInt(),
        tempNow: (json['tempNow'] as num).toDouble(),
        codeNow: (json['codeNow'] as num).toInt(),
        windNow: (json['windNow'] as num).toDouble(),
        days: (json['days'] as List? ?? [])
            .map((e) => WeatherDay.fromJson(e as Map<String, dynamic>))
            .toList(),
        hours: (json['hours'] as List? ?? [])
            .map((e) => WeatherHour.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'fetchedAt': fetchedAt,
        'tempNow': tempNow,
        'codeNow': codeNow,
        'windNow': windNow,
        'days': days.map((d) => d.toJson()).toList(),
        'hours': hours.map((h) => h.toJson()).toList(),
      };
}

/// Label + emoji untuk kode cuaca WMO (standar Open-Meteo).
({String label, String emoji}) weatherCodeInfo(int code) {
  if (code == 0) return (label: 'Cerah', emoji: '☀️');
  if (code == 1) return (label: 'Cerah berawan', emoji: '🌤️');
  if (code == 2) return (label: 'Berawan sebagian', emoji: '⛅');
  if (code == 3) return (label: 'Berawan', emoji: '☁️');
  if (code == 45 || code == 48) return (label: 'Kabut', emoji: '🌫️');
  if (code == 51 || code == 53 || code == 55) return (label: 'Gerimis', emoji: '🌦️');
  if (code == 56 || code == 57) return (label: 'Gerimis beku', emoji: '🌧️');
  if (code == 61 || code == 63 || code == 65) return (label: 'Hujan', emoji: '🌧️');
  if (code == 66 || code == 67) return (label: 'Hujan beku', emoji: '🌧️');
  if (code == 71 || code == 73 || code == 75) return (label: 'Salju', emoji: '❄️');
  if (code == 77) return (label: 'Butiran salju', emoji: '❄️');
  if (code == 80 || code == 81 || code == 82) return (label: 'Hujan deras', emoji: '🌧️');
  if (code == 85 || code == 86) return (label: 'Hujan salju', emoji: '❄️');
  if (code == 95) return (label: 'Badai petir', emoji: '⛈️');
  if (code == 96 || code == 99) return (label: 'Badai petir & hujan es', emoji: '⛈️');
  return (label: 'Cuaca $code', emoji: '🌡️');
}

/// Ambil prakiraan cuaca 2 hari dari Open-Meteo (harian + per jam).
/// Throws kalau jaringan/API gagal.
Future<MountainWeather> fetchWeather(double lat, double lng) async {
  final dio = Dio();
  final rs = await dio.get<Map<String, dynamic>>(
    'https://api.open-meteo.com/v1/forecast',
    queryParameters: {
      'latitude': lat,
      'longitude': lng,
      'current': 'temperature_2m,weather_code,wind_speed_10m',
      'daily':
          'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,wind_speed_10m_max',
      // Per jam: suhu, kode cuaca, hujan, angin + tutupan awan per lapisan
      // (untuk deteksi peluang "lautan awan")
      'hourly':
          'temperature_2m,weather_code,precipitation_probability,wind_speed_10m,cloud_cover_low,cloud_cover_mid,cloud_cover_high',
      'timezone': 'auto',
      'forecast_days': 2,
    },
  );
  final data = rs.data ?? <String, dynamic>{};
  final current = (data['current'] as Map?) ?? <String, dynamic>{};
  final daily = (data['daily'] as Map?) ?? <String, dynamic>{};
  final hourly = (data['hourly'] as Map?) ?? <String, dynamic>{};

  final times = (daily['time'] as List?) ?? [];
  final codes = (daily['weather_code'] as List?) ?? [];
  final tmax = (daily['temperature_2m_max'] as List?) ?? [];
  final tmin = (daily['temperature_2m_min'] as List?) ?? [];
  final precip = (daily['precipitation_probability_max'] as List?) ?? [];
  final wind = (daily['wind_speed_10m_max'] as List?) ?? [];

  final days = <WeatherDay>[];
  for (var i = 0; i < times.length; i++) {
    days.add(WeatherDay(
      date: times[i].toString(),
      weatherCode: codes.length > i ? (codes[i] as num).toInt() : 0,
      tempMax: tmax.length > i ? (tmax[i] as num).toDouble() : 0,
      tempMin: tmin.length > i ? (tmin[i] as num).toDouble() : 0,
      precipProb: precip.length > i && precip[i] != null
          ? (precip[i] as num).toDouble()
          : null,
      windSpeed: wind.length > i ? (wind[i] as num).toDouble() : 0,
    ));
  }

  // Parsing data per jam (48 jam)
  final hTimes = (hourly['time'] as List?) ?? [];
  final hTemp = (hourly['temperature_2m'] as List?) ?? [];
  final hCode = (hourly['weather_code'] as List?) ?? [];
  final hPrecip = (hourly['precipitation_probability'] as List?) ?? [];
  final hWind = (hourly['wind_speed_10m'] as List?) ?? [];
  final hLow = (hourly['cloud_cover_low'] as List?) ?? [];
  final hMid = (hourly['cloud_cover_mid'] as List?) ?? [];
  final hHigh = (hourly['cloud_cover_high'] as List?) ?? [];

  final hours = <WeatherHour>[];
  for (var i = 0; i < hTimes.length; i++) {
    hours.add(WeatherHour(
      time: hTimes[i].toString(),
      temp: hTemp.length > i ? (hTemp[i] as num).toDouble() : 0,
      weatherCode: hCode.length > i ? (hCode[i] as num).toInt() : 0,
      precipProb: hPrecip.length > i && hPrecip[i] != null
          ? (hPrecip[i] as num).toDouble()
          : null,
      windSpeed: hWind.length > i ? (hWind[i] as num).toDouble() : 0,
      cloudLow: hLow.length > i && hLow[i] != null
          ? (hLow[i] as num).toDouble()
          : null,
      cloudMid: hMid.length > i && hMid[i] != null
          ? (hMid[i] as num).toDouble()
          : null,
      cloudHigh: hHigh.length > i && hHigh[i] != null
          ? (hHigh[i] as num).toDouble()
          : null,
    ));
  }

  return MountainWeather(
    fetchedAt: DateTime.now().millisecondsSinceEpoch,
    tempNow: (current['temperature_2m'] ?? 0).toDouble(),
    codeNow: (current['weather_code'] ?? 0).toInt(),
    windNow: (current['wind_speed_10m'] ?? 0).toDouble(),
    days: days,
    hours: hours,
  );
}

/// Estimasi peluang "lautan awan" untuk sebuah hari (jam 05:00–09:00,
/// waktu terbaik lautan awan): awan RENDAH tebal di lembah + langit
/// atas bersih → lautan awan terlihat dari puncak.
/// `hours` = jendela jam terbaik (mis. "±06:00–08:00"), kosong kalau
/// statusnya negatif (tidak ada jendela yang layak ditampilkan).
({String label, bool good, String hours}) seaCloudInfo(
    MountainWeather w, WeatherDay day) {
  final date = day.date;
  final morning = w.hours.where((h) {
    if (!h.time.startsWith(date)) return false;
    final t = DateTime.tryParse(h.time);
    if (t == null) return false;
    final hh = t.hour;
    return hh >= 5 && hh <= 9;
  }).toList();
  if (morning.isEmpty) {
    return (label: 'Tidak ada data', good: false, hours: '');
  }

  double avg(double? Function(WeatherHour) pick) {
    final vals = morning.map(pick).whereType<double>().toList();
    if (vals.isEmpty) return 0;
    return vals.reduce((a, b) => a + b) / vals.length;
  }

  final lo = avg((h) => h.cloudLow);
  final mid = avg((h) => h.cloudMid);
  final hi = avg((h) => h.cloudHigh);

  // Jam-jam yang "ramah lautan awan" (awan rendah tebal, atas bersih)
  // dan MASIH di masa depan (jangan tampilkan jendela yang sudah lewat,
  // mis. sekarang siang tapi jendelanya 05:00-07:00 pagi tadi).
  String hhmm(WeatherHour h) =>
      h.time.length >= 16 ? h.time.substring(11, 16) : h.time;
  final now = DateTime.now();
  final goodHours = morning
      .where((h) {
        final t = DateTime.tryParse(h.time);
        if (t == null) return false;
        if (t.isBefore(now)) return false;
        return (h.cloudLow ?? 0) >= 50 &&
            (h.cloudMid ?? 0) < 30 &&
            (h.cloudHigh ?? 0) < 40;
      })
      .toList();
  String window() {
    if (goodHours.isEmpty) return '';
    if (goodHours.length == 1) return '±${hhmm(goodHours.first)}';
    return '±${hhmm(goodHours.first)}–${hhmm(goodHours.last)}';
  }

  // Awan rendah tebal + langit atas bersih → lautan awan khas
  if (lo >= 50 && mid < 30 && hi < 40) {
    final w = window();
    return (label: 'Berpeluang lautan awan',
        good: true,
        // Jendela pagi sudah lewat (sekarang sudah lewat jam 09:00)
        hours: w.isEmpty ? 'sudah lewat' : w);
  }
  if (lo < 30 && mid < 30 && hi < 30) {
    return (label: 'Cerah — tanpa awan', good: true, hours: 'pagi bersih');
  }
  if (lo >= 70) {
    return (label: 'Berkabut tebal', good: false, hours: '');
  }
  return (label: 'Berawan — kecil kemungkinan lautan awan',
      good: false,
      hours: '');
}

/// Path weather.json di dalam paket gunung (root data aplikasi).
Future<String> _weatherPath(String slug) async {
  final root = await getAppDataRoot();
  final sep = Platform.pathSeparator;
  return '$root$sep${'mountain_packs'}$sep$slug$sep${'weather.json'}';
}

Future<void> saveWeather(String slug, MountainWeather w) async {
  final p = await _weatherPath(slug);
  await File(p).writeAsString(jsonEncode(w.toJson()));
}

Future<MountainWeather?> loadWeather(String slug) async {
  try {
    final p = await _weatherPath(slug);
    final f = File(p);
    if (!f.existsSync()) return null;
    return MountainWeather.fromJson(
        jsonDecode(await f.readAsString()) as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
}

/// Ambil + simpan prakiraan cuaca gunung. Gagal (offline/error) → null.
Future<MountainWeather?> refreshWeather(
    String slug, double lat, double lng) async {
  try {
    final w = await fetchWeather(lat, lng);
    await saveWeather(slug, w);
    return w;
  } catch (_) {
    return null;
  }
}
