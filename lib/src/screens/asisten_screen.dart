import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../services/local_llm.dart';
import '../theme.dart';

const _chatStorage = 'asisten_chat_history';

/// Port dari src/screens/AsistenScreen.tsx — chat dengan model lokal,
/// download Qwen3.5 0.8B (~380MB) dengan resume, hapus chat/model.
class AsistenScreen extends StatefulWidget {
  const AsistenScreen({super.key});

  @override
  State<AsistenScreen> createState() => _AsistenScreenState();
}

class _AsistenScreenState extends State<AsistenScreen> {
  final ThemeController theme = ThemeController.instance;
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  List<ChatMessage> messages = [];
  bool loading = false;
  bool modelReady = false;
  bool loadAttempted = false;
  String storagePath = '';
  DownloadState download = const DownloadState();

  @override
  void initState() {
    super.initState();
    loadHistory();
    checkModel();
    downloadState.addListener(_onDownload);
    downloadMode.addListener(_onModeChange);
    notificationGranted.addListener(_onModeChange);
  }

  @override
  void dispose() {
    downloadState.removeListener(_onDownload);
    downloadMode.removeListener(_onModeChange);
    notificationGranted.removeListener(_onModeChange);
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onModeChange() {
    if (mounted) setState(() {});
  }

  void _onDownload() {
    if (!mounted) return;
    final s = downloadState.value;
    setState(() => download = s);
    if (s.status == DownloadStatus.done && !modelReady && !loadAttempted) {
      setState(() => loadAttempted = true);
      loadModel().then((ok) {
        if (mounted) setState(() => modelReady = ok);
      });
    }
  }

  Future<void> checkModel() async {
    final path = await getModelPath();
    if (mounted) setState(() => storagePath = path);
    final state = await getDownloadState();
    if (state.status == DownloadStatus.done) {
      if (!mounted) return;
      setState(() => loadAttempted = true);
      final ok = await loadModel();
      if (mounted) setState(() => modelReady = ok);
    }
  }

  Future<void> loadHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_chatStorage);
      if (stored != null) {
        final parsed = (jsonDecode(stored) as List)
            .map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
            .toList();
        if (mounted) setState(() => messages = parsed);
      }
    } catch (_) {}
  }

  Future<void> saveHistory(List<ChatMessage> msgs) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _chatStorage,
        jsonEncode(
            msgs.sublist(msgs.length > 100 ? msgs.length - 100 : 0)
                .map((m) => m.toJson())
                .toList()));
  }

  Future<void> handleDownload() async {
    final confirmed = await _confirm(
      'Download Model',
      'Model Qwen3.5 0.8B ~380 MB akan diunduh.\n'
      'Download berjalan di background — tetap lanjut meski layar terkunci '
      'atau membuka aplikasi lain.\n\nLanjutkan?',
      okText: 'Download',
    );
    if (confirmed != true) return;
    setState(() => loadAttempted = false);
    await startDownload();
    // DownloadManager sistem yang lanjut di background; saat selesai,
    // listener _onDownload otomatis memuat model.
  }

  Future<void> handlePickFolder() async {
    final uri = await pickStoragePath();
    if (uri == null) {
      _showInfo('Info', 'Folder tidak dapat digunakan. Model akan disimpan di penyimpanan internal.');
      return;
    }
    if (!mounted) return;
    setState(() => storagePath = '$uri/$modelFilename');
    final confirmed = await _confirm(
      'Folder Dipilih',
      'Model akan disimpan di folder yang dipilih.\n\nLanjutkan download?',
      okText: 'Download',
    );
    if (confirmed != true) return;
    await startDownload();
    final ok = await loadModel();
    if (mounted) setState(() => modelReady = ok);
  }

  Future<void> handleSend() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || loading) return;
    if (!modelReady) {
      _showInfo('Info', 'Download model terlebih dahulu sebelum chat.');
      return;
    }

    final userMsg = ChatMessage(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      role: 'user',
      content: text,
      timestamp: DateTime.now().millisecondsSinceEpoch,
    );
    final updated = [...messages, userMsg];
    setState(() {
      messages = updated;
      loading = true;
    });
    saveHistory(updated);
    _inputCtrl.clear();
    _scrollToEnd();

    final response = await generateResponse(text);
    final assistantMsg = ChatMessage(
      id: (DateTime.now().millisecondsSinceEpoch + 1).toString(),
      role: 'assistant',
      content: response,
      timestamp: DateTime.now().millisecondsSinceEpoch,
    );
    final finalMsgs = [...updated, assistantMsg];
    if (!mounted) return;
    setState(() {
      messages = finalMsgs;
      loading = false;
    });
    saveHistory(finalMsgs);
    _scrollToEnd();
  }

  Future<void> clearChat() async {
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Chat'),
        content: const Text('Hapus semua riwayat percakapan dan model?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'batal'),
              child: const Text('Batal')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'chat'),
              child: const Text('Hapus Chat Saja')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'both'),
              child: const Text('Hapus Chat + Model',
                  style: TextStyle(color: Color(0xFFFF3B30)))),
        ],
      ),
    );
    if (action == null || action == 'batal') return;
    setState(() => messages = []);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_chatStorage);
    if (action == 'both') {
      await deleteModel();
      if (mounted) {
        setState(() {
          modelReady = false;
          download = const DownloadState();
        });
      }
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<bool?> _confirm(String title, String msg, {String okText = 'OK'}) =>
      showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(msg),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Batal')),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(okText)),
          ],
        ),
      );

  void _showInfo(String title, String msg) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(title: Text(title), content: Text(msg)),
    );
  }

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
        title: Text('Asisten AI',
            style: t.title(20)),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: t.border, width: 0.5),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.smart_toy, color: t.accent, size: 22),
                      const SizedBox(width: 10),
                      Text('Asisten AI (Lokal)',
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: t.text)),
                      if (modelReady)
                        Container(
                          width: 8,
                          height: 8,
                          margin: const EdgeInsets.only(left: 6),
                          decoration: BoxDecoration(
                            color: t.success,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                  GestureDetector(
                    onTap: clearChat,
                    child: Icon(Icons.delete_outline,
                        color: t.textSecondary, size: 20),
                  ),
                ],
              ),
            ),
            // Download banner
            if (!modelReady) _buildDownloadBanner(t),
            // Messages
            Expanded(
              child: messages.isEmpty
                  ? _buildEmpty(t)
                  : ListView.builder(
                      controller: _scrollCtrl,
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                      itemCount: messages.length,
                      itemBuilder: (context, i) =>
                          _buildMessage(t, messages[i]),
                    ),
            ),
            // Loading bar
            if (loading)
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: t.card,
                  border: Border(
                    top: BorderSide(color: t.border, width: 0.5),
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: t.accent),
                    ),
                    const SizedBox(width: 8),
                    Text('AI sedang berpikir...',
                        style: TextStyle(
                            fontSize: 13, color: t.textSecondary)),
                  ],
                ),
              ),
            // Input bar
            Container(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
              decoration: BoxDecoration(
                color: t.card,
                border: Border(
                  top: BorderSide(color: t.border, width: 0.5),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 1000,
                      style: TextStyle(fontSize: 14, color: t.text),
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: modelReady
                            ? 'Ketik pesan...'
                            : 'Download model dulu...',
                        hintStyle: TextStyle(color: t.textSecondary),
                        filled: true,
                        fillColor: t.background,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide(color: t.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide(color: t.border),
                        ),
                      ),
                      onSubmitted: (_) => handleSend(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  GestureDetector(
                    onTap: handleSend,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: _inputCtrl.text.trim().isNotEmpty && modelReady
                            ? t.accent
                            : t.border,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.send,
                          color: Colors.white, size: 18),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty(AppTheme t) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(top: 80),
        child: Column(
          children: [
            Icon(Icons.smart_toy,
                color: t.textSecondary, size: 48),
            const SizedBox(height: 16),
            Text(
              modelReady
                  ? 'Tanya apa saja tentang pendakian!'
                  : 'Download model untuk mulai chat.',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: t.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              modelReady
                  ? 'Rute, logistik, cuaca, gear, dan lainnya.'
                  : 'Qwen3.5 0.8B berjalan 100% di HP, tanpa internet.',
              style: TextStyle(fontSize: 13, color: t.textSecondary),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessage(AppTheme t, ChatMessage item) {
    final isUser = item.role == 'user';
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        mainAxisAlignment:
            isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUser) ...[
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: t.primary,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.smart_toy,
                  color: Colors.white, size: 14),
            ),
            const SizedBox(width: 8),
          ],
          if (isUser) ...[
            const Spacer(),
          ],
          Flexible(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isUser ? t.accent : t.card,
                borderRadius: BorderRadius.circular(16),
                border: isUser
                    ? null
                    : Border.all(color: t.border),
              ),
              child: Text(
                item.content,
                style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: isUser ? Colors.white : t.text),
              ),
            ),
          ),
          if (isUser) ...[
            const SizedBox(width: 8),
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: t.accent,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.person,
                  color: Colors.white, size: 14),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDownloadBanner(AppTheme t) {
    final s = download;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: switch (s.status) {
        DownloadStatus.downloading => Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: t.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Mengunduh Qwen3.5 0.8B...',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: t.text)),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: s.progress < 0 ? null : s.progress / 100,
                        minHeight: 6,
                        backgroundColor: t.border,
                        color: t.accent,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      s.progress < 0
                          ? 'Mengunduh... (menentukan ukuran)'
                          : '${s.progress.toStringAsFixed(0)}%',
                      style: TextStyle(fontSize: 11, color: t.textSecondary),
                    ),
                    if (s.totalBytes > 0 || lastSpeedBps > 0)
                      Text(
                        s.totalBytes > 0
                            ? '${(s.doneBytes / 1048576).toStringAsFixed(1)} MB / ${(s.totalBytes / 1048576).toStringAsFixed(0)} MB · ${formatDownloadSpeed(lastSpeedBps)}'
                            : formatDownloadSpeed(lastSpeedBps),
                        style: TextStyle(
                            fontSize: 11, color: t.textSecondary),
                      ),
                    const SizedBox(height: 6),
                    _buildDownloadHint(t),
                  ],
                ),
              ),
            ],
          ),
        DownloadStatus.error => Row(
            children: [
              Icon(Icons.warning_amber,
                  color: t.notification, size: 18),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.error ?? 'Gagal mengunduh',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: t.notification)),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: s.progress < 0 ? null : s.progress / 100,
                        minHeight: 6,
                        backgroundColor: t.border,
                        color: t.notification,
                      ),
                    ),
                    Text(
                      s.progress < 0
                          ? '— akan dilanjutkan'
                          : '${s.progress.toStringAsFixed(0)}% — akan dilanjutkan',
                      style: TextStyle(
                          fontSize: 11, color: t.textSecondary)),
                    GestureDetector(
                      onTap: handleDownload,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('Coba lagi',
                            style: TextStyle(
                                color: t.accent,
                                fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        DownloadStatus.done =>
          loadAttempted && !modelReady
              ? _bannerRow(t, Icons.download_done, t.success,
                  'Model tersimpan!', 'Gagal memuat model. Coba mulai ulang aplikasi.',
                  iconColor: t.success)
              : const SizedBox.shrink(),
        DownloadStatus.idle => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GestureDetector(
                onTap: handleDownload,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2D5A27),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.download,
                          color: Colors.white, size: 20),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Download Qwen3.5 0.8B',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700)),
                          Text('~380 MB — WiFi disarankan',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.white
                                      .withValues(alpha: 0.7))),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (storagePath.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'Lokasi: $storagePath',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12, color: t.textSecondary),
                  ),
                ),
              const SizedBox(height: 6),
              GestureDetector(
                onTap: handlePickFolder,
                child: Text('Pilih folder penyimpanan',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12,
                        color: t.accent,
                        fontWeight: FontWeight.w600)),
              ),
            ],
          ),
      },
    );
  }

  /// Petunjuk mode download di banner: sistem (notifikasi) vs aplikasi,
  /// plus ajakan aktifkan notifikasi kalau izin ditolak.
  Widget _buildDownloadHint(AppTheme t) {
    if (downloadMode.value == 'dio') {
      return Text('Download berjalan di aplikasi — jangan tutup aplikasi.',
          style: TextStyle(fontSize: 11, color: t.textSecondary));
    }
    if (!notificationGranted.value) {
      return GestureDetector(
        onTap: openNotificationSettings,
        child: Text(
          'Notifikasi dimatikan — ketuk untuk mengaktifkan di Pengaturan.',
          style: TextStyle(
              fontSize: 11,
              color: t.notification,
              fontWeight: FontWeight.w600),
        ),
      );
    }
    return Text('Progress ada di notifikasi — lanjut meski layar terkunci.',
        style: TextStyle(fontSize: 11, color: t.textSecondary));
  }

  Widget _bannerRow(AppTheme t, IconData icon, Color color, String title,
      String subtitle, {Color? iconColor}) {
    return Row(
      children: [
        Icon(icon, color: iconColor ?? t.accent, size: 24),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: color)),
              const SizedBox(height: 4),
              Text(subtitle,
                  style:
                      TextStyle(fontSize: 12, color: t.textSecondary)),
            ],
          ),
        ),
      ],
    );
  }
}
