import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// The date ranges the orders list can be narrowed to, relative to today.
enum OrderDateFilter {
  any,
  today,
  last7Days,
  last30Days,
  custom;

  /// Whether [date] falls inside this range. A `null` [date] (an order the
  /// API didn't send a booking date for) only matches [any], so a date
  /// filter never silently includes undated orders.
  ///
  /// [customStart]/[customEnd] are only consulted for [custom], and are
  /// compared inclusively on both ends by day, not by timestamp.
  bool matches(DateTime? date, {DateTime? customStart, DateTime? customEnd}) {
    if (this == OrderDateFilter.any) return true;
    if (date == null) return false;
    // The API sends these as UTC, so the date has to be moved into the
    // customer's own zone before being reduced to a day — otherwise an
    // order booked late evening locally counts as the previous day and
    // "Today" drops it.
    final local = date.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return switch (this) {
      OrderDateFilter.any => true,
      OrderDateFilter.today => day == today,
      // Inclusive of today, so "last 7 days" spans today plus the 6 before.
      OrderDateFilter.last7Days =>
        !day.isBefore(today.subtract(const Duration(days: 6))) &&
            !day.isAfter(today),
      OrderDateFilter.last30Days =>
        !day.isBefore(today.subtract(const Duration(days: 29))) &&
            !day.isAfter(today),
      OrderDateFilter.custom => () {
        if (customStart == null || customEnd == null) return true;
        final start = DateTime(
          customStart.year,
          customStart.month,
          customStart.day,
        );
        final end = DateTime(customEnd.year, customEnd.month, customEnd.day);
        return !day.isBefore(start) && !day.isAfter(end);
      }(),
    };
  }
}

/// Sort order applied to the (already date-filtered) orders list, by their
/// scheduled booking date.
enum OrderSortOrder { ascending, descending }

/// The result of [showOrderDateFilterSheet] — which range was picked, plus
/// the explicit bounds when that range is [OrderDateFilter.custom], and the
/// chosen sort order.
class OrderDateFilterResult {
  const OrderDateFilterResult({
    required this.filter,
    this.customStart,
    this.customEnd,
    this.sortOrder = OrderSortOrder.descending,
  });

  final OrderDateFilter filter;
  final DateTime? customStart;
  final DateTime? customEnd;
  final OrderSortOrder sortOrder;
}

/// Bottom sheet for filtering the orders list by order date. Returns `null`
/// if dismissed without applying, which callers treat as "leave the current
/// filter alone" rather than as clearing it.
Future<OrderDateFilterResult?> showOrderDateFilterSheet(
  BuildContext context, {
  required OrderDateFilter current,
  DateTime? currentStart,
  DateTime? currentEnd,
  OrderSortOrder currentSortOrder = OrderSortOrder.descending,
}) {
  return showModalBottomSheet<OrderDateFilterResult?>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0xCC12243B),
    builder: (context) => _OrderDateFilterSheet(
      current: current,
      currentStart: currentStart,
      currentEnd: currentEnd,
      currentSortOrder: currentSortOrder,
    ),
  );
}

class _OrderDateFilterSheet extends StatefulWidget {
  const _OrderDateFilterSheet({
    required this.current,
    this.currentStart,
    this.currentEnd,
    this.currentSortOrder = OrderSortOrder.descending,
  });

  final OrderDateFilter current;
  final DateTime? currentStart;
  final DateTime? currentEnd;
  final OrderSortOrder currentSortOrder;

  @override
  State<_OrderDateFilterSheet> createState() => _OrderDateFilterSheetState();
}

class _OrderDateFilterSheetState extends State<_OrderDateFilterSheet> {
  late OrderDateFilter _selected = widget.current;
  late OrderSortOrder _sortOrder = widget.currentSortOrder;
  DateTime? _start;
  DateTime? _end;

  @override
  void initState() {
    super.initState();
    _start = widget.currentStart;
    _end = widget.currentEnd;
  }

  String _label(AppLocalizations l10n, OrderDateFilter filter) =>
      switch (filter) {
        OrderDateFilter.any => l10n.dateFilterAnyTime,
        OrderDateFilter.today => l10n.dateFilterToday,
        OrderDateFilter.last7Days => l10n.dateFilterLast7Days,
        OrderDateFilter.last30Days => l10n.dateFilterLast30Days,
        OrderDateFilter.custom => l10n.dateFilterCustomRange,
      };

  String _formatDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _start != null && _end != null
          ? DateTimeRange(start: _start!, end: _end!)
          : null,
    );
    if (picked == null) return;
    setState(() {
      _selected = OrderDateFilter.custom;
      _start = picked.start;
      _end = picked.end;
    });
  }

  void _apply() {
    Navigator.of(context).pop(
      OrderDateFilterResult(
        filter: _selected,
        customStart: _selected == OrderDateFilter.custom ? _start : null,
        customEnd: _selected == OrderDateFilter.custom ? _end : null,
        sortOrder: _sortOrder,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Applying a custom range with no dates chosen would silently behave
    // like "Any time", so the action waits for a real range.
    final canApply =
        _selected != OrderDateFilter.custom || (_start != null && _end != null);

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.only(top: 60),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8EF),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.filterByOrderDateTitle,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 14),
                    for (final filter in OrderDateFilter.values)
                      _DateFilterRow(
                        label: _label(l10n, filter),
                        value:
                            filter == OrderDateFilter.custom &&
                                _start != null &&
                                _end != null
                            ? '${_formatDate(_start!)} – ${_formatDate(_end!)}'
                            : null,
                        selected: _selected == filter,
                        onTap: () {
                          if (filter == OrderDateFilter.custom) {
                            _pickRange();
                            return;
                          }
                          setState(() => _selected = filter);
                        },
                      ),
                    const SizedBox(height: 10),
                    Text(
                      l10n.sortByScheduledDateTitle,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _DateFilterRow(
                      label: l10n.sortAscendingLabel,
                      value: null,
                      selected: _sortOrder == OrderSortOrder.ascending,
                      onTap: () =>
                          setState(() => _sortOrder = OrderSortOrder.ascending),
                    ),
                    _DateFilterRow(
                      label: l10n.sortDescendingLabel,
                      value: null,
                      selected: _sortOrder == OrderSortOrder.descending,
                      onTap: () => setState(
                        () => _sortOrder = OrderSortOrder.descending,
                      ),
                    ),
                    const SizedBox(height: 8),
                    PrimaryButton(
                      label: l10n.applyFilterLabel,
                      onTap: canApply ? _apply : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DateFilterRow extends StatelessWidget {
  const _DateFilterRow({
    required this.label,
    required this.value,
    required this.selected,
    required this.onTap,
  });

  final String label;

  /// An optional secondary line under [label] — used by the custom range
  /// option to show the dates actually chosen.
  final String? value;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
          decoration: BoxDecoration(
            color: selected ? AppColors.mint : Colors.white,
            border: Border.all(
              color: selected ? AppColors.mintBorder : AppColors.line,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: selected ? AppColors.greenDark : AppColors.ink,
                      ),
                    ),
                    if (value != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        value!,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (selected)
                const Icon(
                  Icons.check_circle_rounded,
                  size: 19,
                  color: AppColors.greenDark,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
