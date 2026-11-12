import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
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
  /// satisfy both to be listed.
  List<OrderSummary> _filteredOrders() => _orders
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

  Future<void> _openDateFilter() async {
    final result = await showOrderDateFilterSheet(
      context,
      current: _dateFilter,
      currentStart: _dateFilterStart,
      currentEnd: _dateFilterEnd,
    );
    if (result == null || !mounted) return;
    setState(() {
      _dateFilter = result.filter;
      _dateFilterStart = result.customStart;
      _dateFilterEnd = result.customEnd;
    });
  }

  void _trackOrder(int orderId) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => TrackingScreen(orderId: orderId)));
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
      floatingActionButton: FloatingActionButton(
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
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.green,
          onRefresh: _fetchOrders,
          child: ListView(
            // Extra bottom padding so the filter FAB doesn't sit on top of
            // the last order card's actions.
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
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
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final filter in OrderFilter.values)
                      FilterChipButton(
                        label: tabLabels[filter]!,
                        selected: _filter == filter,
                        onTap: () => setState(() => _filter = filter),
                      ),
                  ],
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
                    onTrack: () => _trackOrder(order.id),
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
    required this.onTrack,
    required this.onTap,
    required this.onRate,
  });

  final OrderSummary order;
  final VoidCallback onTrack;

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

  /// Local SVG fallback matching the category name — same lookup Home's
  /// Explore Services grid uses — shown when the API doesn't send a
  /// `service_category_image` for this order, or that image fails to load.
  Widget _categoryFallbackIcon() {
    final name = order.serviceCategoryName ?? order.serviceSubCategoryName;
    return SizedBox(
      width: 18,
      height: 18,
      child: SvgPicture.asset(
        localCategoryIconFor(name ?? ''),
        fit: BoxFit.contain,
      ),
    );
  }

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
    final (statusBg, statusFg, statusIcon) = _statusStyle();

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: AppColors.line),
            borderRadius: BorderRadius.circular(16),
            // Matches the Explore Services category tiles' lifted look on
            // Home.
            boxShadow: const [
              BoxShadow(
                color: Color(0x0A143250),
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Pill(
                    label: order.statusLabel,
                    background: statusBg,
                    foreground: statusFg,
                    fontSize: 9.5,
                    icon: statusIcon,
                  ),
                  const Spacer(),
                  Text(
                    order.displayPrice,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.success,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: AppColors.mint,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: order.orderImage?.isNotEmpty == true
                        ? CachedNetworkImage(
                            imageUrl: order.orderImage!,
                            width: 34,
                            height: 34,
                            fit: BoxFit.cover,
                            errorWidget: (context, url, error) =>
                                _categoryFallbackIcon(),
                          )
                        : _categoryFallbackIcon(),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          order.serviceSubCategoryName?.isNotEmpty == true
                              ? order.serviceSubCategoryName!
                              : (order.serviceCategoryName ??
                                    '#${order.orderNumber}'),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink,
                          ),
                        ),
                        if (order.serviceCategoryName != null &&
                            order.serviceCategoryName !=
                                order.serviceSubCategoryName) ...[
                          const SizedBox(height: 2),
                          Text(
                            order.serviceCategoryName!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (order.providerName != null ||
                  order.providerPhone != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    const FaIcon(
                      FontAwesomeIcons.user,
                      size: 11,
                      color: AppColors.muted,
                    ),
                    if (_initials().isNotEmpty) ...[
                      const SizedBox(width: 5),
                      Text(
                        _initials(),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                    if (order.providerPhone != null) ...[
                      const SizedBox(width: 6),
                      const Text(
                        '•',
                        style: TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () =>
                            launchPhoneDialer(context, order.providerPhone!),
                        child: Row(
                          children: [
                            const FaIcon(
                              FontAwesomeIcons.phone,
                              size: 11,
                              color: AppColors.muted,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              order.providerPhone!,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ],
              const SizedBox(height: 11),
              Row(
                children: [
                  Expanded(
                    child: _InfoChip(
                      icon: FontAwesomeIcons.circlePlay,
                      label: l10n.startedAtLabel,
                      value: order.jobStartTime != null
                          ? _formatDateTime(order.jobStartTime!)
                          : l10n.notStartedPlaceholder,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _InfoChip(
                      icon: FontAwesomeIcons.clipboard,
                      label: l10n.assignedAtLabel,
                      value: order.assignedTime != null
                          ? _formatDateTime(order.assignedTime!)
                          : l10n.notStartedPlaceholder,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              if (order.isCompleted)
                Row(
                  children: [
                    Expanded(
                      child: SecondaryButton(
                        label: l10n.viewDetails,
                        onTap: onTap,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: order.isReview
                          ? SecondaryButton(
                              label: l10n.reviewDoneLabel,
                              onTap: null,
                            )
                          : SecondaryButton(
                              label: l10n.rateServiceButton,
                              onTap: onRate,
                            ),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: SecondaryButton(
                        label: l10n.viewDetails,
                        onTap: onTap,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: PrimaryButton(
                        label: l10n.trackStatus,
                        onTap: onTrack,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({
    required this.icon,
    required this.label,
    required this.value,
  });

  final FaIconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.screenBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              FaIcon(icon, size: 10, color: AppColors.muted),
              const SizedBox(width: 5),
              Text(
                label.toUpperCase(),
                style: const TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.muted,
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}
