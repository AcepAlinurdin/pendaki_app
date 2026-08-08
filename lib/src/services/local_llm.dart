import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:llama_cpp_dart/llama_cpp_dart.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Port dari src/utils/localLlm.ts
/// - Download model Gemma 3 1B (~800MB) dengan resume (Range request).
/// - Runtime: llama_cpp_dart (llama.cpp) di child isolate — pengganti llama.rn.
const String modelUrl =
    'https://huggingface.co/lmstudio-community/gemma-3-1b-it-GGUF/resolve/main/gemma-3-1b-it-Q4_K_M.gguf';
const String modelFilename = 'gemma-3-1b.gguf';
const String _storagePathKey = 'llm_storage_path';
const String _progressKey = 'llm_download_progress';

enum DownloadStatus { idle, downloading, done, error }

class DownloadState {
  final DownloadStatus status;
  final double progress;
  final String? error;
  const DownloadState({
    this.status = DownloadStatus.idle,
    this.progress = 0,
    this.error,
  });
}

/// Sama seperti onDownloadState() di TS — screen listen ke ValueNotifier ini.
final ValueNotifier<DownloadState> downloadState =
    ValueNotifier<DownloadState>(const DownloadState());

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
  final doc = await getApplicationDocumentsDirectory();
  final sep = Platform.pathSeparator;
  _modelPath = '${doc.path}$sep' 'llm_model$sep$modelFilename';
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
  final path = await _resolveModelPath();
  if (File(path).existsSync()) {
    downloadState.value =
        const DownloadState(status: DownloadStatus.done, progress: 100);
    return downloadState.value;
  }
  return downloadState.value;
}

Future<bool> _verifyAndFix(String targetPath) async {
  for (var attempt = 0; attempt < 6; attempt++) {
    if (attempt > 0) await Future.delayed(const Duration(milliseconds: 500));
    if (File(targetPath).existsSync()) {
      downloadState.value =
          const DownloadState(status: DownloadStatus.done, progress: 100);
      await _clearProgress();
      return true;
    }
  }
  return false;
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

Future<void> startDownload() async {
  try {
    final targetPath = await _resolveModelPath();
    if (await _verifyAndFix(targetPath)) return;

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
      await for (final chunk in rs.data!.stream) {
        await raf.writeFrom(chunk);
        received += chunk.length;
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
      GemmaFormat(),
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
  try {
    final path = await _resolveModelPath();
    final f = File(path);
    if (f.existsSync()) await f.delete();
    final doc = await getApplicationDocumentsDirectory();
    final sep = Platform.pathSeparator;
    final oldDir = Directory('${doc.path}${sep}llm_model');
    if (oldDir.existsSync()) await oldDir.delete(recursive: true);
  } catch (_) {}
  _modelPath = '';
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(_storagePathKey);
  await prefs.remove(_progressKey);
  downloadState.value = const DownloadState();
}
