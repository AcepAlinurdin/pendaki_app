import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../theme.dart';
import '../widgets/app_widgets.dart';
import 'trip_detail_screen.dart';

/// Port dari src/screens/HistoryScreen.tsx
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final ThemeController theme = ThemeController.instance;
  List<Trip> trips = [];

  @override
  void initState() {
    super.initState();
    loadTrips();
  }

  Future<void> loadTrips() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString('saved_trips');
      if (stored != null) {
        final parsed = (jsonDecode(stored) as List)
            .map((e) => Trip.fromJson(e as Map<String, dynamic>))
            .toList();
        parsed.sort((a, b) => b.id.compareTo(a.id));
        if (mounted) setState(() => trips = parsed);
      }
    } catch (_) {}
  }

  Future<void> deleteTrip(num id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Riwayat'),
        content: const Text('Apakah Anda yakin ingin menghapus data perjalanan ini?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hapus',
                  style: TextStyle(color: Color(0xFFFF3B30)))),
        ],
      ),
    );
    if (confirmed != true) return;
    final updated = trips.where((t) => t.id != id).toList();
    setState(() => trips = updated);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'saved_trips', jsonEncode(updated.map((t) => t.toJson()).toList()));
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
        title: Text('Riwayat',
            style: t.title(20)),
      ),
      body: SafeArea(
        child: trips.isEmpty
            ? const EmptyState(
                icon: Icons.history,
                title: 'Belum ada riwayat perjalanan',
                message:
                    'Buka peta gunung, tekan tombol rekam, lalu simpan saat selesai.',
              )
            : RefreshIndicator(
                onRefresh: loadTrips,
                child: ListView.builder(
                  padding: const EdgeInsets.all(20),
                  itemCount: trips.length,
                  itemBuilder: (context, i) {
                    final item = trips[i];
                    return _TripCard(
                      trip: item,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => TripDetailScreen(trip: item),
                          ),
                        );
                      },
                      onDelete: () => deleteTrip(item.id),
                    );
                  },
                ),
              ),
      ),
    );
  }
}

class _TripCard extends StatelessWidget {
  final Trip trip;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _TripCard(
      {required this.trip, required this.onTap, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final t = ThemeController.instance.theme;
    return AppCard(
      onTap: onTap,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: t.accent.withValues(
                      alpha: t.isDark ? 0.18 : 0.10),
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.calendar_today, color: t.accent, size: 11),
                    const SizedBox(width: 5),
                    Text(trip.date,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: t.accent)),
                  ],
                ),
              ),
              GestureDetector(
                onTap: onDelete,
                child: Icon(Icons.delete_outline,
                    color: t.textSecondary, size: 19),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(trip.mountainName ?? 'Pendakian Gunung',
              style: t.title(17)),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: StatTile(
                  value: trip.distance.toDouble().toStringAsFixed(1),
                  label: 'km · Jarak',
                ),
              ),
              Expanded(
                child: StatTile(
                  value: trip.maxElev != null ? '${trip.maxElev}' : '—',
                  label: 'm · Tertinggi',
                  valueColor:
                      trip.maxElev != null ? t.accent : t.textSecondary,
                ),
              ),
              Expanded(
                child: StatTile(
                  value: trip.durationStr,
                  label: 'Durasi',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
