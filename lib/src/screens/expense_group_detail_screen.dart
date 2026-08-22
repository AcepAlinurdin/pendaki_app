import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../theme.dart';
import 'expense_group_list_screen.dart' show formatRupiah;

const _storageKey = 'expense_groups';

/// Port dari src/screens/ExpenseGroupDetailScreen.tsx — anggota, pengeluaran,
/// ringkasan iuran + cara penyelesaian (algoritma kreditor/debitur sama persis).
class ExpenseGroupDetailScreen extends StatefulWidget {
  final String groupId;
  const ExpenseGroupDetailScreen({super.key, required this.groupId});

  @override
  State<ExpenseGroupDetailScreen> createState() =>
      _ExpenseGroupDetailScreenState();
}

class _ExpenseGroupDetailScreenState extends State<ExpenseGroupDetailScreen> {
  final ThemeController theme = ThemeController.instance;
  ExpenseGroup? group;
  String? _expenseError;
  final _nameCtrl = TextEditingController();
  final _memberCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    loadGroup();
  }

  Future<void> loadGroup() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_storageKey);
      if (stored != null) {
        final groups = (jsonDecode(stored) as List)
            .map((e) => ExpenseGroup.fromJson(e as Map<String, dynamic>))
            .toList();
        final found = groups.where((g) => g.id == widget.groupId).firstOrNull;
        if (found != null && mounted) setState(() => group = found);
      }
    } catch (_) {}
  }

  /// Simpan grup + otomatis gabungkan anggota duplikat (nama sama).
  Future<void> saveGroup(ExpenseGroup updated) async {
    final cleaned = dedupeMembers(updated);
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_storageKey);
      final groups = stored != null
          ? (jsonDecode(stored) as List)
              .map((e) => ExpenseGroup.fromJson(e as Map<String, dynamic>))
              .toList()
          : <ExpenseGroup>[];
      final idx = groups.indexWhere((g) => g.id == widget.groupId);
      if (idx != -1) {
        groups[idx] = cleaned;
        await prefs.setString(
            _storageKey, jsonEncode(groups.map((g) => g.toJson()).toList()));
        if (mounted) setState(() => group = cleaned);
      }
    } catch (_) {}
  }

  void addMember() {
    final name = _memberCtrl.text.trim();
    final g = group;
    if (name.isEmpty || g == null) return;
    final member =
        GroupMember(id: DateTime.now().millisecondsSinceEpoch.toString(), name: name);
    saveGroup(g.copyWith(members: [...g.members, member]));
    _memberCtrl.clear();
    Navigator.of(context).pop(); // tutup dialog Tambah Anggota
  }

  Future<void> removeMember(String id) async {
    final g = group;
    if (g == null) return;
    final confirmed = await _confirm('Hapus Anggota',
        'Yakin ingin menghapus anggota ini?');
    if (confirmed != true) return;
    saveGroup(g.copyWith(
      members: g.members.where((m) => m.id != id).toList(),
      expenses: g.expenses.where((e) => e.paidBy != id).toList(),
    ));
  }

  /// Entri cepat: Nama + Pengeluaran + Jumlah → langsung masuk daftar.
  /// Anggota dibuat otomatis (pakai anggota yang sudah ada kalau nama sama).
  void addEntry() {
    final g = group;
    if (g == null) return;
    final name = _nameCtrl.text.trim();
    final desc = _descCtrl.text.trim();
    final amount = int.tryParse(_amountCtrl.text);
    if (name.isEmpty) {
      setState(() => _expenseError = 'Nama anggota wajib diisi.');
      return;
    }
    if (desc.isEmpty) {
      setState(() => _expenseError = 'Nama pengeluaran wajib diisi.');
      return;
    }
    if (amount == null || amount <= 0) {
      setState(() => _expenseError = 'Jumlah harus angka lebih dari 0.');
      return;
    }
    // Cari anggota dengan nama yang sama (abaikan besar/kecil huruf)
    var member = g.members
        .where((m) => m.name.toLowerCase() == name.toLowerCase())
        .firstOrNull;
    var members = g.members;
    if (member == null) {
      member = GroupMember(
          id: DateTime.now().millisecondsSinceEpoch.toString(), name: name);
      members = [...members, member];
    }
    final expense = Expense(
      id: '${DateTime.now().millisecondsSinceEpoch}-e',
      description: desc,
      amount: amount,
      paidBy: member.id,
    );
    saveGroup(g.copyWith(members: members, expenses: [...g.expenses, expense]));
    // "Terus aja ke bawah": nama anggota dipertahankan, fokus ke pengeluaran
    _descCtrl.clear();
    _amountCtrl.clear();
    setState(() => _expenseError = null);
  }

  /// Edit entri (nama anggota / pengeluaran / jumlah) — hasil ikut berubah.
  void editEntry(Expense e) {
    final g = group;
    if (g == null) return;
    final member = g.members.where((m) => m.id == e.paidBy).firstOrNull;
    final nameCtrl = TextEditingController(text: member?.name ?? '');
    final descCtrl = TextEditingController(text: e.description);
    final amountCtrl =
        TextEditingController(text: e.amount.toString());
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: theme.theme.card,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Edit Entri',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: theme.theme.text)),
              const SizedBox(height: 15),
              _modalInput(theme.theme, 'Nama anggota...', nameCtrl),
              _modalInput(theme.theme, 'Nama pengeluaran...', descCtrl),
              _modalInput(theme.theme, 'Jumlah (Rp)', amountCtrl,
                  keyboardType: TextInputType.number),
              _modalButton(theme.theme, theme.theme.accent, 'Simpan', () {
                final newName = nameCtrl.text.trim();
                final newDesc = descCtrl.text.trim();
                final newAmount = int.tryParse(amountCtrl.text);
                if (newName.isEmpty ||
                    newDesc.isEmpty ||
                    newAmount == null ||
                    newAmount <= 0) {
                  return;
                }
                var members = g.members;
                var payer = members
                    .where((m) =>
                        m.name.toLowerCase() == newName.toLowerCase())
                    .firstOrNull;
                if (payer == null) {
                  payer = GroupMember(
                      id: DateTime.now().millisecondsSinceEpoch.toString(),
                      name: newName);
                  members = [...members, payer];
                } else if (member != null && member.id != payer.id) {
                  // Nama diubah ke anggota lain: gabungkan
                  members = members.where((m) => m.id != member.id).toList();
                }
                final updated = g.copyWith(
                  members: members,
                  expenses: [
                    for (final x in g.expenses)
                      if (x.id == e.id)
                        Expense(
                            id: x.id,
                            description: newDesc,
                            amount: newAmount,
                            paidBy: payer.id)
                      else
                        x,
                  ],
                );
                saveGroup(updated);
                Navigator.pop(ctx);
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> removeExpense(String id) async {
    final g = group;
    if (g == null) return;
    final confirmed = await _confirm(
        'Hapus Pengeluaran', 'Yakin ingin menghapus pengeluaran ini?');
    if (confirmed != true) return;
    saveGroup(g.copyWith(expenses: g.expenses.where((e) => e.id != id).toList()));
  }

  Future<bool?> _confirm(String title, String msg) => showDialog<bool>(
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
                child: Text('Hapus',
                    style: TextStyle(
                        color: ThemeController.instance.theme.notification))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = theme.theme;
    final g = group;
    if (g == null) {
      return Scaffold(
        backgroundColor: t.background,
        body: Center(
          child: Text('Memuat...',
              style: TextStyle(color: t.textSecondary)),
        ),
      );
    }

    final totalExpense = g.expenses.fold<num>(0, (s, e) => s + e.amount);
    final memberCount = g.members.length;
    final calc = calculateSettlements(g);

    return Scaffold(
      backgroundColor: t.background,
      appBar: AppBar(
        backgroundColor: t.background,
        foregroundColor: t.text,
        elevation: 0,
        centerTitle: false,
        title: Text('Detail Iuran',
            style: t.title(20)),
      ),
      body: SafeArea(
        child: Stack(
          children: [
            ListView(
              padding: const EdgeInsets.all(20),
              children: [
                // FORM ENTRI CEPAT: Nama + Pengeluaran + Jumlah langsung
                _section(t, [
                  _sectionHeader(t, Icons.edit_note, 'Entri Iuran',
                      Icons.add, t.accent, addEntry),
                  Text(
                      'Isi nama anggota, nama pengeluaran, dan jumlah — terus tambah ke bawah.',
                      style: TextStyle(
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          color: t.textSecondary)),
                  const SizedBox(height: 12),
                  _entryInput(t, 'Nama anggota', _nameCtrl),
                  _entryInput(t, 'Nama pengeluaran', _descCtrl),
                  _entryInput(t, 'Jumlah (Rp)', _amountCtrl,
                      keyboardType: TextInputType.number,
                      onSubmit: addEntry),
                  if (_expenseError != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(_expenseError!,
                          style: TextStyle(
                              color: t.notification, fontSize: 12)),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: addEntry,
                          child: Container(
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: t.accent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Text('Tambah Entri',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: Color(0xFF081207),
                                    fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (g.expenses.isEmpty)
                    Text('Belum ada entri. Tambahkan pengeluaran pertama.',
                        style: TextStyle(
                            fontSize: 13,
                            fontStyle: FontStyle.italic,
                            color: t.textSecondary))
                  else
                    for (final e in g.expenses)
                      Container(
                        padding:
                            const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                                color: t.border, width: 0.5),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: () => editEntry(e),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(e.description,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w500,
                                            color: t.text)),
                                    const SizedBox(height: 2),
                                    Text(
                                        g.members
                                                .where((m) => m.id == e.paidBy)
                                                .firstOrNull
                                                ?.name ??
                                            '?',
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: t.textSecondary)),
                                  ],
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                Text(formatRupiah(e.amount),
                                    style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: t.accent)),
                                const SizedBox(width: 6),
                                GestureDetector(
                                  onTap: () => editEntry(e),
                                  child: Icon(Icons.edit_outlined,
                                      color: t.textSecondary, size: 16),
                                ),
                                const SizedBox(width: 6),
                                GestureDetector(
                                  onTap: () => removeExpense(e.id),
                                  child: Icon(Icons.delete_outline,
                                      color: t.notification, size: 16),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                ]),
                if (calc.balances.isNotEmpty)
                  _section(t, [
                    Row(
                      children: [
                        Icon(Icons.swap_horiz, color: t.accent, size: 20),
                        const SizedBox(width: 8),
                        Text('Ringkasan Iuran',
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: t.text)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (memberCount > 0 && totalExpense > 0)
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: t.accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            _summaryRow(t, 'Total Pengeluaran',
                                formatRupiah(totalExpense)),
                            Divider(color: t.border),
                            _summaryRow(
                                t,
                                'Dibagi $memberCount orang',
                                '${formatRupiah((totalExpense / memberCount).round())}/orang',
                                valueColor: t.accent),
                          ],
                        ),
                      ),
                    const SizedBox(height: 12),
                    Text('Status per anggota:',
                        style: TextStyle(
                            fontSize: 13, color: t.textSecondary)),
                    const SizedBox(height: 8),
                    for (final b in calc.balances)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: t.card,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: t.border),
                        ),
                        child: Row(
                          mainAxisAlignment:
                              MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(b.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: t.text)),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('Iuran ${formatRupiah(b.paid)}',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: t.textSecondary)),
                                if (b.balance > 0)
                                  Text('Menerima ${formatRupiah(b.balance)}',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: t.success)),
                                if (b.balance < 0)
                                  Text(
                                      'Kurang ${formatRupiah(b.balance.abs())}',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: t.notification)),
                                if (b.balance == 0)
                                  Text('Lunas',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: t.textSecondary)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    if (calc.settlements.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text('Cara penyelesaian:',
                          style: TextStyle(
                              fontSize: 13, color: t.textSecondary)),
                      const SizedBox(height: 8),
                      for (final s in calc.settlements)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: t.background,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: t.border),
                          ),
                          child: Row(
                            mainAxisAlignment:
                                MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text.rich(TextSpan(children: [
                                  TextSpan(
                                      text: s.from,
                                      style: TextStyle(
                                          color: t.notification,
                                          fontWeight: FontWeight.w700)),
                                  TextSpan(
                                      text: '  transfer ke  ',
                                      style:
                                          TextStyle(color: t.text)),
                                  TextSpan(
                                      text: s.to,
                                      style: TextStyle(
                                          color: t.success,
                                          fontWeight: FontWeight.w700)),
                                ]),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                              ),
                              const SizedBox(width: 8),
                              Text(formatRupiah(s.amount),
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: t.accent)),
                            ],
                          ),
                        ),
                    ],
                  ]),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(AppTheme t, List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _sectionHeader(AppTheme t, IconData icon, String title, IconData addIcon,
      Color addColor, VoidCallback onAdd) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                Icon(icon, color: t.accent, size: 18),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: t.text)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: onAdd,
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: addColor,
                shape: BoxShape.circle,
              ),
              child: Icon(addIcon, color: Colors.white, size: 16),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(AppTheme t, String label, String value,
      {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: TextStyle(fontSize: 13, color: t.textSecondary)),
          Text(value,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: valueColor ?? t.text)),
        ],
      ),
    );
  }

  Widget _entryInput(AppTheme t, String label, TextEditingController ctrl,
      {TextInputType? keyboardType, VoidCallback? onSubmit}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: ctrl,
        keyboardType: keyboardType,
        style: TextStyle(color: t.text),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(color: t.textSecondary),
          filled: true,
          fillColor: t.background,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: t.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: t.border),
          ),
        ),
        onSubmitted: onSubmit == null ? null : (_) => onSubmit(),
      ),
    );
  }

  Widget _modalInput(AppTheme t, String hint, TextEditingController ctrl,
      {TextInputType? keyboardType, VoidCallback? onSubmitted}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: ctrl,
        autofocus: true,
        keyboardType: keyboardType,
        style: TextStyle(color: t.text),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: t.textSecondary),
          filled: true,
          fillColor: t.background,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: t.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: t.border),
          ),
        ),
        onSubmitted: onSubmitted == null ? null : (_) => onSubmitted(),
      ),
    );
  }

  Widget _modalButton(AppTheme t, Color color, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(label,
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.bold)),
      ),
    );
  }
}
