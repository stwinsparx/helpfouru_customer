import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/services/api_service.dart';
import '../l10n/app_localizations.dart';
import '../models/order.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/order_date_filter_sheet.dart';
import '../widgets/rating_sheet.dart';
import 'order_detail_screen.dart';
import 'shell.dart';
import 'tracking_screen.dart';

/// The order-list filter chips, in display order — the index of each is
/// what `OrdersScreen` tracks as its selected tab.
enum OrderFilter {
  all,
  upcoming,
  inProgress,
  completed,
  cancelled;

  /// Whether [order] belongs under this filter.
  bool matches(OrderSummary order) => switch (this) {
    OrderFilter.all => true,
    OrderFilter.upcoming => !order.isFinished,
    OrderFilter.inProgress => order.status == 'in_progress',
    OrderFilter.completed => order.status == 'completed',
    OrderFilter.cancelled => order.status == 'cancelled',
  };
}

/// Fetches and renders `GET /customer/orders`.
class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  /// Which filter the orders tab should show next time it's opened.
  ///
  /// `OrdersScreen` lives inside the shell's `IndexedStack`, so it's built
  /// once and kept alive — switching to its tab doesn't rebuild it with a
  /// new constructor argument. This notifier is how another tab (Home's
  /// "Track Order" quick action) asks the already-live instance to change
  /// its selected filter: the live state listens and re-selects, and a
  /// not-yet-built instance picks the pending value up in `initState`.
  static final pendingFilter = ValueNotifier<OrderFilter?>(null);

  /// Bumped to request a refetch from an already-live instance — e.g. after
  /// placing a new order, so the list picks it up immediately instead of
  /// showing whatever it last fetched (possibly before this order existed).
  /// A plain counter rather than a bool so two requests close together
  /// (unlikely, but not impossible) each still trigger their own listener
  /// call — a bool set twice to `true` wouldn't notify the second time.
  static final refreshRequested = ValueNotifier<int>(0);

  /// Switches the shell to the orders tab with [filter] pre-selected.
  static void openWithFilter(BuildContext context, OrderFilter filter) {
    pendingFilter.value = filter;
    AppShell.goToTab(context, 1);
  }

  /// Switches the shell to the orders tab and asks the already-live
  /// instance to refetch — e.g. from `OrderSuccessScreen`'s "View Order"
  /// after a new order was just placed.
  static void openAndRefresh(BuildContext context) {
    refreshRequested.value++;
    AppShell.goToTab(context, 1);
  }

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  final _apiService = ApiService();
  OrderFilter _filter = OrderFilter.all;
  bool _isLoading = true;
  List<OrderSummary> _orders = const [];

  OrderDateFilter _dateFilter = OrderDateFilter.any;
  DateTime? _dateFilterStart;
  DateTime? _dateFilterEnd;
  OrderSortOrder _sortOrder = OrderSortOrder.descending;

  @override
  void initState() {
    super.initState();
    _applyPendingFilter();
    OrdersScreen.pendingFilter.addListener(_applyPendingFilter);
    OrdersScreen.refreshRequested.addListener(_fetchOrders);
    _fetchOrders();
  }

  @override
  void dispose() {
    OrdersScreen.pendingFilter.removeListener(_applyPendingFilter);
    OrdersScreen.refreshRequested.removeListener(_fetchOrders);
    super.dispose();
  }

  /// Consumes [OrdersScreen.pendingFilter] if another tab set one, clearing
  /// it so returning to this tab later doesn't re-apply a stale selection
  /// over whatever the customer has since picked by hand.
  void _applyPendingFilter() {
    final pending = OrdersScreen.pendingFilter.value;
    if (pending == null) return;
    OrdersScreen.pendingFilter.value = null;
    if (!mounted) {
      _filter = pending;
      return;
    }
    setState(() => _filter = pending);
  }

  Future<void> _fetchOrders() async {
    setState(() => _isLoading = true);
    try {
      final response = await _apiService.get('/customer/orders');
      if (response.statusCode == 200 && response.data['is_success'] == true) {
        final page = OrdersPage.fromJson(
          response.data['data'] as Map<String, dynamic>,
        );
        setState(() => _orders = page.orders);
      }
    } catch (e) {
      debugPrint('Orders API error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Status chip and date filter are applied together — an order has to
  /// satisfy both to be listed — then the result is sorted by scheduled
  /// booking date. Undated orders sort after dated ones regardless of
  /// direction, rather than being treated as "earliest".
  List<OrderSummary> _filteredOrders() {
    final filtered = _orders
        .where(
          (o) =>
              _filter.matches(o) &&
              _dateFilter.matches(
                o.bookingDate,
                customStart: _dateFilterStart,
                customEnd: _dateFilterEnd,
              ),
        )
        .toList();
    filtered.sort((a, b) {
      final dateA = a.bookingDate;
      final dateB = b.bookingDate;
      if (dateA == null && dateB == null) return 0;
      if (dateA == null) return 1;
      if (dateB == null) return -1;
      return _sortOrder == OrderSortOrder.ascending
          ? dateA.compareTo(dateB)
          : dateB.compareTo(dateA);
    });
    return filtered;
  }

  Future<void> _openDateFilter() async {
    final result = await showOrderDateFilterSheet(
      context,
      current: _dateFilter,
      currentStart: _dateFilterStart,
      currentEnd: _dateFilterEnd,
      currentSortOrder: _sortOrder,
    );
    if (result == null || !mounted) return;
    setState(() {
      _dateFilter = result.filter;
      _dateFilterStart = result.customStart;
      _dateFilterEnd = result.customEnd;
      _sortOrder = result.sortOrder;
    });
  }

  void _openOrderDetail(int orderId) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: orderId)),
    );
  }

  void _rateOrder(OrderSummary order) {
    final providerId = order.providerId;
    if (providerId == null) return; // button is disabled in this case
    showRatingSheet(
      context,
      orderId: order.id,
      providerId: providerId,
      serviceName: order.displayService.isNotEmpty
          ? order.displayService
          : '#${order.orderNumber}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tabLabels = {
      OrderFilter.all: l10n.orderTabAll,
      OrderFilter.upcoming: l10n.orderTabUpcoming,
      OrderFilter.inProgress: l10n.orderTabInProgress,
      OrderFilter.completed: l10n.orderTabCompleted,
      OrderFilter.cancelled: l10n.orderTabCancelled,
    };
    final orders = _filteredOrders();

    return Scaffold(
      backgroundColor: AppColors.screenBg,
      floatingActionButton: Padding(
        // This screen's own Scaffold doesn't know about the shell's
        // floating bottom nav bar (~94px tall, drawn by a sibling
        // `Scaffold` higher up the tree with `extendBody: true`), so the
        // default FAB position sits right behind it. Lift the FAB just
        // clear of that bar instead.
        padding: const EdgeInsets.only(bottom: 20),
        child: FloatingActionButton(
          // Distinct from the shell's/My Bids' own FAB tags — see the
          // shell's heroTag doc for why this is required.
          heroTag: 'orders-filter-fab',
          backgroundColor: AppColors.blueDark,
          onPressed: _openDateFilter,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              const FaIcon(FontAwesomeIcons.filter, color: Colors.white),
              // A dot rather than a count: it only marks "a date filter is
              // on", which the sheet itself spells out.
              if (_dateFilter != OrderDateFilter.any)
                Positioned(
                  top: -3,
                  right: -5,
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: AppColors.star,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.green,
          onRefresh: _fetchOrders,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  l10n.myOrdersTitle,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.line),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final filter in OrderFilter.values)
                        _OrderTab(
                          label: tabLabels[filter]!,
                          selected: _filter == filter,
                          onTap: () => setState(() => _filter = filter),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (orders.isEmpty)
                EmptyStateCard(title: l10n.noOrdersFound)
              else
                ...orders.map(
                  (order) => _OrderCard(
                    order: order,
                    onTap: () => _openOrderDetail(order.id),
                    onRate: order.providerId == null
                        ? null
                        : () => _rateOrder(order),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    required this.onTap,
    required this.onRate,
  });

  final OrderSummary order;

  /// Opens the order detail screen — tapping anywhere on the card except
  /// the "Track Status"/"Rate Service" action, which has its own distinct
  /// tap target.
  final VoidCallback onTap;

  /// Opens the rating sheet — `null` disables the "Rate Service" button
  /// (shown but not tappable) when this order has no known provider id,
  /// since `POST /api/reviews` requires one.
  final VoidCallback? onRate;

  (Color, Color, FaIconData) _statusStyle() => switch (order.status) {
    'completed' => (
      const Color(0xFFE7F8F1),
      AppColors.success,
      FontAwesomeIcons.circleCheck,
    ),
    'cancelled' => (
      const Color(0xFFFDE9E9),
      AppColors.danger,
      FontAwesomeIcons.circleXmark,
    ),
    _ => (
      AppColors.mint,
      AppColors.greenDark,
      FontAwesomeIcons.clockRotateLeft,
    ),
  };

  String _initials() {
    final name = order.providerName?.trim();
    if (name == null || name.isEmpty) return '';
    final parts = name.split(RegExp(r'\s+'));
    final first = parts.first.isNotEmpty ? parts.first[0] : '';
    final last = parts.length > 1 && parts.last.isNotEmpty ? parts.last[0] : '';
    return (first + last).toLowerCase();
  }

  String _formatDateTime(DateTime dt) {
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
    // The API sends these as UTC, so the raw DateTime's fields are UTC
    // too — convert before reading day/hour, or the card shows a time
    // hours off from the customer's own clock.
    final local = dt.toLocal();
    final hour24 = local.hour;
    final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = hour24 < 12 ? 'AM' : 'PM';
    return '${local.day} ${months[local.month - 1]}, $hour12:$minute $period';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final (_, _, statusIcon) = _statusStyle();
    final title = order.serviceSubCategoryName?.isNotEmpty == true
        ? order.serviceSubCategoryName!
        : '#${order.orderNumber.isNotEmpty ? order.orderNumber : order.id}';
    final category = order.serviceCategoryName?.trim();
    final when = order.jobStartTime ?? order.assignedTime;
    final isAccepted =
        order.status == 'accepted' ||
        order.statusLabel.toLowerCase().contains('accept');
    final band = switch (order.status) {
      _ when isAccepted => const LinearGradient(
        colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
      ),
      'completed' => const LinearGradient(
        colors: [AppColors.success, AppColors.greenDark],
      ),
      'cancelled' => const LinearGradient(
        colors: [AppColors.danger, Color(0xFFB83A46)],
      ),
      _ => AppGradients.brand,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A143250),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Coloured band: status on the left, order number on the right.
              Container(
                decoration: BoxDecoration(gradient: band),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    FaIcon(statusIcon, size: 12, color: Colors.white),
                    const SizedBox(width: 6),
                    Text(
                      order.statusLabel.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: Colors.white,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '#${order.orderNumber.isNotEmpty ? order.orderNumber : order.id}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xE6FFFFFF),
                      ),
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Date tile: day and month of the job.
                        Container(
                          width: 54,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.iceBlue,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: when == null
                              ? const Center(
                                  child: FaIcon(
                                    FontAwesomeIcons.calendarDays,
                                    size: 18,
                                    color: AppColors.blue,
                                  ),
                                )
                              : Column(
                                  children: [
                                    Text(
                                      '${when.toLocal().day}',
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.ink,
                                      ),
                                    ),
                                    Text(
                                      _monthShort(when),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.blue,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (category != null && category.isNotEmpty) ...[
                                Text(
                                  category.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: AppColors.blue,
                                  ),
                                ),
                                const SizedBox(height: 3),
                              ],
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.ink,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                when != null
                                    ? _formatDateTime(when)
                                    : l10n.notStartedPlaceholder,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.muted,
                                ),
                              ),
                              if (_initials().isNotEmpty ||
                                  order.providerPhone != null) ...[
                                const SizedBox(height: 4),
                                GestureDetector(
                                  onTap: order.providerPhone == null
                                      ? null
                                      : () => launchPhoneDialer(
                                          context,
                                          order.providerPhone!,
                                        ),
                                  child: Text(
                                    [
                                      if (_initials().isNotEmpty)
                                        order.providerName!.trim(),
                                      if (order.providerPhone != null)
                                        order.providerPhone!,
                                    ].join('  ·  '),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.blue,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          order.displayPrice,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.success,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    // Rate chip on the left (completed orders only); details on the right.
                    Row(
                      children: [
                        if (!order.isFinished)
                          _CardLink(
                            label: l10n.trackOrderTitle,
                            onTap: () =>
                                showOrderTrackingSheet(context, order.id),
                            style: _CardAction.track,
                          ),
                        if (order.isCompleted && !order.isReview)
                          _CardLink(
                            label: l10n.rateServiceButton,
                            onTap: onRate,
                            style: _CardAction.rate,
                          ),
                        const Spacer(),
                        _CardLink(
                          label: l10n.viewDetails,
                          onTap: onTap,
                          style: _CardAction.details,
                        ),
                      ],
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

  String _monthShort(DateTime dt) {
    const months = [
      'JAN',
      'FEB',
      'MAR',
      'APR',
      'MAY',
      'JUN',
      'JUL',
      'AUG',
      'SEP',
      'OCT',
      'NOV',
      'DEC',
    ];
    return months[dt.toLocal().month - 1];
  }
}

enum _CardAction { details, rate, track }

/// Order card action as a tinted text link (no box), so it reads lighter
/// than the card header.
class _CardLink extends StatelessWidget {
  const _CardLink({required this.label, this.onTap, required this.style});

  final String label;
  final VoidCallback? onTap;
  final _CardAction style;

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    final (Color fg, FaIconData icon) = switch (style) {
      _CardAction.details => (AppColors.blueDark, FontAwesomeIcons.arrowRight),
      _CardAction.rate => (const Color(0xFFB7791F), FontAwesomeIcons.star),
      _CardAction.track => (AppColors.greenDark, FontAwesomeIcons.locationDot),
    };
    final color = disabled ? AppColors.muted : fg;

    final chip = style != _CardAction.details;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: chip ? 12 : 4,
          vertical: chip ? 7 : 6,
        ),
        decoration: chip
            ? BoxDecoration(
                color: disabled
                    ? AppColors.screenBg
                    : (style == _CardAction.track
                          ? AppColors.mint
                          : const Color(0xFFFFF4D6)),
                border: Border.all(
                  color: disabled
                      ? AppColors.line
                      : (style == _CardAction.track
                            ? AppColors.mintBorder
                            : const Color(0xFFF3D48A)),
                ),
                borderRadius: BorderRadius.circular(20),
              )
            : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FaIcon(icon, size: 11, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One segment of the orders status switcher: the selected one is a filled
/// green pill, the rest are plain text.
class _OrderTab extends StatelessWidget {
  const _OrderTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          gradient: selected ? AppGradients.primaryButton : null,
          borderRadius: BorderRadius.circular(10),
          boxShadow: selected
              ? const [
                  BoxShadow(
                    color: Color(0x2E0BA360),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? Colors.white : AppColors.muted,
          ),
        ),
      ),
    );
  }
}
