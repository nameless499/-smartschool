import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Page controls for long student lists: "Showing 21–40 of 132" and
/// numbered page buttons. Lists show [PaginationBar.pageSize] rows a page.
///
/// The bar hides itself when everything fits on one page.
class PaginationBar extends StatelessWidget {
  /// Rows per page on every student list.
  static const int pageSize = 20;

  /// Number of pages for [total] rows (at least 1).
  static int pageCount(int total, [int size = pageSize]) =>
      total <= 0 ? 1 : (total / size).ceil();

  /// [page] kept inside the pages that exist, e.g. after a filter shrinks
  /// the list.
  static int clampPage(int page, int total, [int size = pageSize]) =>
      page.clamp(0, pageCount(total, size) - 1);

  /// The rows shown on [page] (0-based).
  static List<T> slice<T>(List<T> items, int page, [int size = pageSize]) {
    final p = clampPage(page, items.length, size);
    final start = p * size;
    return items.sublist(start, math.min(start + size, items.length));
  }

  /// Current page, 0-based.
  final int page;
  final int totalItems;
  final int itemsPerPage;
  final ValueChanged<int> onPageChanged;
  final Color color;
  final EdgeInsetsGeometry padding;

  const PaginationBar({
    super.key,
    required this.page,
    required this.totalItems,
    required this.onPageChanged,
    this.itemsPerPage = pageSize,
    this.color = const Color(0xFF006633),
    this.padding = const EdgeInsets.symmetric(vertical: 10),
  });

  @override
  Widget build(BuildContext context) {
    final pages = pageCount(totalItems, itemsPerPage);
    if (pages <= 1) return const SizedBox.shrink();

    final current = clampPage(page, totalItems, itemsPerPage);
    final first = current * itemsPerPage + 1;
    final last = math.min((current + 1) * itemsPerPage, totalItems);

    return Padding(
      padding: padding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 520;

          final summary = Text(
            'Showing $first–$last of $totalItems',
            style: GoogleFonts.poppins(
              fontSize: 11.5,
              color: Colors.grey.shade600,
            ),
          );

          final controls = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _arrow(
                Icons.chevron_left_rounded,
                'Previous page',
                current > 0 ? () => onPageChanged(current - 1) : null,
              ),
              if (narrow)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'Page ${current + 1} of $pages',
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey.shade800,
                    ),
                  ),
                )
              else
                for (final p in _visiblePages(current, pages))
                  p == null ? _ellipsis() : _pageButton(p, p == current),
              _arrow(
                Icons.chevron_right_rounded,
                'Next page',
                current < pages - 1 ? () => onPageChanged(current + 1) : null,
              ),
            ],
          );

          if (narrow) {
            return Row(
              children: [
                Expanded(child: summary),
                controls,
              ],
            );
          }

          return Row(children: [summary, const Spacer(), controls]);
        },
      ),
    );
  }

  /// Page numbers to show, with null for a "…" gap: 1 … 4 5 6 … 12.
  static List<int?> _visiblePages(int current, int pages) {
    if (pages <= 7) return List.generate(pages, (i) => i);

    final result = <int?>[0];
    final start = math.max(1, current - 1);
    final end = math.min(pages - 2, current + 1);

    if (start > 1) result.add(null);
    for (var i = start; i <= end; i++) {
      result.add(i);
    }
    if (end < pages - 2) result.add(null);
    result.add(pages - 1);
    return result;
  }

  Widget _arrow(IconData icon, String tooltip, VoidCallback? onTap) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      iconSize: 20,
      color: color,
      disabledColor: Colors.grey.shade300,
      onPressed: onTap,
      icon: Icon(icon),
    );
  }

  Widget _ellipsis() {
    return SizedBox(
      width: 24,
      child: Text(
        '…',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.grey.shade500),
      ),
    );
  }

  Widget _pageButton(int p, bool selected) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: selected ? color : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: selected ? null : () => onPageChanged(p),
          child: Container(
            constraints: const BoxConstraints(minWidth: 32),
            height: 32,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              '${p + 1}',
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? Colors.white : Colors.grey.shade800,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
