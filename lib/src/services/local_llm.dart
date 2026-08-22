import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:llama_cpp_dart/llama_cpp_dart.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'storage_root.dart';

/// Port dari src/utils/localLlm.ts
/// - Download model Qwen3.5 0.8B (~380MB) dengan resume (Range request).
/// - Runtime: llama_cpp_dart (llama.cpp) di child isolate — pengganti llama.rn.
const String modelUrl =
    'https://huggingface.co/unsloth/Qwen3.5-0.8B-GGUF/resolve/main/Qwen3.5-0.8B-UD-IQ3_XXS.gguf';
const String modelFilename = 'qwen3.5-0.8b-iq3_xxs.gguf';
/// File model lama yang dibersihkan sekali jalan saat migrasi model
/// (Gemma 3 1B dan Qwen3 0.6B) — supaya penyimpanan tidak menumpuk.
const List<String> legacyModelFiles = [
  'gemma-3-1b.gguf',
  'qwen3-0.6b-q4_k_m.gguf',
];
const String _storagePathKey = 'llm_storage_path';
const String _progressKey = 'llm_download_progress';

/// Download via DownloadManager sistem (Android) — jalan saat HP terkunci /
/// app di-minimize / proses app dibunuh. Dio dipakai sebagai fallback.
const MethodChannel _downloadChannel = MethodChannel('jejak/download');
const String _dmIdKey = 'llm_dm_id';
const String _dmPathKey = 'llm_dm_path';
const String _dmTotalKey = 'llm_dm_total';
Timer? _pollTimer;
int _stuckTicks = 0;

/// Kecepatan download terakhir (bytes/detik) — ditampilkan di banner.
/// Di-update tiap polling DM (delta ukuran file) & saat stream Dio.
int lastSpeedBps = 0;

/// Format kecepatan: >= 1 MB/s → 'X.X MB/s', >= 1 KB/s → 'X KB/s', else B/s.
String formatDownloadSpeed(int bytesPerSec) {
  if (bytesPerSec >= 1048576) {
    return '${(bytesPerSec / 1048576).toStringAsFixed(1)} MB/s';
  }
  if (bytesPerSec >= 1024) {
    return '${(bytesPerSec / 1024).round()} KB/s';
  }
  return '$bytesPerSec B/s';
}

// Status DownloadManager (android.app.DownloadManager.COLUMN_STATUS)
const int _dmSuccessful = 8; // STATUS_SUCCESSFUL
const int _dmFailed = 16; // STATUS_FAILED
// (status lain: PENDING=2, RUNNING=1, PAUSED=4 → dianggap "downloading")

enum DownloadStatus { idle, downloading, done, error }

class DownloadState {
  final DownloadStatus status;
  final double progress; // -1 = tidak diketahui (indeterminate)
  final String? error;
  final int doneBytes;
  final int totalBytes;
  const DownloadState({
    this.status = DownloadStatus.idle,
    this.progress = 0,
    this.error,
    this.doneBytes = 0,
    this.totalBytes = 0,
  });
}

/// Sama seperti onDownloadState() di TS — screen listen ke ValueNotifier ini.
final ValueNotifier<DownloadState> downloadState =
    ValueNotifier<DownloadState>(const DownloadState());

/// Mode download aktif: 'dm' (DownloadManager sistem, background) |
/// 'dio' (stream di aplikasi). Dipakai UI untuk memberi tahu user.
final ValueNotifier<String> downloadMode = ValueNotifier<String>('');

/// Izin notifikasi Android 13+ — menentukan notifikasi progress terlihat.
final ValueNotifier<bool> notificationGranted = ValueNotifier<bool>(true);

/// Buka pengaturan notifikasi aplikasi (kalau izin ditolak).
Future<void> openNotificationSettings() async {
  try {
    await _downloadChannel.invokeMethod('openNotificationSettings');
  } catch (_) {}
}

String _modelPath = '';
LlamaParent? _parent;

Future<String> _resolveModelPath() async {
  if (_modelPath.isNotEmpty) return _modelPath;
  final prefs = await SharedPreferences.getInstance();
  final customDir = prefs.getString(_storagePathKey);
  if (customDir != null && customDir.isNotEmpty) {
    _modelPath = '$customDir$modelFilename';
    return _modelPath;
  }
  // Path hasil download DownloadManager (kalau pernah dipakai & file ada).
  final dmPath = prefs.getString(_dmPathKey);
  if (dmPath != null && dmPath.isNotEmpty && File(dmPath).existsSync()) {
    _modelPath = dmPath;
    return _modelPath;
  }
  // Default: folder data aplikasi (Android/media/<package>/jejak_data) —
  // terlihat & bisa dikelola user di file manager.
  final root = await getAppDataRoot();
  final sep = Platform.pathSeparator;
  _modelPath = '$root$sep${'llm_model'}$sep$modelFilename';
  return _modelPath;
}

Future<String> getModelPath() => _resolveModelPath();

/// Pilih folder penyimpanan model (SAF). Jika folder tidak writable
/// (Android 10+ scoped storage), fallback ke internal storage.
Future<String?> pickStoragePath() async {
  try {
    final dir = await getDirectoryPath(confirmButtonText: 'Pilih');
    if (dir == null) return null;
    final sep = dir.endsWith(Platform.pathSeparator) ? '' : Platform.pathSeparator;
    final probeDir = '$dir$sep.pendaki_probe';
    try {
      Directory(probeDir).createSync(recursive: true);
      File('$probeDir${sep}t').writeAsStringSync('ok');
      Directory(probeDir).deleteSync(recursive: true);
    } catch (_) {
      // Tidak writable — pakai internal.
      return null;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storagePathKey, '$dir$sep');
    _modelPath = '';
    return dir;
  } catch (_) {
    return null;
  }
}

Future<DownloadState> getDownloadState() async {
  // Cek dulu DownloadManager (file parsial bisa sudah ada di disk walau
  // download masih jalan — jangan sampai dianggap selesai).
  final prefs = await SharedPreferences.getInstance();
  final dmId = prefs.getString(_dmIdKey);
  if (dmId != null) {
    final st = await _dmProgress(int.tryParse(dmId) ?? -1);
    if (st != null && st.status == DownloadStatus.downloading) {
      downloadMode.value = 'dm';
      _pollDmProgress();
      downloadState.value = DownloadState(
          status: DownloadStatus.downloading,
          progress: st.progress,
          doneBytes: st.doneBytes,
          totalBytes: st.totalBytes);
      return downloadState.value;
    }
    if (st != null && st.status == DownloadStatus.done) {
      await prefs.remove(_dmIdKey);
      downloadState.value =
          const DownloadState(status: DownloadStatus.done, progress: 100);
      return downloadState.value;
    }
  }
  final path = await _resolveModelPath();
  if (File(path).existsSync()) {
    downloadState.value =
        const DownloadState(status: DownloadStatus.done, progress: 100);
  }
  return downloadState.value;
}

/// Progres download dari DownloadManager: status + persen (dari ukuran file
/// aktual, karena total DM bisa 0 kalau server tidak kirim content-length).
Future<({DownloadStatus status, double progress, int doneBytes, int totalBytes})?> _dmProgress(int id) async {
  try {
    final res = await _downloadChannel
        .invokeMapMethod<String, dynamic>('progress', {'id': id});
    if (res == null) return null;
    final status = (res['status'] as num?)?.toInt() ?? -1;
    final dmDone = (res['done'] as num?)?.toInt() ?? 0;
    final dmTotal = (res['total'] as num?)?.toInt() ?? 0;

    // Progres dari byte DownloadManager (angka JARINGAN asli — file di
    // disk bisa tertinggal karena buffering). File dipakai cek selesai.
    final prefs = await SharedPreferences.getInstance();
    final expected = prefs.getInt(_dmTotalKey) ?? 0;
    final path = prefs.getString(_dmPathKey);
    var fileLen = 0;
    if (path != null && path.isNotEmpty) {
      try {
        final f = File(path);
        if (f.existsSync()) fileLen = f.lengthSync();
      } catch (_) {}
    }
    final total = expected > 0 ? expected : dmTotal;
    final done = dmDone > 0 ? dmDone : fileLen;

    if (status == _dmSuccessful || (expected > 0 && fileLen >= expected)) {
      return (status: DownloadStatus.done, progress: 100.0, doneBytes: done, totalBytes: total);
    }
    if (status == _dmFailed) {
      return (status: DownloadStatus.error, progress: total > 0 ? ((done / total * 100).clamp(0, 100)).toDouble() : -1.0, doneBytes: done, totalBytes: total);
    }
    final progress = total > 0 ? ((done / total * 100).clamp(0, 100)).toDouble() : -1.0;
    return (status: DownloadStatus.downloading, progress: progress, doneBytes: done, totalBytes: total);
  } catch (_) {
    return null;
  }
}

/// Polling progres DownloadManager tiap detik (jalan selama app hidup).
/// Kalau app dibunuh, download tetap jalan — sistem yang urus.
/// Juga deteksi macet (60s tanpa perubahan) → auto-fallback ke Dio.
void _pollDmProgress() {
  _stuckTicks = 0;
  var lastBytes = 0;
  final sw = Stopwatch()..start();
  var lastElapsedMs = 0;
  final speedWindow = <int>[];
  lastSpeedBps = 0;
  _pollTimer?.cancel();
  _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_dmIdKey);
    if (id == null) {
      _pollTimer?.cancel();
      return;
    }
    final st = await _dmProgress(int.tryParse(id) ?? -1);
    if (st == null) return;
    if (st.status == DownloadStatus.done) {
      _pollTimer?.cancel();
      lastSpeedBps = 0;
      downloadState.value = DownloadState(
          status: DownloadStatus.done,
          progress: 100.0,
          doneBytes: st.doneBytes,
          totalBytes: st.totalBytes);
      await _clearProgress();
      await _cleanupOldModelFiles();
      await prefs.remove(_dmIdKey);
    } else if (st.status == DownloadStatus.error) {
      _pollTimer?.cancel();
      lastSpeedBps = 0;
      downloadState.value = DownloadState(
          status: DownloadStatus.error,
          progress: st.progress,
          doneBytes: st.doneBytes,
          totalBytes: st.totalBytes,
          error: 'Download gagal. Tekan untuk mencoba lagi.');
      await prefs.remove(_dmIdKey);
    } else {
      // Kecepatan = delta byte per WALL-CLOCK aktual antar sampel
      // (Stopwatch, bukan interval timer — latency channel ikut dihitung).
      final elapsedMs = sw.elapsedMilliseconds;
      final deltaMs = elapsedMs - lastElapsedMs;
      lastElapsedMs = elapsedMs;
      if (st.doneBytes > 0 && deltaMs > 0 && st.doneBytes >= lastBytes) {
        final inst = ((st.doneBytes - lastBytes) / (deltaMs / 1000)).round();
        speedWindow.add(inst);
        if (speedWindow.length > 3) speedWindow.removeAt(0);
        lastSpeedBps =
            (speedWindow.reduce((a, b) => a + b) / speedWindow.length).round();
      } else if (st.doneBytes == 0) {
        lastSpeedBps = 0;
        speedWindow.clear();
      }
      // Deteksi macet: 60s tanpa perubahan byte → fallback Dio
      if (st.doneBytes > 0 && st.doneBytes == lastBytes) {
        _stuckTicks++;
      } else {
        _stuckTicks = 0;
      }
      lastBytes = st.doneBytes;
      if (_stuckTicks >= 60) {
        _pollTimer?.cancel();
        // Batalkan DM, alihkan ke Dio (resume dari file parsial)
        await _cancelDm(id);
        downloadMode.value = 'dio';
        await _startDioDownload(await _resolveModelPath());
        return;
      }
      downloadState.value = DownloadState(
          status: DownloadStatus.downloading,
          progress: st.progress,
          doneBytes: st.doneBytes,
          totalBytes: st.totalBytes);
      await _saveProgress(st.progress);
    }
  });
}

/// Batalkan download DownloadManager.
Future<void> _cancelDm(String id) async {
  try {
    await _downloadChannel
        .invokeMethod('cancel', {'id': int.tryParse(id) ?? -1});
  } catch (_) {}
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(_dmIdKey);
}

/// Mulai download via DownloadManager sistem. Mengembalikan false kalau
/// gagal → panggil fallback Dio.
Future<bool> _startDmDownload(String targetPath) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    // Ketahui total ukuran (HEAD dulu) — dipakai progress dari ukuran file.
    try {
      final head = await Dio().head<String>(modelUrl);
      final total = int.tryParse(head.headers.value('content-length') ?? '') ?? 0;
      if (total > 0) await prefs.setInt(_dmTotalKey, total);
    } catch (_) {}
    final res = await _downloadChannel.invokeMapMethod<String, dynamic>(
        'enqueue', {'url': modelUrl, 'filePath': targetPath});
    if (res == null) return false;
    final id = res['id'];
    final path = res['path'] as String?;
    await prefs.setString(_dmIdKey, id.toString());
    if (path != null && path.isNotEmpty) {
      await prefs.setString(_dmPathKey, path);
      _modelPath = path;
    }
    downloadState.value =
        const DownloadState(status: DownloadStatus.downloading, progress: 0);
    downloadMode.value = 'dm';
    _pollDmProgress();
    return true;
  } catch (_) {
    return false;
  }
}

Future<bool> _verifyAndFix(String targetPath) async {
  for (var attempt = 0; attempt < 6; attempt++) {
    if (attempt > 0) await Future.delayed(const Duration(milliseconds: 500));
    if (File(targetPath).existsSync()) {
      downloadState.value =
          const DownloadState(status: DownloadStatus.done, progress: 100);
      await _clearProgress();
      await _cleanupOldModelFiles();
      return true;
    }
  }
  return false;
}

/// Hapus file model lama (Gemma 3 1B / Qwen3 0.6B) dari lokasi mana pun —
/// jalan sekali saat migrasi ke model baru, supaya penyimpanan tidak dobel.
Future<void> _cleanupOldModelFiles() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final customDir = prefs.getString(_storagePathKey);
    final sep = Platform.pathSeparator;
    final doc = await getApplicationDocumentsDirectory();
    final root = await getAppDataRoot();
    final candidates = <String>[];
    for (final name in legacyModelFiles) {
      if (customDir != null && customDir.isNotEmpty) {
        candidates.add('$customDir$name');
      }
      candidates.add('${doc.path}$sep${'llm_model'}$sep$name');
      candidates.add('$root$sep${'llm_model'}$sep$name');
    }
    for (final p in candidates) {
      try {
        final f = File(p);
        if (f.existsSync()) await f.delete();
      } catch (_) {}
    }
  } catch (_) {}
}

Future<void> _saveProgress(double pct) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_progressKey, pct.toString());
  } catch (_) {}
}

Future<void> _clearProgress() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_progressKey);
  } catch (_) {}
}

/// Mulai download model.
/// Android: DownloadManager sistem → tetap jalan saat HP terkunci /
/// app di-minimize / proses dibunuh. Gagal → fallback Dio (jalur lama).
Future<void> startDownload() async {
  try {
    final prefs = await SharedPreferences.getInstance();

    // Kalau sudah ada download DM yang berjalan, jangan enqueue dobel.
    final existingId = prefs.getString(_dmIdKey);
    if (existingId != null) {
      final st = await _dmProgress(int.tryParse(existingId) ?? -1);
      if (st != null && st.status == DownloadStatus.downloading) {
        downloadMode.value = 'dm';
        _pollDmProgress();
        return;
      }
    }

    final targetPath = await _resolveModelPath();
    if (await _verifyAndFix(targetPath)) return;

    // Folder kustom (SAF) → tetap pakai Dio (DM tidak cocok untuk itu).
    final customDir = prefs.getString(_storagePathKey);
    if (customDir == null || customDir.isEmpty) {
      try {
        final granted =
            await _downloadChannel.invokeMethod<bool>('ensureNotificationPermission') ?? false;
        notificationGranted.value = granted;
        final ok = await _startDmDownload(targetPath);
        if (ok) return;
      } catch (_) {
        // channel tidak tersedia → lanjut Dio
      }
    }

    await _startDioDownload(targetPath);
  } catch (e) {
    downloadState.value = DownloadState(
        status: DownloadStatus.error,
        progress: downloadState.value.progress,
        error: 'Download terputus. Tekan untuk melanjutkan.');
  }
}

/// Download via Dio (fallback / folder kustom / non-Android).
/// Stream + resume (Range request) — pola lama.
Future<void> _startDioDownload(String targetPath) async {
  try {
    if (await _verifyAndFix(targetPath)) return;
    downloadMode.value = 'dio';
    lastSpeedBps = 0;

    final sep = Platform.pathSeparator;
    final targetDir =
        targetPath.substring(0, targetPath.lastIndexOf(sep) + 1);
    await Directory(targetDir).create(recursive: true);

    final existing = File(targetPath);
    final existingSize = existing.existsSync() ? existing.lengthSync() : 0;

    final prefs = await SharedPreferences.getInstance();
    final pctStr = prefs.getString(_progressKey);
    final savedPct = pctStr != null ? double.tryParse(pctStr) ?? 0 : 0.0;

    final dio = Dio();
    int total = 0;
    try {
      final head = await dio.head<String>(modelUrl);
      total = int.tryParse(head.headers.value('content-length') ?? '') ?? 0;
    } catch (_) {}

    downloadState.value = DownloadState(
        status: DownloadStatus.downloading,
        progress: existingSize > 0 ? savedPct : 0);

    // Jika server tidak mendukung Range (200 alih-alih 206), mulai dari nol.
    final resume = existingSize > 0;
    final raf = resume
        ? await existing.open(mode: FileMode.append)
        : await existing.open(mode: FileMode.write);

    try {
      final rs = await dio.get<ResponseBody>(
        modelUrl,
        options: Options(
          responseType: ResponseType.stream,
          headers: resume ? {'range': 'bytes=$existingSize-'} : null,
        ),
      );
      if (resume && rs.statusCode == 200) {
        // Server abaikan Range — restart dari nol.
        await raf.close();
        await existing.delete();
        return startDownload();
      }
      var received = 0;
      final base = resume ? existingSize : 0;
      final speedSw = Stopwatch()..start();
      await for (final chunk in rs.data!.stream) {
        await raf.writeFrom(chunk);
        received += chunk.length;
        // Kecepatan rata-rata sejak mulai (mode aplikasi/Dio)
        final elapsedMs = speedSw.elapsedMilliseconds;
        if (elapsedMs > 0) {
          lastSpeedBps = (received / (elapsedMs / 1000)).round();
        }
        if (total > 0) {
          final np = ((base + received) / total * 100).clamp(0, 100).toDouble();
          if (np > downloadState.value.progress) {
            downloadState.value = DownloadState(
                status: DownloadStatus.downloading, progress: np);
            await _saveProgress(np);
          }
        }
      }
      await raf.close();
      if (await _verifyAndFix(targetPath)) return;
      downloadState.value = DownloadState(
          status: DownloadStatus.error,
          progress: downloadState.value.progress,
          error: 'File gagal disimpan.');
    } catch (e) {
      try {
        await raf.close();
      } catch (_) {}
      downloadState.value = DownloadState(
          status: DownloadStatus.error,
          progress: downloadState.value.progress,
          error: 'Terputus. Tekan melanjutkan.');
    }
  } catch (e) {
    downloadState.value = DownloadState(
        status: DownloadStatus.error,
        progress: downloadState.value.progress,
        error: 'Download terputus. Tekan untuk melanjutkan.');
  }
}

Future<bool> loadModel() async {
  try {
    final path = await _resolveModelPath();
    final f = File(path);
    if (!f.existsSync()) return false;

    final p = LlamaParent(
      LlamaLoad(
        path: path,
        modelParams: ModelParams(),
        contextParams: ContextParams()
          ..nCtx = 1024
          ..nThreads = 2
          ..nPredict = 512,
        samplingParams: SamplerParams()
          ..temp = 0.7
          ..topP = 0.9,
      ),
      ChatMLFormat(), // Qwen3.5 (sebelumnya GemmaFormat untuk Gemma 3 1B)
    );
    await p.init();
    _parent = p;
    return true;
  } catch (e) {
    debugPrint('loadModel failed: $e');
    return false;
  }
}

Future<String> generateResponse(String prompt) async {
  final parent = _parent;
  if (parent == null) return 'Model belum siap. Download model terlebih dahulu.';

  try {
    final scope = LlamaScope(parent);
    final sb = StringBuffer();
    final sub = scope.stream.listen(sb.write);
    final done = Completer<void>();
    final compSub = scope.completions.listen((e) {
      if (!done.isCompleted) done.complete();
    });
    try {
      await scope.sendPrompt(prompt);
      await done.future.timeout(const Duration(minutes: 5), onTimeout: () {});
    } finally {
      await sub.cancel();
      await compSub.cancel();
      await scope.dispose();
    }
    final text = sb.toString().trim();
    return text.isEmpty ? 'Error: tidak ada respons.' : text;
  } catch (e) {
    return 'Error: $e';
  }
}

Future<void> unloadModel() async {
  final parent = _parent;
  if (parent != null) {
    try {
      await parent.dispose();
    } catch (_) {}
    _parent = null;
  }
}

Future<void> deleteModel() async {
  await unloadModel();
  _pollTimer?.cancel();
  final prefs = await SharedPreferences.getInstance();
  // Batalkan download DownloadManager kalau masih jalan.
  final dmId = prefs.getString(_dmIdKey);
  if (dmId != null) {
    try {
      await _downloadChannel
          .invokeMethod('cancel', {'id': int.tryParse(dmId) ?? -1});
    } catch (_) {}
    await prefs.remove(_dmIdKey);
    await prefs.remove(_dmPathKey);
  }
  try {
    final path = await _resolveModelPath();
    final f = File(path);
    if (f.existsSync()) await f.delete();
    final sep = Platform.pathSeparator;
    final doc = await getApplicationDocumentsDirectory();
    final oldDir = Directory('${doc.path}$sep${'llm_model'}');
    if (oldDir.existsSync()) await oldDir.delete(recursive: true);
    final root = await getAppDataRoot();
    final newDir = Directory('$root$sep${'llm_model'}');
    if (newDir.existsSync()) await newDir.delete(recursive: true);
  } catch (_) {}
  await _cleanupOldModelFiles();
  _modelPath = '';
  downloadMode.value = '';
  notificationGranted.value = true;
  lastSpeedBps = 0;
  await prefs.remove(_storagePathKey);
  await prefs.remove(_progressKey);
  await prefs.remove(_dmTotalKey);
  downloadState.value = const DownloadState();
}
