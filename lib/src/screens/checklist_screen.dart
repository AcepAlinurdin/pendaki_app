import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../theme.dart';
import '../widgets/app_widgets.dart';

const _initItems = [
  ChecklistItem(id: '1', title: 'Tenda Kapasitas 2-3', category: 'Perlengkapan Camp'),
  ChecklistItem(id: '2', title: 'Matras & Sleeping Bag', category: 'Perlengkapan Tidur'),
  ChecklistItem(id: '3', title: 'Kompor & Gas Portable', category: 'Logistik'),
  ChecklistItem(id: '4', title: 'Jaket Gunung (Waterproof)', category: 'Pakaian'),
  ChecklistItem(id: '5', title: 'First Aid Kit (P3K)', category: 'Medis'),
];

/// Port dari src/screens/ChecklistScreen.tsx
class ChecklistScreen extends StatefulWidget {
  const ChecklistScreen({super.key});

  @override
  State<ChecklistScreen> createState() => _ChecklistScreenState();
}

class _ChecklistScreenState extends State<ChecklistScreen> {
  final ThemeController theme = ThemeController.instance;
  List<ChecklistItem> items = [];
  final _inputCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    loadItems();
  }

  Future<void> loadItems() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString('checklist_items');
      if (stored != null) {
        final parsed = (jsonDecode(stored) as List)
            .map((e) => ChecklistItem.fromJson(e as Map<String, dynamic>))
            .toList();
        if (mounted) setState(() => items = parsed);
      } else {
        setState(() => items = List.of(_initItems));
      }
    } catch (_) {}
  }

  Future<void> saveItems(List<ChecklistItem> newItems) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'checklist_items', jsonEncode(newItems.map((i) => i.toJson()).toList()));
  }

  void toggleItem(String id) {
    final updated = items
        .map((i) =>
            i.id == id ? ChecklistItem(id: i.id, title: i.title, category: i.category, completed: !i.completed) : i)
        .toList();
    setState(() => items = updated);
    saveItems(updated);
  }

  void addItem() {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    final item = ChecklistItem(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      title: text,
      category: 'Kustom',
    );
    final updated = [...items, item];
    setState(() => items = updated);
    saveItems(updated);
    _inputCtrl.clear();
  }

  void removeItem(String id) {
    final updated = items.where((i) => i.id != id).toList();
    setState(() => items = updated);
    saveItems(updated);
  }

  @override
  Widget build(BuildContext context) {
    final t = theme.theme;
    final completedCount = items.where((i) => i.completed).length;
    final progress =
        items.isNotEmpty ? (completedCount / items.length * 100) : 0.0;

    return Scaffold(
      backgroundColor: t.background,
      appBar: AppBar(
        backgroundColor: t.background,
        foregroundColor: t.text,
        elevation: 0,
        centerTitle: false,
        title: Text('Packing List',
            style: t.title(20)),
      ),
      body: Column(
        children: [
          AppCard(
            margin: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('$completedCount dari ${items.length} barang siap',
                        style: TextStyle(
                            fontSize: 13, color: t.textSecondary)),
                    Text('${progress.toStringAsFixed(0)}%',
                        style: t.display(24, color: t.accent)),
                  ],
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress / 100,
                    minHeight: 8,
                    backgroundColor: t.border,
                    color: t.accent,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    style: TextStyle(color: t.text),
                    decoration: InputDecoration(
                      hintText: 'Tambah barang baru...',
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
                    onSubmitted: (_) => addItem(),
                  ),
                ),
                const SizedBox(width: 10),
                GestureDetector(
                  onTap: addItem,
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: t.primary,
                      shape: BoxShape.circle,
                    ),
                    child:
                        const Icon(Icons.add, color: Colors.white, size: 24),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              itemCount: items.length,
              itemBuilder: (context, i) {
                final item = items[i];
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: t.card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: t.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => toggleItem(item.id),
                          child: Row(
                            children: [
                              Icon(
                                item.completed
                                    ? Icons.check_circle
                                    : Icons.circle_outlined,
                                color: item.completed
                                    ? t.success
                                    : t.textSecondary,
                                size: 24,
                              ),
                              const SizedBox(width: 15),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.title,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w500,
                                        color: item.completed
                                            ? t.textSecondary
                                            : t.text,
                                        decoration: item.completed
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(item.category,
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: t.textSecondary)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => removeItem(item.id),
                        child: Icon(Icons.delete_outline,
                            color: t.notification, size: 20),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
