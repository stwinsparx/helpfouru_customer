import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/services/api_service.dart';
import '../l10n/app_localizations.dart';
import '../models/order.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Opens order tracking as a tall draggable bottom sheet over whatever
/// screen is currently shown (in practice always [OrderDetailScreen]),
/// instead of pushing a separate full page — the tracking timeline and the
/// order's own details are the same underlying order, so they read as one
/// screen with an overlay rather than two hops in the nav stack.
Future<void> showOrderTrackingSheet(BuildContext context, int orderId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) =>
          _TrackingSheet(orderId: orderId, scrollController: scrollController),
    ),
  );
}

class _TrackingSheet extends StatefulWidget {
  const _TrackingSheet({required this.orderId, required this.scrollController});

  final int orderId;
  final ScrollController scrollController;

  @override
  State<_TrackingSheet> createState() => _TrackingSheetState();
}

class _TrackingSheetState extends State<_TrackingSheet> {
  final _apiService = ApiService();
  bool _isLoading = true;
  OrderTrackingResult? _result;

  @override
  void initState() {
    super.initState();
    _fetchTracking();
  }

  Future<void> _fetchTracking() async {
    try {
      final response = await _apiService.get(
        '/customer/orders/${widget.orderId}/track',
      );
      if (response.statusCode == 200 && response.data['is_success'] == true) {
        setState(
          () => _result = OrderTrackingResult.fromJson(
            response.data['data'] as Map<String, dynamic>,
          ),
        );
      }
    } catch (e) {
      debugPrint('Order tracking API error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  static FaIconData _stepIcon(TrackingStep step) =>
      step.completed && !step.current
      ? FontAwesomeIcons.check
      : FontAwesomeIcons.circle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.screenBg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFDCE3E8),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.trackOrderTitle,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const FaIcon(
                    FontAwesomeIcons.xmark,
                    size: 16,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _buildBody(context, l10n)),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, AppLocalizations l10n) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final result = _result;
    if (result == null) {
      return ListView(
        controller: widget.scrollController,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: Text(
                l10n.orderTrackingUnavailable,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppColors.muted),
              ),
            ),
          ),
        ],
      );
    }

    final order = result.order;
    final provider = result.provider;

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        AppCard(
          radius: 14,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '#${order.orderNumber}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      order.displayService,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Pill(label: order.statusLabel, fontSize: 9.5),
            ],
          ),
        ),

        if (provider != null) ...[
          const SizedBox(height: 10),
          AppCard(
            radius: 14,
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: AppGradients.providerAvatar,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child:
                      provider.profileImage != null &&
                          provider.profileImage!.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: provider.profileImage!,
                          width: 36,
                          height: 36,
                          fit: BoxFit.cover,
                          errorWidget: (context, url, error) => const FaIcon(
                            FontAwesomeIcons.userGear,
                            size: 14,
                            color: AppColors.blueDark,
                          ),
                        )
                      : const FaIcon(
                          FontAwesomeIcons.userGear,
                          size: 14,
                          color: AppColors.blueDark,
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        provider.name,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        order.statusLabel,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (provider.phone != null && provider.phone!.isNotEmpty)
                  GestureDetector(
                    onTap: () => launchPhoneDialer(context, provider.phone!),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE6F7EF),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const FaIcon(
                        FontAwesomeIcons.phone,
                        size: 12,
                        color: AppColors.greenDark,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 14),
        AppCard(
          radius: 14,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: List.generate(result.timeline.length, (i) {
              final step = result.timeline[i];
              return _TimelineStep(
                title: step.label,
                subtitle: step.timestamp != null
                    ? _formatTimestamp(step.timestamp!)
                    : (step.current ? l10n.inProgressLabel : l10n.pendingLabel),
                kind: step.completed && !step.current
                    ? 0
                    : (step.current ? 1 : 2),
                icon: _stepIcon(step),
                isLast: i == result.timeline.length - 1,
              );
            }),
          ),
        ),
      ],
    );
  }

  static String _formatTimestamp(DateTime dt) {
    final local = dt.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $period';
  }
}

class _TimelineStep extends StatelessWidget {
  const _TimelineStep({
    required this.title,
    required this.subtitle,
    required this.kind,
    required this.icon,
    required this.isLast,
  });

  final String title;
  final String subtitle;
  final int kind; // 0 done, 1 current, 2 pending
  final FaIconData icon;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final active = kind != 2;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: active ? AppColors.mint : const Color(0xFFDCE5EC),
                  shape: BoxShape.circle,
                ),
                child: FaIcon(
                  icon,
                  size: kind == 0 ? 9 : 7,
                  color: active ? AppColors.greenDark : AppColors.muted,
                ),
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 2,
                    color: active
                        ? AppColors.mintBorder
                        : const Color(0xFFDCE5EC),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.muted,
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
