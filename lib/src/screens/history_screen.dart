import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/route_silhouette.dart';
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
    final rawName = trip.mountainName ?? '';
    final name =
        rawName.trim().isEmpty ? 'Pendakian Gunung' : rawName;
    return AppCard(
      onTap: onTap,
      margin: const EdgeInsets.only(bottom: 14),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Hero gradien hutan + siluet gunung (kartu tidak monoton lagi)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: t.primary,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(AppRadii.lg),
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  right: -10,
                  bottom: -16,
                  width: 160,
                  child: MountainBackdrop(
                    height: 76,
                    layers: [
                      Colors.white.withValues(alpha: 0.05),
                      Colors.white.withValues(alpha: 0.09),
                    ],
                  ),
                ),
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.16),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.35)),
                      ),
                      child: const Icon(Icons.landscape_rounded,
                          color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: Colors.white),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              const Icon(Icons.calendar_today,
                                  color: Colors.white70, size: 10),
                              const SizedBox(width: 4),
                              Text(
                                trip.date,
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white
                                        .withValues(alpha: 0.75)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: onDelete,
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                        child: Icon(
                            Icons.delete_outline,
                            color: Colors.white.withValues(alpha: 0.9),
                            size: 17),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Body: statistik (elevasi dibulatkan) + kartu mini siluet rute
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      StatTile(
                        value: trip.distance.toDouble().toStringAsFixed(1),
                        label: 'km · Jarak',
                      ),
                      const SizedBox(height: 10),
                      StatTile(
                        value: trip.maxElev != null
                            ? '${trip.maxElev!.round()}'
                            : '—',
                        label: 'm · Tertinggi',
                        valueColor: trip.maxElev != null
                            ? t.accent
                            : t.textSecondary,
                      ),
                      const SizedBox(height: 10),
                      StatTile(value: trip.durationStr, label: 'Durasi'),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    color: t.accent.withValues(
                        alpha: t.isDark ? 0.16 : 0.08),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: t.accent.withValues(alpha: 0.18)),
                  ),
                  child: Center(
                    child: RouteSilhouette(
                        points: trip.path, color: t.accent, size: 34),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
