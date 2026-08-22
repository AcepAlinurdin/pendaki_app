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
  final double? apparentTemp; // terasa seperti (°C)
  final double? humidity; // kelembapan relatif (%)
  final double? windGusts; // hembusan angin (km/h)
  final double? precipMm; // curah hujan (mm)
  final double? uvIndex; // indeks UV
  final double? cloudCover; // tutupan awan total (%)
  const WeatherHour({
    required this.time,
    required this.temp,
    required this.weatherCode,
    this.precipProb,
    required this.windSpeed,
    this.cloudLow,
    this.cloudMid,
    this.cloudHigh,
    this.apparentTemp,
    this.humidity,
    this.windGusts,
    this.precipMm,
    this.uvIndex,
    this.cloudCover,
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
        apparentTemp: json['apparentTemp'] != null
            ? (json['apparentTemp'] as num).toDouble()
            : null,
        humidity: json['humidity'] != null
            ? (json['humidity'] as num).toDouble()
            : null,
        windGusts: json['windGusts'] != null
            ? (json['windGusts'] as num).toDouble()
            : null,
        precipMm: json['precipMm'] != null
            ? (json['precipMm'] as num).toDouble()
            : null,
        uvIndex: json['uvIndex'] != null
            ? (json['uvIndex'] as num).toDouble()
            : null,
        cloudCover: json['cloudCover'] != null
            ? (json['cloudCover'] as num).toDouble()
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
        if (apparentTemp != null) 'apparentTemp': apparentTemp,
        if (humidity != null) 'humidity': humidity,
        if (windGusts != null) 'windGusts': windGusts,
        if (precipMm != null) 'precipMm': precipMm,
        if (uvIndex != null) 'uvIndex': uvIndex,
        if (cloudCover != null) 'cloudCover': cloudCover,
      };
}

class WeatherDay {
  final String date; // 'yyyy-MM-dd'
  final int weatherCode;
  final double tempMax;
  final double tempMin;
  final double? precipProb; // 0-100, null kalau tidak tersedia
  final double windSpeed; // km/h
  final String? sunrise; // 'HH:MM'
  final String? sunset; // 'HH:MM'
  final double? uvMax; // indeks UV maksimum
  final double? precipMm; // curah hujan total (mm)
  final double? windGustsMax; // hembusan angin maks (km/h)
  final double? apparentMax; // terasa seperti maks (°C)
  final double? apparentMin; // terasa seperti min (°C)
  const WeatherDay({
    required this.date,
    required this.weatherCode,
    required this.tempMax,
    required this.tempMin,
    this.precipProb,
    required this.windSpeed,
    this.sunrise,
    this.sunset,
    this.uvMax,
    this.precipMm,
    this.windGustsMax,
    this.apparentMax,
    this.apparentMin,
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
        sunrise: json['sunrise'] as String?,
        sunset: json['sunset'] as String?,
        uvMax: json['uvMax'] != null
            ? (json['uvMax'] as num).toDouble()
            : null,
        precipMm: json['precipMm'] != null
            ? (json['precipMm'] as num).toDouble()
            : null,
        windGustsMax: json['windGustsMax'] != null
            ? (json['windGustsMax'] as num).toDouble()
            : null,
        apparentMax: json['apparentMax'] != null
            ? (json['apparentMax'] as num).toDouble()
            : null,
        apparentMin: json['apparentMin'] != null
            ? (json['apparentMin'] as num).toDouble()
            : null,
      );

  Map<String, dynamic> toJson() => {
        'date': date,
        'weatherCode': weatherCode,
        'tempMax': tempMax,
        'tempMin': tempMin,
        if (precipProb != null) 'precipProb': precipProb,
        'windSpeed': windSpeed,
        if (sunrise != null) 'sunrise': sunrise,
        if (sunset != null) 'sunset': sunset,
        if (uvMax != null) 'uvMax': uvMax,
        if (precipMm != null) 'precipMm': precipMm,
        if (windGustsMax != null) 'windGustsMax': windGustsMax,
        if (apparentMax != null) 'apparentMax': apparentMax,
        if (apparentMin != null) 'apparentMin': apparentMin,
      };
}

class MountainWeather {
  final int fetchedAt; // epoch ms
  final double tempNow;
  final int codeNow;
  final double windNow;
  final double? apparentNow; // terasa seperti (°C)
  final double? humidityNow; // kelembapan relatif (%)
  final double? windGustsNow; // hembusan angin (km/h)
  final double? uvNow; // indeks UV
  final double? cloudNow; // tutupan awan total (%)
  final double? pressureNow; // tekanan permukaan (hPa)
  final double? visibilityNow; // jarak pandang (meter)
  final double? windDirNow; // arah angin (derajat)
  final List<WeatherDay> days;
  final List<WeatherHour> hours; // 48 jam
  const MountainWeather({
    required this.fetchedAt,
    required this.tempNow,
    required this.codeNow,
    required this.windNow,
    this.apparentNow,
    this.humidityNow,
    this.windGustsNow,
    this.uvNow,
    this.cloudNow,
    this.pressureNow,
    this.visibilityNow,
    this.windDirNow,
    required this.days,
    this.hours = const [],
  });

  factory MountainWeather.fromJson(Map<String, dynamic> json) =>
      MountainWeather(
        fetchedAt: (json['fetchedAt'] as num).toInt(),
        tempNow: (json['tempNow'] as num).toDouble(),
        codeNow: (json['codeNow'] as num).toInt(),
        windNow: (json['windNow'] as num).toDouble(),
        apparentNow: json['apparentNow'] != null
            ? (json['apparentNow'] as num).toDouble()
            : null,
        humidityNow: json['humidityNow'] != null
            ? (json['humidityNow'] as num).toDouble()
            : null,
        windGustsNow: json['windGustsNow'] != null
            ? (json['windGustsNow'] as num).toDouble()
            : null,
        uvNow: json['uvNow'] != null
            ? (json['uvNow'] as num).toDouble()
            : null,
        cloudNow: json['cloudNow'] != null
            ? (json['cloudNow'] as num).toDouble()
            : null,
        pressureNow: json['pressureNow'] != null
            ? (json['pressureNow'] as num).toDouble()
            : null,
        visibilityNow: json['visibilityNow'] != null
            ? (json['visibilityNow'] as num).toDouble()
            : null,
        windDirNow: json['windDirNow'] != null
            ? (json['windDirNow'] as num).toDouble()
            : null,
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
        if (apparentNow != null) 'apparentNow': apparentNow,
        if (humidityNow != null) 'humidityNow': humidityNow,
        if (windGustsNow != null) 'windGustsNow': windGustsNow,
        if (uvNow != null) 'uvNow': uvNow,
        if (cloudNow != null) 'cloudNow': cloudNow,
        if (pressureNow != null) 'pressureNow': pressureNow,
        if (visibilityNow != null) 'visibilityNow': visibilityNow,
        if (windDirNow != null) 'windDirNow': windDirNow,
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

/// Ringkasan sebuah RENTANG jam (pagi 05–09 / sore 15–19) pada `date`:
/// temp = rata-rata suhu rentang; code = kode cuaca jam yang paling dekat ke
/// titik tengah rentang (representatif). `code < 0` kalau rentang kosong.
/// Dipakai bersama oleh halaman Cuaca & kartu cuaca di halaman gunung.
({double temp, int code}) rangeSummary(
    List<WeatherHour> hours, String date, int from, int to) {
  final inRange = hours.where((h) {
    if (!h.time.startsWith(date)) return false;
    final t = DateTime.tryParse(h.time);
    return t != null && t.hour >= from && t.hour <= to;
  }).toList();
  if (inRange.isEmpty) return (temp: 0, code: -1);
  final temp =
      inRange.map((h) => h.temp).reduce((a, b) => a + b) / inRange.length;
  final mid = (from + to) / 2.0;
  late WeatherHour rep = inRange.first;
  var repDelta = 999.0;
  for (final h in inRange) {
    final t = DateTime.tryParse(h.time);
    if (t == null) continue;
    final delta = (t.hour - mid).abs().toDouble();
    if (delta < repDelta) {
      repDelta = delta;
      rep = h;
    }
  }
  return (temp: temp, code: rep.weatherCode);
}

/// Ambil prakiraan cuaca dari Open-Meteo (harian + per jam).
/// Lokasi bisa koordinat GPS user ATAU koordinat gunung pilihan.
/// Throws kalau jaringan/API gagal.
Future<MountainWeather> fetchWeather(double lat, double lng) async {
  final dio = Dio();
  final rs = await dio.get<Map<String, dynamic>>(
    'https://api.open-meteo.com/v1/forecast',
    queryParameters: {
      'latitude': lat,
      'longitude': lng,
      'current':
          'temperature_2m,relative_humidity_2m,apparent_temperature,weather_code,cloud_cover,surface_pressure,wind_speed_10m,wind_direction_10m,wind_gusts_10m,visibility',
      'daily':
          'weather_code,temperature_2m_max,temperature_2m_min,apparent_temperature_max,apparent_temperature_min,sunrise,sunset,uv_index_max,precipitation_sum,precipitation_probability_max,wind_speed_10m_max,wind_gusts_10m_max',
      // Per jam: suhu, kelembapan, terasa, hujan, kode cuaca, tutupan awan
      // per lapisan, angin + hembusan, UV (untuk breakdown & lautan awan)
      'hourly':
          'temperature_2m,relative_humidity_2m,apparent_temperature,precipitation_probability,precipitation,weather_code,cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high,wind_speed_10m,wind_gusts_10m,uv_index',
      'timezone': 'auto',
      'forecast_days': 3,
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
  final amax = (daily['apparent_temperature_max'] as List?) ?? [];
  final amin = (daily['apparent_temperature_min'] as List?) ?? [];
  final sunrise = (daily['sunrise'] as List?) ?? [];
  final sunset = (daily['sunset'] as List?) ?? [];
  final uv = (daily['uv_index_max'] as List?) ?? [];
  final precipSum = (daily['precipitation_sum'] as List?) ?? [];
  final precip = (daily['precipitation_probability_max'] as List?) ?? [];
  final wind = (daily['wind_speed_10m_max'] as List?) ?? [];
  final gust = (daily['wind_gusts_10m_max'] as List?) ?? [];

  final days = <WeatherDay>[];
  for (var i = 0; i < times.length; i++) {
    days.add(WeatherDay(
      date: times[i].toString(),
      weatherCode: codes.length > i ? (codes[i] as num).toInt() : 0,
      tempMax: tmax.length > i ? (tmax[i] as num).toDouble() : 0,
      tempMin: tmin.length > i ? (tmin[i] as num).toDouble() : 0,
      apparentMax: amax.length > i && amax[i] != null
          ? (amax[i] as num).toDouble()
          : null,
      apparentMin: amin.length > i && amin[i] != null
          ? (amin[i] as num).toDouble()
          : null,
      sunrise: _hhmm(sunrise, i),
      sunset: _hhmm(sunset, i),
      uvMax: uv.length > i && uv[i] != null
          ? (uv[i] as num).toDouble()
          : null,
      precipMm: precipSum.length > i && precipSum[i] != null
          ? (precipSum[i] as num).toDouble()
          : null,
      precipProb: precip.length > i && precip[i] != null
          ? (precip[i] as num).toDouble()
          : null,
      windSpeed: wind.length > i ? (wind[i] as num).toDouble() : 0,
      windGustsMax: gust.length > i && gust[i] != null
          ? (gust[i] as num).toDouble()
          : null,
    ));
  }

  // Parsing data per jam (72 jam utk 3 hari)
  final hTimes = (hourly['time'] as List?) ?? [];
  final hTemp = (hourly['temperature_2m'] as List?) ?? [];
  final hApp = (hourly['apparent_temperature'] as List?) ?? [];
  final hHum = (hourly['relative_humidity_2m'] as List?) ?? [];
  final hCode = (hourly['weather_code'] as List?) ?? [];
  final hPrecip = (hourly['precipitation_probability'] as List?) ?? [];
  final hPrecipMm = (hourly['precipitation'] as List?) ?? [];
  final hWind = (hourly['wind_speed_10m'] as List?) ?? [];
  final hGust = (hourly['wind_gusts_10m'] as List?) ?? [];
  final hUV = (hourly['uv_index'] as List?) ?? [];
  final hCloud = (hourly['cloud_cover'] as List?) ?? [];
  final hLow = (hourly['cloud_cover_low'] as List?) ?? [];
  final hMid = (hourly['cloud_cover_mid'] as List?) ?? [];
  final hHigh = (hourly['cloud_cover_high'] as List?) ?? [];

  final hours = <WeatherHour>[];
  for (var i = 0; i < hTimes.length; i++) {
    hours.add(WeatherHour(
      time: hTimes[i].toString(),
      temp: hTemp.length > i ? (hTemp[i] as num).toDouble() : 0,
      apparentTemp: hApp.length > i && hApp[i] != null
          ? (hApp[i] as num).toDouble()
          : null,
      humidity: hHum.length > i && hHum[i] != null
          ? (hHum[i] as num).toDouble()
          : null,
      weatherCode: hCode.length > i ? (hCode[i] as num).toInt() : 0,
      precipProb: hPrecip.length > i && hPrecip[i] != null
          ? (hPrecip[i] as num).toDouble()
          : null,
      precipMm: hPrecipMm.length > i && hPrecipMm[i] != null
          ? (hPrecipMm[i] as num).toDouble()
          : null,
      windSpeed: hWind.length > i ? (hWind[i] as num).toDouble() : 0,
      windGusts: hGust.length > i && hGust[i] != null
          ? (hGust[i] as num).toDouble()
          : null,
      uvIndex: hUV.length > i && hUV[i] != null
          ? (hUV[i] as num).toDouble()
          : null,
      cloudCover: hCloud.length > i && hCloud[i] != null
          ? (hCloud[i] as num).toDouble()
          : null,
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
    apparentNow: _num(current['apparent_temperature']),
    humidityNow: _num(current['relative_humidity_2m']),
    windGustsNow: _num(current['wind_gusts_10m']),
    uvNow: _num(current['uv_index']),
    cloudNow: _num(current['cloud_cover']),
    pressureNow: _num(current['surface_pressure']),
    visibilityNow: _num(current['visibility']),
    windDirNow: _num(current['wind_direction_10m']),
    days: days,
    hours: hours,
  );
}

double? _num(Object? v) => v == null ? null : (v as num).toDouble();

/// Ambil 'HH:MM' dari string ISO (sunrise/sunset Open-Meteo), aman
/// terhadap akhiran zona waktu ('+07:00' dsb).
String? _hhmm(List list, int i) {
  if (list.length <= i || list[i] == null) return null;
  final s = list[i].toString();
  if (s.length < 16) return null;
  return s.substring(11, 16);
}

/// Estimasi peluang "lautan awan" untuk sebuah RENTANG jam pada `date`
/// (mis. pagi 05–09 / sore 15–19): awan RENDAH tebal di lembah + langit
/// atas bersih → lautan awan terlihat dari puncak. `from`–`to` = rentang jam.
({String label, bool good, String hours}) seaCloudRangeInfo(
    List<WeatherHour> hours, String date, int from, int to) {
  final scans = hours.where((h) {
    if (!h.time.startsWith(date)) return false;
    final t = DateTime.tryParse(h.time);
    if (t == null) return false;
    final hh = t.hour;
    return hh >= from && hh <= to;
  }).toList();
  if (scans.isEmpty) {
    return (label: 'Tidak ada data', good: false, hours: '');
  }

  double avg(double? Function(WeatherHour) pick) {
    final vals = scans.map(pick).whereType<double>().toList();
    if (vals.isEmpty) return 0;
    return vals.reduce((a, b) => a + b) / vals.length;
  }

  final lo = avg((h) => h.cloudLow);
  final mid = avg((h) => h.cloudMid);
  final hi = avg((h) => h.cloudHigh);

  // Jam-jam yang "ramah lautan awan" (awan rendah tebal, atas bersih)
  // dan MASIH di masa depan (jangan tampilkan jendela yang sudah lewat).
  String hhmm(WeatherHour h) =>
      h.time.length >= 16 ? h.time.substring(11, 16) : h.time;
  final now = DateTime.now();
  final futureFriendly = scans.where((h) {
    final t = DateTime.tryParse(h.time);
    if (t == null) return false;
    if (t.isBefore(now)) return false;
    return (h.cloudLow ?? 0) >= 50 &&
        (h.cloudMid ?? 0) < 30 &&
        (h.cloudHigh ?? 0) < 40;
  }).toList();
  String window() {
    if (futureFriendly.isEmpty) return '';
    if (futureFriendly.length == 1) return '±${hhmm(futureFriendly.first)}';
    return '±${hhmm(futureFriendly.first)}–${hhmm(futureFriendly.last)}';
  }

  // Awan rendah tebal + langit atas bersih → lautan awan khas
  if (lo >= 50 && mid < 30 && hi < 40) {
    final w = window();
    return (label: 'Berpeluang lautan awan',
        good: true,
        hours: w.isEmpty ? 'sudah lewat' : w);
  }
  if (lo < 30 && mid < 30 && hi < 30) {
    return (label: 'Cerah — tanpa awan', good: true, hours: '');
  }
  if (lo >= 70) {
    return (label: 'Berkabut tebal', good: false, hours: '');
  }
  return (label: 'Berawan — bisa lautan awan atau tidak',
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
