import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../theme.dart';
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
        title: Text('Riwayat',
            style: TextStyle(fontWeight: FontWeight.bold, color: t.text)),
      ),
      body: SafeArea(
        child: trips.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(40),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.history,
                          color: t.textSecondary, size: 60),
                      const SizedBox(height: 20),
                      Text('Belum ada riwayat perjalanan.',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: t.textSecondary),
                          textAlign: TextAlign.center),
                      const SizedBox(height: 10),
                      Text('Mulai merekam pendakian Anda di menu Navigasi.',
                          style: TextStyle(
                              fontSize: 14, color: t.textSecondary),
                          textAlign: TextAlign.center),
                    ],
                  ),
                ),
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
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 15),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: t.border),
          boxShadow: const [
            BoxShadow(color: Colors.black12, blurRadius: 3),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.calendar_today,
                        color: t.accent, size: 14),
                    const SizedBox(width: 6),
                    Text(trip.date,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: t.textSecondary)),
                  ],
                ),
                GestureDetector(
                  onTap: onDelete,
                  child: Icon(Icons.delete_outline,
                      color: t.notification, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Pendakian Gunung',
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: t.text)),
            const SizedBox(height: 15),
            Row(
              children: [
                _stat(t, Icons.route, '${trip.distance.toDouble().toStringAsFixed(2)} km'),
                if (trip.maxElev != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 20),
                    child: _stat(t, Icons.trending_up,
                        '${trip.maxElev} m',
                        valueColor: t.accent),
                  ),
                Padding(
                  padding: const EdgeInsets.only(left: 20),
                  child: _stat(t, Icons.schedule, trip.durationStr),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(AppTheme t, IconData icon, String value, {Color? valueColor}) {
    return Row(
      children: [
        Icon(icon, color: t.textSecondary, size: 16),
        const SizedBox(width: 8),
        Text(value,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: valueColor ?? t.text)),
      ],
    );
  }
}
