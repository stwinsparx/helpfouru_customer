import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../widgets/skeleton.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/services/api_service.dart';
import '../l10n/app_localizations.dart';
import '../models/order.dart';
import '../models/service_category.dart' show formatPrice;
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/rating_sheet.dart';
import '../widgets/report_issue_sheet.dart';
import 'add_more_services_screen.dart';
import 'edit_addons_screen.dart';
import 'tracking_screen.dart';

/// Fetches and renders `GET /customer/orders/:orderId` — the primary
/// order's full info and add-ons, plus every sub-order (additional services
/// added onto it after it was placed) with its own status/price/add-ons.
///
/// [orderId] must be a **primary** order's id — this is what both the order
/// list and this screen's own re-fetches (after adding a sub-order) already
/// pass; a sub-order never gets its own row anywhere in this app, so there's
/// no path that could reach this screen with a sub-order id instead.
class OrderDetailScreen extends StatefulWidget {
  const OrderDetailScreen({super.key, required this.orderId});

  final int orderId;

  /// The `orderId` of whichever `OrderDetailScreen` instance is currently
  /// topmost/alive, or `null` if none is — set/cleared by each instance's
  /// own `initState`/`dispose`. Lets `main.dart`'s order-update listener
  /// tell "this exact order's detail screen is open right now" apart from
  /// "some other order's detail screen is open" or "none is", so an
  /// order-status push only triggers this screen's own refetch when it's
  /// actually showing that order — otherwise the Orders list is refreshed
  /// instead (see `_handleOrderUpdate` in `main.dart`).
  static int? activeOrderId;

  /// Bumped to ask whichever `OrderDetailScreen` instance is currently
  /// alive for [refreshOrderId] to refetch — e.g. from `main.dart`'s
  /// order-update listener, once it's confirmed [activeOrderId] matches
  /// the order the push was about. A plain counter (not a bool) for the
  /// same reason `OrdersScreen.refreshRequested` is: two requests close
  /// together must each still notify.
  static final refreshRequested = ValueNotifier<int>(0);

  /// The order id [refreshRequested]'s last bump was for — read by the
  /// live instance's listener once notified, so it only refetches when
  /// the request was actually for *its* order (normally always true,
  /// since `main.dart` only bumps this after already checking
  /// [activeOrderId] itself, but checked again here rather than trusting
  /// that invariant silently).
  static int? refreshOrderId;

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  final _apiService = ApiService();
  bool _isLoading = true;
  OrderDetailResult? _result;

  /// The server's own `message` from a non-success response, or a short
  /// description of what went wrong (network error, unexpected payload
  /// shape) — shown in the empty state instead of a generic string so a
  /// failed load is actually diagnosable instead of just "couldn't load".
  String? _errorMessage;

  /// Whether the "rate this order" prompt has already been shown for this
  /// visit — it's offered once when the screen loads a completed, unreviewed
  /// order, not again after every pull-to-refresh.
  bool _hasPromptedForReview = false;

  @override
  void initState() {
    super.initState();
    OrderDetailScreen.activeOrderId = widget.orderId;
    OrderDetailScreen.refreshRequested.addListener(_onRefreshRequested);
    _fetchOrderDetail();
  }

  @override
  void dispose() {
    // Only clear if this instance is still the one on top — a detail
    // screen pushed on top of this one (e.g. opening another order from
    // somewhere) would otherwise have its own `initState` set this, and
    // this screen's later `dispose` (once popped back to) would wrongly
    // null it out from under that still-relevant value. In this app
    // nothing currently pushes a second `OrderDetailScreen` on top of a
    // first, but guarding costs nothing.
    if (OrderDetailScreen.activeOrderId == widget.orderId) {
      OrderDetailScreen.activeOrderId = null;
    }
    OrderDetailScreen.refreshRequested.removeListener(_onRefreshRequested);
    super.dispose();
  }

  void _onRefreshRequested() {
    if (OrderDetailScreen.refreshOrderId == widget.orderId) {
      _fetchOrderDetail();
    }
  }

  /// Offers the rating sheet when this order is finished but hasn't been
  /// reviewed yet, so a completed job doesn't quietly end without asking.
  /// Needs the provider id (the review endpoint requires one), so it stays
  /// silent when the order detail didn't come with a provider.
  void _maybePromptForReview() {
    if (_hasPromptedForReview) return;
    final result = _result;
    if (result == null) return;
    final provider = result.provider;
    if (!result.order.isCompleted ||
        result.order.isReview ||
        provider == null) {
      return;
    }
    _hasPromptedForReview = true;
    final order = result.order;
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          l10n.rateThisOrderTitle,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        content: Text(
          l10n.rateThisOrderBody,
          style: const TextStyle(fontSize: 13, color: AppColors.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.notNowLabel),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              showRatingSheet(
                context,
                orderId: order.id,
                providerId: provider.id,
                serviceName: order.displayService.isNotEmpty
                    ? order.displayService
                    : '#${order.orderNumber ?? order.id}',
              );
            },
            child: Text(l10n.rateServiceButton),
          ),
        ],
      ),
    );
  }

  Future<void> _fetchOrderDetail() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final response = await _apiService.get(
        '/customer/orders/${widget.orderId}',
      );
      final isSuccess =
          response.data is Map &&
          (response.data['is_success'] == true ||
              response.data['is_success'] == 1);
      if (response.statusCode == 200 && isSuccess) {
        setState(
          () => _result = OrderDetailResult.fromJson(
            response.data['data'] as Map<String, dynamic>,
          ),
        );
        // Deferred to post-frame: this builds a dialog off the freshly set
        // state, which shouldn't happen mid-setState.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _maybePromptForReview();
        });
      } else {
        final message = response.data is Map
            ? response.data['message'] as String?
            : null;
        debugPrint(
          'Order detail API error: status=${response.statusCode} '
          'body=${response.data}',
        );
        setState(() => _errorMessage = message);
      }
    } on DioException catch (e) {
      final message = e.response?.data is Map
          ? e.response?.data['message'] as String?
          : null;
      debugPrint(
        'Order detail API error: status=${e.response?.statusCode} '
        'body=${e.response?.data} type=${e.type}',
      );
      setState(() => _errorMessage = message);
    } catch (e, st) {
      debugPrint('Order detail API error: $e\n$st');
      setState(() => _errorMessage = null);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _addMoreServices() async {
    final result = _result;
    if (result == null) return;
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddMoreServicesScreen(
          orderId: widget.orderId,
          primaryBookingDate: result.order.bookingDate,
        ),
      ),
    );
    if (added == true) _fetchOrderDetail();
  }

  /// Opens the add-on editor for [order] — the primary order or one of its
  /// sub-orders, whichever this was called for. [order.id] is the specific
  /// order/sub-order id the new add-on selection is saved against;
  /// [order.serviceId] is what its add-on catalog is fetched from.
  Future<void> _editAddons(OrderDetailInfo order) async {
    final serviceId = order.serviceId;
    if (serviceId == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => EditAddonsScreen(
          orderId: order.id,
          serviceId: serviceId,
          serviceLabel: order.displayService,
          initialAddOnIds: order.addOns
              .map((a) => a.addOnId)
              .whereType<int>()
              .toSet(),
        ),
      ),
    );
    if (saved == true) _fetchOrderDetail();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    if (_isLoading) {
      return Scaffold(
        backgroundColor: AppColors.screenBg,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: MiniHeader(title: l10n.orderDetailTitle),
              ),
              const Expanded(child: Center(child: CircularProgressIndicator())),
            ],
          ),
        ),
      );
    }

    final result = _result;
    if (result == null) {
      return Scaffold(
        backgroundColor: AppColors.screenBg,
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              MiniHeader(title: l10n.orderDetailTitle),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Column(
                    children: [
                      Text(
                        _errorMessage ?? l10n.orderDetailUnavailable,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      GestureDetector(
                        onTap: _fetchOrderDetail,
                        child: Text(
                          l10n.retryLabel,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppColors.blue,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final order = result.order;
    final provider = result.provider;

    return Scaffold(
      backgroundColor: AppColors.screenBg,
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.green,
          onRefresh: _fetchOrderDetail,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              MiniHeader(title: l10n.orderDetailTitle),
              const SizedBox(height: 8),
              _OrderHero(
                order: order,
                orderNumberText: order.orderNumber != null
                    ? l10n.orderNumberPrefix(order.orderNumber!)
                    : null,
              ),
              if (!order.isFinished)
                _TrackOrderBanner(
                  statusLabel: order.statusLabel,
                  onTap: () => showOrderTrackingSheet(context, order.id),
                ),

              _OrderInfoCard(
                order: order,
                payableTotal: result.displayPayableTotal,
                onEditAddons: order.serviceId != null && !order.isFinished
                    ? () => _editAddons(order)
                    : null,
              ),

              if (provider != null)
                _ProviderCard(provider: provider, isLocked: order.isFinished),

              if (result.beforeWorkPhotos.isNotEmpty ||
                  result.afterWorkPhotos.isNotEmpty)
                _WorkPhotosCard(
                  beforePhotos: result.beforeWorkPhotos,
                  afterPhotos: result.afterWorkPhotos,
                ),

              _PriceSummaryCard(
                order: order,
                subOrders: result.subOrders,
                platformFeeTotal: result.platformFeeTotal,
                taxesAndFeesTotal: result.taxesAndFeesTotal,
                displayTaxesAndFees: result.displayTaxesAndFees,
                displayPayableTotal: result.displayPayableTotal,
                onEditSubOrderAddons: (subOrder) => _editAddons(subOrder),
              ),

              if (result.issueReports.isNotEmpty) ...[
                _IssueReportsCard(reports: result.issueReports),
                const SizedBox(height: 6),
              ],

              if (result.canAddMoreServices) ...[
                const SizedBox(height: 6),
                SecondaryButton(
                  label: l10n.addMoreServices,
                  onTap: _addMoreServices,
                ),
              ],
              const SizedBox(height: 6),
              SecondaryButton(
                label: l10n.reportIssueAction,
                onTap: () => showReportIssueSheet(
                  context,
                  orderId: order.id,
                  orderLabel: order.displayService.isNotEmpty
                      ? order.displayService
                      : '#${order.orderNumber ?? order.id}',
                ),
              ),
              if (order.isCompleted && result.provider != null) ...[
                const SizedBox(height: 6),
                order.isReview
                    ? SecondaryButton(label: l10n.reviewDoneLabel, onTap: null)
                    : SecondaryButton(
                        label: l10n.rateServiceButton,
                        onTap: () => showRatingSheet(
                          context,
                          orderId: order.id,
                          providerId: result.provider!.id,
                          serviceName: order.displayService.isNotEmpty
                              ? order.displayService
                              : '#${order.orderNumber ?? order.id}',
                        ),
                      ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Gradient hero at the top: service name, order number, status and total.
class _OrderHero extends StatelessWidget {
  const _OrderHero({required this.order, required this.orderNumberText});

  final OrderDetailInfo order;
  final String? orderNumberText;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        gradient: AppGradients.brand,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x2A143250),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.displayService,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        height: 1.2,
                      ),
                    ),
                    if (orderNumberText != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        orderNumberText!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xCCFFFFFF),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  order.statusLabel,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: AppColors.greenDark,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Full-width "Track order" call to action under the hero: a bright green
/// gradient bar with a sweeping sheen, opening live tracking as a sheet.
class _TrackOrderBanner extends StatelessWidget {
  const _TrackOrderBanner({required this.onTap, required this.statusLabel});

  final VoidCallback onTap;
  final String statusLabel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: ShineSweep(
        borderRadius: 16,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: AppGradients.primaryButton,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Color(0x3300A35A),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 15,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const FaIcon(
                        FontAwesomeIcons.locationArrow,
                        size: 15,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.trackOrderTitle,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                          if (statusLabel.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              statusLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xDDFFFFFF),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: const FaIcon(
                        FontAwesomeIcons.arrowRight,
                        size: 12,
                        color: AppColors.greenDark,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The primary order's own info (status, date/slot, price) and its add-ons,
/// merged into a single card. Additional services (sub-orders) no longer
/// get their own cards on this screen — see [_PriceSummaryCard], which
/// folds them into a collapsible row inside the bill instead.
class _OrderInfoCard extends StatelessWidget {
  const _OrderInfoCard({
    required this.order,
    required this.payableTotal,
    this.onEditAddons,
  });

  final OrderDetailInfo order;

  /// Grand total including platform fee and GST, same as the payment screen.
  final String payableTotal;

  /// Opens the add-on editor for the primary order — `null` when its
  /// `service_id` isn't known, or the order has already reached a terminal
  /// state (completed/cancelled), in which case no "Edit" action is shown.
  final VoidCallback? onEditAddons;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AppCard(
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  order.orderNumber != null
                      ? l10n.orderNumberPrefix(order.orderNumber!)
                      : '',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.mint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  payableTotal,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: AppColors.greenDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (order.bookingDate != null)
            _InfoRow(label: l10n.bookingDateLabel, value: order.bookingDate!),
          if (order.bookingSlot != null)
            _InfoRow(label: l10n.bookingSlotLabel, value: order.bookingSlot!),
          _InfoRow(
            label: l10n.servicePriceLabel,
            value: order.displayServicePrice,
          ),
          const SizedBox(height: 8),
          const Divider(height: 1, color: Color(0xFFEEF2F5)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                l10n.orderAddonsLabel,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.muted,
                ),
              ),
              if (onEditAddons != null)
                GestureDetector(
                  onTap: onEditAddons,
                  child: Text(
                    l10n.editAddonsAction,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.blue,
                    ),
                  ),
                ),
            ],
          ),
          if (order.addOns.isNotEmpty) ...[
            const SizedBox(height: 4),
            for (final addOn in order.addOns)
              _AddOnLineRow(addOn: addOn, isLast: addOn == order.addOns.last),
          ],
        ],
      ),
    );
  }
}

/// The "Price Summary" bill card — service + sub-order line items, platform
/// fee, GST breakdown and the grand total. Additional services collapse
/// into a single tappable "Additional Services (N)" row (default collapsed)
/// instead of full always-expanded cards above the bill, so the bill reads
/// as one place for "what am I being charged" while the per-service detail
/// stays available on demand.
class _PriceSummaryCard extends StatefulWidget {
  const _PriceSummaryCard({
    required this.order,
    required this.subOrders,
    required this.platformFeeTotal,
    required this.taxesAndFeesTotal,
    required this.displayTaxesAndFees,
    required this.displayPayableTotal,
    required this.onEditSubOrderAddons,
  });

  final OrderDetailInfo order;
  final List<OrderDetailInfo> subOrders;
  final int platformFeeTotal;
  final int taxesAndFeesTotal;
  final String displayTaxesAndFees;
  final String displayPayableTotal;
  final void Function(OrderDetailInfo subOrder) onEditSubOrderAddons;

  @override
  State<_PriceSummaryCard> createState() => _PriceSummaryCardState();
}

class _PriceSummaryCardState extends State<_PriceSummaryCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final hasSubOrders = widget.subOrders.isNotEmpty;

    return AppCard(
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              l10n.priceSummaryTitle,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppColors.muted,
              ),
            ),
          ),
          const SizedBox(height: 6),
          DetailRow(
            label: widget.order.displayService,
            value: widget.order.displayPrice,
          ),
          if (hasSubOrders)
            GestureDetector(
              onTap: () => setState(() => _expanded = !_expanded),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Color(0xFFEEF2F5))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Text(
                          l10n.additionalServicesTitle,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.mint,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${widget.subOrders.length}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.greenDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Text(
                          formatPrice(
                            widget.subOrders
                                .fold<int>(
                                  0,
                                  (sum, s) =>
                                      sum +
                                      (num.tryParse(s.totalPrice ?? '') ?? 0)
                                          .round(),
                                )
                                .toString(),
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(width: 6),
                        AnimatedRotation(
                          turns: _expanded ? 0.5 : 0,
                          duration: const Duration(milliseconds: 180),
                          child: const Icon(
                            Icons.keyboard_arrow_down,
                            size: 18,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (hasSubOrders)
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 180),
              crossFadeState: _expanded
                  ? CrossFadeState.showFirst
                  : CrossFadeState.showSecond,
              firstChild: Column(
                children: [
                  for (final subOrder in widget.subOrders)
                    _SubOrderSummaryRow(
                      subOrder: subOrder,
                      onEditAddons:
                          subOrder.serviceId != null && !subOrder.isFinished
                          ? () => widget.onEditSubOrderAddons(subOrder)
                          : null,
                    ),
                ],
              ),
              secondChild: const SizedBox(width: double.infinity),
            ),
          // Platform fee is charged on every order, so this is shown
          // whenever the order carries a `platform_fee` value at all —
          // not only when it happens to be non-zero — so it's never
          // silently missing from the bill.
          if (widget.taxesAndFeesTotal > 0)
            DetailRow(
              label: l10n.taxesAndFeesLabel,
              value: widget.displayTaxesAndFees,
            ),
          TotalRow(
            label: hasSubOrders ? l10n.grandTotalLabel : l10n.totalLabel,
            value: widget.displayPayableTotal,
          ),
        ],
      ),
    );
  }
}

/// One sub-order's row inside the expanded "Additional Services" accordion
/// — name, status, slot and price, plus its own add-ons and an "Edit
/// Add-ons" action, same info [_SubOrderCard] showed as a full card, just
/// nested inside the bill instead of occupying its own card above it.
class _SubOrderSummaryRow extends StatelessWidget {
  const _SubOrderSummaryRow({required this.subOrder, this.onEditAddons});

  final OrderDetailInfo subOrder;
  final VoidCallback? onEditAddons;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  subOrder.displayService,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _StatusPill(status: subOrder.status, label: subOrder.statusLabel),
            ],
          ),
          const SizedBox(height: 6),
          if (subOrder.bookingSlot != null)
            _InfoRow(
              label: l10n.bookingSlotLabel,
              value: subOrder.bookingSlot!,
            ),
          _InfoRow(
            label: l10n.servicePriceLabel,
            value: subOrder.displayServicePrice,
          ),
          _InfoRow(
            label: l10n.orderTotalLabel,
            value: subOrder.displayPrice,
            emphasise: true,
          ),
          if (subOrder.addOns.isNotEmpty) ...[
            const SizedBox(height: 4),
            const Divider(height: 1, color: Color(0xFFEEF2F5)),
            for (final addOn in subOrder.addOns)
              _AddOnLineRow(
                addOn: addOn,
                isLast: addOn == subOrder.addOns.last,
              ),
          ],
          if (onEditAddons != null) ...[
            const SizedBox(height: 4),
            GestureDetector(
              onTap: onEditAddons,
              child: Text(
                l10n.editAddonsAction,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.blue,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({required this.provider, this.isLocked = false});

  final OrderDetailProvider provider;

  /// Once the order has reached a terminal state (completed *or*
  /// cancelled) there's no reason to keep contacting the provider
  /// directly — the phone number is blurred and the "Call" action
  /// disabled rather than removed outright, so it's still clear a number
  /// was on file without it being usable/readable afterward.
  final bool isLocked;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AppCard(
      radius: 14,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: AppGradients.providerAvatar,
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child:
                provider.profileImage != null &&
                    provider.profileImage!.isNotEmpty
                ? CachedNetworkImage(
                    fadeInDuration: Duration.zero,
                    placeholder: (context, url) => const SkeletonBox(),
                    imageUrl: provider.profileImage!,
                    width: 42,
                    height: 42,
                    fit: BoxFit.cover,
                    errorWidget: (context, url, error) => const FaIcon(
                      FontAwesomeIcons.userGear,
                      size: 16,
                      color: AppColors.blueDark,
                    ),
                  )
                : const FaIcon(
                    FontAwesomeIcons.userGear,
                    size: 16,
                    color: AppColors.blueDark,
                  ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.orderProviderLabel,
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
                const SizedBox(height: 2),
                Text(
                  provider.name,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          if (provider.phone != null && provider.phone!.isNotEmpty)
            GestureDetector(
              onTap: isLocked
                  ? null
                  : () => launchPhoneDialer(context, provider.phone!),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: isLocked
                      ? const Color(0xFFEDF1F4)
                      : const Color(0xFFE6F7EF),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    FaIcon(
                      isLocked ? FontAwesomeIcons.lock : FontAwesomeIcons.phone,
                      size: 12,
                      color: isLocked ? AppColors.muted : AppColors.greenDark,
                    ),
                    const SizedBox(width: 5),
                    if (isLocked)
                      ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
                        child: Text(
                          l10n.call,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppColors.muted,
                          ),
                        ),
                      )
                    else
                      Text(
                        l10n.call,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.greenDark,
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Before/after proof-of-work photos the provider uploaded, as two labeled
/// horizontal strips — reuses the same thumbnail-strip-into-full-screen-
/// viewer pattern as `BidDetailScreen`'s image gallery for visual
/// consistency.
class _WorkPhotosCard extends StatelessWidget {
  const _WorkPhotosCard({
    required this.beforePhotos,
    required this.afterPhotos,
  });

  final List<WorkPhoto> beforePhotos;
  final List<WorkPhoto> afterPhotos;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AppCard(
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.workPhotosTitle,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          ),
          if (beforePhotos.isNotEmpty) ...[
            const SizedBox(height: 10),
            _WorkPhotoStrip(label: l10n.beforeWorkLabel, photos: beforePhotos),
          ],
          if (afterPhotos.isNotEmpty) ...[
            const SizedBox(height: 10),
            _WorkPhotoStrip(label: l10n.afterWorkLabel, photos: afterPhotos),
          ],
        ],
      ),
    );
  }
}

class _WorkPhotoStrip extends StatelessWidget {
  const _WorkPhotoStrip({required this.label, required this.photos});

  final String label;
  final List<WorkPhoto> photos;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: AppColors.muted,
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 110,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: photos.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) => GestureDetector(
              onTap: () =>
                  showImagePreview(context, imageUrl: photos[i].photoUrl),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CachedNetworkImage(
                  fadeInDuration: Duration.zero,
                  placeholder: (context, url) => const SkeletonBox(),
                  imageUrl: photos[i].photoUrl,
                  width: 150,
                  height: 110,
                  fit: BoxFit.cover,
                  errorWidget: (context, url, error) => Container(
                    width: 150,
                    height: 110,
                    color: const Color(0xFFEDF1F5),
                    child: const Icon(
                      Icons.broken_image_outlined,
                      color: AppColors.muted,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shows every issue already reported on this order ([order.issue_reports]),
/// above the "Report an Issue" button that files a new one — same card
/// style as `_IssueCard` on the standalone "My Reported Issues" screen, just
/// scoped to this one order's embedded list instead of a separate fetch.
class _IssueReportsCard extends StatelessWidget {
  const _IssueReportsCard({required this.reports});

  final List<OrderIssueReport> reports;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AppCard(
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.reportedIssuesTitle,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          ),
          for (final report in reports) ...[
            const SizedBox(height: 10),
            _IssueReportRow(report: report),
          ],
        ],
      ),
    );
  }
}

class _IssueReportRow extends StatelessWidget {
  const _IssueReportRow({required this.report});

  final OrderIssueReport report;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final (bg, fg, label) = report.isResolved
        ? (const Color(0xFFE7F8F1), AppColors.success, l10n.issueStatusResolved)
        : (AppColors.mint, AppColors.greenDark, l10n.issueStatusOpen);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  report.reportedByProvider
                      ? l10n.issueReportedByProvider
                      : l10n.issueReportedByYou,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Pill(label: label, background: bg, foreground: fg, fontSize: 9.5),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            report.message,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.ink,
              height: 1.4,
            ),
          ),
          if (report.resolutionNote != null &&
              report.resolutionNote!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF4F7FA),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FaIcon(
                    FontAwesomeIcons.circleCheck,
                    size: 12,
                    color: AppColors.success,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      report.resolutionNote!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (report.creationDt != null) ...[
            const SizedBox(height: 8),
            Text(
              _formatIssueReportDate(report.creationDt),
              style: const TextStyle(fontSize: 11, color: AppColors.muted),
            ),
          ],
        ],
      ),
    );
  }
}

String _formatIssueReportDate(DateTime? dt) {
  if (dt == null) return '';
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
  final local = dt.toLocal();
  return '${local.day} ${months[local.month - 1]} ${local.year}';
}

class _AddOnLineRow extends StatelessWidget {
  const _AddOnLineRow({required this.addOn, required this.isLast});

  final OrderAddOnLine addOn;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : const Border(bottom: BorderSide(color: Color(0xFFEDF1F4))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              addOn.quantity != null && addOn.quantity! > 1
                  ? '${addOn.itemName} × ${addOn.quantity}'
                  : addOn.itemName,
              style: const TextStyle(fontSize: 12.5, color: AppColors.ink),
            ),
          ),
          Text(
            addOn.displayPrice,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.emphasise = false,
  });

  final String label;
  final String value;
  final bool emphasise;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          if (emphasise)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.mint,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: AppColors.greenDark,
                ),
              ),
            )
          else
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

/// Status badge — every sub-order carries its own status, independent from
/// the primary order's, so this is always driven by whichever
/// [OrderDetailInfo] (primary or sub-order) it's given.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status, required this.label});

  final String status;
  final String label;

  (Color, Color) _statusColors() => switch (status) {
    'completed' => (const Color(0xFFE7F8F1), AppColors.success),
    'cancelled' => (const Color(0xFFFDE9E9), AppColors.danger),
    _ => (AppColors.mint, AppColors.greenDark),
  };

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _statusColors();
    return Pill(label: label, background: bg, foreground: fg, fontSize: 9.5);
  }
}
