import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// Satu menu pada [FloatingAnimatedNavbar].
class FloatingNavItem {
  final IconData icon;
  final String label;
  const FloatingNavItem({required this.icon, required this.label});
}

/// Navbar bawah melayang (floating) bergaya pill, dengan animasi per-item:
/// item AKTIF melebar jadi kapsul + menampilkan ikon & label bersisian,
/// item TIDAK AKTIF bulat (circular) & hanya ikon. Transisi lebar/item
/// smooth (AnimatedContainer, 300ms), tanpa jumping.
///
/// Cara pakai (pilih salah satu):
/// 1) Di `bottomNavigationBar:` — `bottomNavigationBar: FloatingAnimatedNavbar(...)`
/// 2) Melayang di dalam `Stack` pada Scaffold (posisi tengah bawah):
///    ```
///    Scaffold(
///      body: Stack(children: [
///        const _Content(),
///        Align(
///          alignment: Alignment.bottomCenter,
///          child: Padding(
///            padding: const EdgeInsets.only(bottom: 20),
///            child: FloatingAnimatedNavbar(onItemSelected: (i) {}),
///          ),
///        ),
///      ]),
///    );
///    ```
///
/// State bisa diatur dari parent (controlled) dengan mengirim `selectedIndex`,
/// atau dikelola internal (uncontrolled) berbasis `initialIndex`.
class FloatingAnimatedNavbar extends StatefulWidget {
  /// Index aktif dari parent. null = mode uncontrolled (pakai [initialIndex]).
  final int? selectedIndex;
  final ValueChanged<int> onItemSelected;
  final int initialIndex;
  final List<FloatingNavItem> items;

  // Untuk di-override kalau butuh warna/tema berbeda.
  final Color backgroundColor;
  final Color highlightColor; // bg item aktif (kapsul)
  final Color activeColor; // warna ikon/teks item aktif
  final Color inactiveColor; // warna ikon item tak aktif
  final double itemSize; // tinggi & lebar lingkaran item
  final Duration animationDuration;

  const FloatingAnimatedNavbar({
    super.key,
    this.selectedIndex,
    this.initialIndex = 0,
    required this.onItemSelected,
    this.items = const [
      FloatingNavItem(icon: Icons.home, label: 'Home'),
      FloatingNavItem(icon: Icons.landscape, label: 'Gunung'),
      FloatingNavItem(icon: Icons.auto_awesome, label: 'AI'),
      FloatingNavItem(icon: Icons.settings_outlined, label: 'Settings'),
    ],
    this.backgroundColor = Colors.white,
    this.highlightColor = const Color(0xFFF2F2F2),
    this.activeColor = const Color(0xFF1A1A1A),
    this.inactiveColor = const Color(0xFF9E9E9E),
    this.itemSize = 54,
    this.animationDuration = const Duration(milliseconds: 300),
  });

  @override
  State<FloatingAnimatedNavbar> createState() => _FloatingAnimatedNavbarState();
}

class _FloatingAnimatedNavbarState extends State<FloatingAnimatedNavbar> {
  late int _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.selectedIndex ?? widget.initialIndex;
  }

  @override
  void didUpdateWidget(FloatingAnimatedNavbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Patuhi sumber kontrol dari parent kalau controlled.
    if (widget.selectedIndex != null && widget.selectedIndex != _selected) {
      _selected = widget.selectedIndex!;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Efek kaca (glass): blur konten di belakang + warna tembus pandang.
    // Warna dasar dari [backgroundColor] (di-alpha 0.6), shadow lembut di
    // lapisan luar supaya tidak terpotong ClipRRect.
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(50),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(50),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: widget.backgroundColor.withValues(alpha: 0.60),
              borderRadius: BorderRadius.circular(50),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.30),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < widget.items.length; i++) ...[
                  _buildItem(i),
                  if (i < widget.items.length - 1) const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildItem(int index) {
    final selected = index == _selected;
    final item = widget.items[index];
    return GestureDetector(
      onTap: () {
        setState(() => _selected = index);
        widget.onItemSelected(index);
      },
      child: AnimatedContainer(
        duration: widget.animationDuration,
        curve: Curves.easeOutCubic,
        height: widget.itemSize,
        width: selected ? _expandedWidth(item) : widget.itemSize,
        padding: EdgeInsets.symmetric(horizontal: selected ? 12 : 0),
        decoration: BoxDecoration(
          color: selected ? widget.highlightColor : Colors.transparent,
          borderRadius: BorderRadius.circular(widget.itemSize / 2),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(item.icon,
                color: selected ? widget.activeColor : widget.inactiveColor,
                size: 24),
            // Flexible: label tidak pernah meluber (kalau kapsul sempit,
            // teks di-ellipsis), jadi tidak ada RenderFlex overflow.
            Flexible(
              child: ClipRect(
                child: AnimatedAlign(
                  duration: widget.animationDuration,
                  curve: Curves.easeOut,
                  alignment: Alignment.centerLeft,
                  widthFactor: selected ? 1.0 : 0.0,
                  child: AnimatedOpacity(
                    opacity: selected ? 1.0 : 0.0,
                    duration: widget.animationDuration,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: widget.activeColor,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Lebar kapsul saat aktif: ikon(24) + gap(8) + teks (estimasi ~10px/karakter
  /// utk font 13 w700 PlusJakartaSans — sebenarnya ~9.5-10.5, jangan <9.5
  /// atau label 'Home'/'Gunung' terpotong jadi "Ho..." / "Gunu...").
  double _expandedWidth(FloatingNavItem item) {
    final contentW = 24 + 8 + (item.label.length * 10.0);
    final w = contentW + 24;
    return w < widget.itemSize ? widget.itemSize : w;
  }
}
