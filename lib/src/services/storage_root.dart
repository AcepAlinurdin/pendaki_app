import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Root penyimpanan data besar aplikasi (paket peta, model AI, dll).
///
/// Android: `/storage/emulated/0/Android/media/<package>/jejak_data/` —
/// folder data aplikasi yang TERLIHAT & bisa dikelola user di file manager
/// (Android/data diblokir di Android 13+). Fallback: external files dir,
/// lalu internal documents.
/// iOS/desktop: documents directory.
///
/// Semua data besar (mountain_packs, llm_model) ditaruh di bawah root ini.
/// File `.nomedia` dibuat supaya tile peta PNG tidak ikut ter-scan galeri
/// (Android/media adalah media root yang dibaca MediaStore).

const MethodChannel _channel = MethodChannel('jejak/storage');

String? _root;
bool _migrated = false;

/// Root folder data aplikasi (dibuat otomatis, plus .nomedia).
Future<String> getAppDataRoot() async {
  _root ??= await _resolveRoot();
  if (!_migrated) {
    _migrated = true;
    await migrateLegacyData();
  }
  return _root!;
}

Future<String> _resolveRoot() async {
  String? dir;
  if (Platform.isAndroid) {
    try {
      dir = await _channel.invokeMethod<String>('externalMediaDir');
    } catch (_) {}
    if (dir == null || dir.isEmpty) {
      try {
        final d = await getExternalStorageDirectory();
        dir = d?.path;
      } catch (_) {}
    }
  }
  dir ??= (await getApplicationDocumentsDirectory()).path;

  final sep = Platform.pathSeparator;
  final root = '$dir$sep${'jejak_data'}';
  await Directory(root).create(recursive: true);
  try {
    final nm = File('$root$sep${'.nomedia'}');
    if (!nm.existsSync()) await nm.writeAsString('');
  } catch (_) {}
  return root;
}

/// Pindahkan data dari lokasi lama (internal, tersembunyi) ke root baru —
/// sekali jalan, supaya peta/model yang sudah di-download tidak hilang.
Future<void> migrateLegacyData() async {
  try {
    final root = _root ?? await _resolveRoot();
    final sep = Platform.pathSeparator;
    final oldBase = (await getApplicationDocumentsDirectory()).path;
    for (final sub in ['mountain_packs', 'llm_model']) {
      final oldDir = Directory('$oldBase$sep$sub');
      final newDir = Directory('$root$sep$sub');
      if (oldDir.existsSync() && !newDir.existsSync()) {
        try {
          await oldDir.rename(newDir.path);
        } catch (_) {
          // Rename lintas storage (internal → emulated) gagal → salin dulu.
          await copyDirectory(oldDir, newDir);
          await oldDir.delete(recursive: true);
        }
      }
    }
  } catch (_) {}
}

/// Salin isi direktori secara rekursif.
Future<void> copyDirectory(Directory from, Directory to) async {
  final sep = Platform.pathSeparator;
  await to.create(recursive: true);
  await for (final ent in from.list()) {
    final name = ent.path.split(sep).last;
    if (ent is Directory) {
      await copyDirectory(ent, Directory('${to.path}$sep$name'));
    } else if (ent is File) {
      await ent.copy('${to.path}$sep$name');
    }
  }
}
