import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../theme.dart';
import '../widgets/app_widgets.dart';
import 'expense_group_detail_screen.dart';

const _storageKey = 'expense_groups';

String formatRupiah(num amount) {
  final s = amount.toStringAsFixed(0);
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    buf.write(s[i]);
    final remaining = s.length - i - 1;
    if (remaining > 0 && remaining % 3 == 0) buf.write('.');
  }
  return 'Rp$buf';
}

/// Port dari src/screens/ExpenseGroupListScreen.tsx
class ExpenseGroupListScreen extends StatefulWidget {
  const ExpenseGroupListScreen({super.key});

  @override
  State<ExpenseGroupListScreen> createState() => _ExpenseGroupListScreenState();
}

class _ExpenseGroupListScreenState extends State<ExpenseGroupListScreen> {
  final ThemeController theme = ThemeController.instance;
  List<ExpenseGroup> groups = [];
  final _nameCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    loadGroups();
  }

  Future<void> loadGroups() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_storageKey);
      if (stored != null) {
        final parsed = (jsonDecode(stored) as List)
            .map((e) => ExpenseGroup.fromJson(e as Map<String, dynamic>))
            .toList();
        if (mounted) setState(() => groups = parsed);
      }
    } catch (_) {}
  }

  Future<void> saveGroups(List<ExpenseGroup> newGroups) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _storageKey, jsonEncode(newGroups.map((g) => g.toJson()).toList()));
    if (mounted) setState(() => groups = newGroups);
  }

  void addGroup() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final group = ExpenseGroup(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name,
      members: [],
      expenses: [],
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    saveGroups([...groups, group]);
    _nameCtrl.clear();
  }

  Future<void> deleteGroup(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Grup'),
        content: const Text('Yakin ingin menghapus grup iuran ini?'),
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
    if (confirmed != true) return;
    await saveGroups(groups.where((g) => g.id != id).toList());
  }

  num getTotalExpense(ExpenseGroup group) =>
      group.expenses.fold<num>(0, (sum, e) => sum + e.amount);

  @override
  Widget build(BuildContext context) {
    final t = theme.theme;
    final sorted = [...groups]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return Scaffold(
      backgroundColor: t.background,
      appBar: AppBar(
        backgroundColor: t.background,
        foregroundColor: t.text,
        elevation: 0,
        centerTitle: false,
        title: Text('Patungan',
            style: t.title(20)),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _nameCtrl,
                      style: TextStyle(color: t.text),
                      decoration: InputDecoration(
                        hintText: 'Nama grup baru...',
                        hintStyle: TextStyle(color: t.textSecondary),
                        filled: true,
                        fillColor: t.card,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: t.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: t.border),
                        ),
                      ),
                      onSubmitted: (_) => addGroup(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  GestureDetector(
                    onTap: addGroup,
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: t.accent,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.add, color: Colors.white, size: 24),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: groups.isEmpty
                  ? const EmptyState(
                      icon: Icons.payments_outlined,
                      title: 'Belum ada grup iuran',
                      message:
                          'Buat grup untuk mulai mencatat dan membagi pengeluaran pendakian.',
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 110),
                      itemCount: sorted.length,
                      itemBuilder: (context, i) {
                        final item = sorted[i];
                        return AppCard(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ExpenseGroupDetailScreen(
                                    groupId: item.id),
                              ),
                            ).then((_) => loadGroups());
                          },
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(item.name,
                                              style: t.title(16)),
                                        ),
                                        Icon(Icons.chevron_right,
                                            color: t.textSecondary,
                                            size: 18),
                                      ],
                                    ),
                                  ),
                                  GestureDetector(
                                    onTap: () => deleteGroup(item.id),
                                    child: Icon(Icons.delete_outline,
                                        color: t.notification, size: 18),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  _stat(t, Icons.groups,
                                      '${item.members.length} anggota'),
                                  const SizedBox(width: 16),
                                  _stat(t, Icons.receipt_long,
                                      '${item.expenses.length} pengeluaran'),
                                  const Spacer(),
                                  Row(
                                    children: [
                                      Icon(Icons.payments,
                                          color: t.accent, size: 14),
                                      const SizedBox(width: 4),
                                      Text(
                                          formatRupiah(
                                              getTotalExpense(item)),
                                          style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                              color: t.accent)),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(AppTheme t, IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, color: t.textSecondary, size: 14),
        const SizedBox(width: 4),
        Text(text,
            style: TextStyle(fontSize: 12, color: t.textSecondary)),
      ],
    );
  }
}
