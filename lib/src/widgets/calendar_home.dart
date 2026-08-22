import 'package:flutter/material.dart';

import '../theme.dart';

/// Hari libur nasional Indonesia.
///
/// Yang di sini = tanggal TETAP yang pasti sama setiap tahun. Libur yang
/// ikut kalender hijriah/kalender dan berubah-ubah (Idul Fitri, Imlek,
/// Nyepi, Waisak, Maulid, Idul Adha, Isra Mikraj, Kenaikan Isa) silakan
/// tambahkan entrinya per tahun di daftar ini.
class Holiday {
  final int month; // 1-12
  final int day; // 1-31
  final String name;
  const Holiday(this.month, this.day, this.name);
}

/// Hari libur nasional tanggal tetap (Indonesia).
const List<Holiday> kHolidays = [
  Holiday(1, 1, 'Tahun Baru'),
  Holiday(5, 1, 'Hari Buruh'),
  Holiday(6, 1, 'Lahir Pancasila'),
  Holiday(8, 17, 'Kemerdekaan'),
  Holiday(12, 25, 'Natal'),
];

/// Kalender untuk beranda: tampilkan bulan berjalan, tandai hari libur
/// (tanggal hijau) + labelnya, dan beri highlight untuk hari ini.
class HomeCalendar extends StatefulWidget {
  const HomeCalendar({super.key});

  @override
  State<HomeCalendar> createState() => _HomeCalendarState();
}

class _HomeCalendarState extends State<HomeCalendar> {
  late DateTime _month; // hari pertama bulan yang ditampilkan
  final DateTime _today = DateTime.now();

  static const _monthNames = [
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
    'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
  ];
  static const _wd = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _month = DateTime(n.year, n.month);
  }

  String get _monthTitle => '${_monthNames[_month.month - 1]} ${_month.year}';

  Holiday? _holidayOn(int day) {
    for (final h in kHolidays) {
      if (h.month == _month.month && h.day == day) return h;
    }
    return null;
  }

  void _shift(int delta) {
    setState(() => _month = DateTime(_month.year, _month.month + delta));
  }

  @override
  Widget build(BuildContext context) {
    // WAJIB self-listening ke ThemeController: dipakai sebagai `const`
    // di home_screen → kalau tidak, saat tema berubah (mode gelap/terang)
    // widget tidak rebuild (const = instance identik = skip rebuild) dan
    // kalender tetap warna lama sampai pindah bulan (setState).
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) => _buildCalendar(ThemeController.instance.theme),
    );
  }

  Widget _buildCalendar(AppTheme t) {
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final firstDow =
        DateTime(_month.year, _month.month, 1).weekday - 1; // Sen=1->0 ... Min=7->6

    final cells = <int?>[];
    for (var i = 0; i < firstDow; i++) {
      cells.add(null);
    }
    for (var d = 1; d <= daysInMonth; d++) {
      cells.add(d);
    }
    while (cells.length % 7 != 0) {
      cells.add(null);
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: t.textSecondary.withValues(alpha: 0.6), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: t.isDark ? 0.25 : 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Text(_monthTitle, style: t.title(16)),
              const Spacer(),
              _arrow(t, Icons.chevron_left, () => _shift(-1)),
              const SizedBox(width: 6),
              _arrow(t, Icons.chevron_right, () => _shift(1)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < _wd.length; i++)
                Expanded(
                  child: Center(
                    child: Text(
                      _wd[i],
                      style: t.labelCaps(
                        size: 9.5,
                        color: (i == 5 || i == 6) ? t.success : null,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var row = 0; row < cells.length; row += 7)
            Row(
              children: [
                for (var c = 0; c < 7; c++)
                  Expanded(child: _cell(t, cells[row + c])),
              ],
            ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: t.success,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text('Tanggal hijau = naik gunung',
                  style: TextStyle(fontSize: 10, color: t.textSecondary)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _arrow(AppTheme t, IconData ic, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: t.accent.withValues(alpha: 0.08),
          shape: BoxShape.circle,
        ),
        child: Icon(ic, color: t.textSecondary, size: 18),
      ),
    );
  }

  bool _isWeekend(int day) {
    final w = DateTime(_month.year, _month.month, day).weekday;
    return w == 6 || w == 7; // Sabtu=6, Minggu=7
  }

  Widget _cell(AppTheme t, int? day) {
    final isToday = day != null &&
        day == _today.day &&
        _month.month == _today.month &&
        _month.year == _today.year;
    final h = day != null ? _holidayOn(day) : null;
    final isWeekend = day != null && _isWeekend(day);
    // Tanda hijau = hari libur ATAU akhir pekan (Sabtu/Minggu).
    final marked = h != null || isWeekend;
    final label = marked ? 'Naik Gunung' : null;

    return SizedBox(
      height: 36,
      child: Column(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            // Hari ini SELALU diberi lingkaran ember (menang atas tanda
            // hijau) supaya terlihat jelas — sebelumnya hari ini yang jatuh
            // di Sabtu/Minggu tampil hijau seperti akhir pekan lain.
            decoration: isToday
                ? BoxDecoration(
                    color: t.accent,
                    shape: BoxShape.circle,
                  )
                : marked
                    ? BoxDecoration(
                        color: t.success.withValues(alpha: 0.12),
                        shape: BoxShape.circle)
                    : null,
            child: day == null
                ? null
                : Text(
                    '$day',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isToday
                          ? const Color(0xFF081207)
                          : marked
                              ? t.success
                              : t.text,
                    ),
                  ),
          ),
          if (label != null)
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 7, color: t.success),
              ),
            )
          else
            const Spacer(),
        ],
      ),
    );
  }
}
