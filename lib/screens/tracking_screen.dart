
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../core/services/api_service.dart';
import '../l10n/app_localizations.dart';
import '../models/order.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Opens order tracking in a draggable bottom sheet.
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
      builder: (context, scrollController) {
        return _TrackingSheet(
          orderId: orderId,
          scrollController: scrollController,
        );
      },
    ),
  );
}

class _TrackingSheet extends StatefulWidget {
  const _TrackingSheet({
    required this.orderId,
    required this.scrollController,
  });

  final int orderId;
  final ScrollController scrollController;

  @override
  State<_TrackingSheet> createState() => _TrackingSheetState();
}

class _TrackingSheetState extends State<_TrackingSheet> {
  final ApiService _apiService = ApiService();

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

      if (!mounted) return;

      if (response.statusCode == 200 &&
          response.data['is_success'] == true) {
        final data = response.data['data'] as Map<String, dynamic>;

        setState(() {
          _result = OrderTrackingResult.fromJson(data);
        });
      }
    } catch (e) {
      debugPrint('Order tracking API error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.screenBg,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(22),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),

          // Bottom sheet drag handle.
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFDCE3E8),
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // Header.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.trackOrderTitle,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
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

          Expanded(
            child: _buildBody(context, l10n),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
  ) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(),
      );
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
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.muted,
                ),
              ),
            ),
          ),
        ],
      );
    }

    final order = result.order;
    final provider = result.provider;
    final steps = result.timeline;

    final completedCount = steps
        .where((step) => step.completed && !step.current)
        .length;

    final progress = steps.isEmpty
        ? 0.0
        : (completedCount / steps.length).clamp(0.0, 1.0);

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        // Order summary card.
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: AppGradients.brand,
            borderRadius: BorderRadius.circular(18),
            boxShadow: const [
              BoxShadow(
                color: Color(0x2A143250),
                blurRadius: 14,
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
                          '#${order.orderNumber}',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          order.displayService,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xCCFFFFFF),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        order.statusLabel,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          color: AppColors.greenDark,
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // Order progress.
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(
                    begin: 0,
                    end: progress,
                  ),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) {
                    return LinearProgressIndicator(
                      value: value,
                      minHeight: 6,
                      backgroundColor: Colors.white.withValues(
                        alpha: 0.25,
                      ),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Colors.white,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),

        // Provider information.
        if (provider != null) ...[
          const SizedBox(height: 12),
          AppCard(
            radius: 14,
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: AppGradients.providerAvatar,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: provider.profileImage != null &&
                          provider.profileImage!.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: provider.profileImage!,
                          width: 44,
                          height: 44,
                          fit: BoxFit.cover,
                          errorWidget: (context, url, error) {
                            return const FaIcon(
                              FontAwesomeIcons.userGear,
                              size: 16,
                              color: AppColors.blueDark,
                            );
                          },
                        )
                      : const FaIcon(
                          FontAwesomeIcons.userGear,
                          size: 16,
                          color: AppColors.blueDark,
                        ),
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        provider.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        order.statusLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),

                if (provider.phone != null &&
                    provider.phone!.isNotEmpty)
                  GestureDetector(
                    onTap: () {
                      launchPhoneDialer(context, provider.phone!);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.mint,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const FaIcon(
                        FontAwesomeIcons.phone,
                        size: 14,
                        color: AppColors.greenDark,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 12),

        // Tracking timeline.
        AppCard(
          radius: 14,
          child: _AnimatedTimeline(
            steps: steps,
            inProgressLabel: l10n.inProgressLabel,
            pendingLabel: l10n.pendingLabel,
          ),
        ),
      ],
    );
  }
}

/// Formats the tracking timestamp.
String _formatTrackingTime(DateTime dt) {
  final local = dt.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour >= 12 ? 'PM' : 'AM';

  return '$hour:$minute $period';
}

/// Order tracking timeline.
class _AnimatedTimeline extends StatefulWidget {
  const _AnimatedTimeline({
    required this.steps,
    required this.inProgressLabel,
    required this.pendingLabel,
  });

  final List<TrackingStep> steps;
  final String inProgressLabel;
  final String pendingLabel;

  @override
  State<_AnimatedTimeline> createState() => _AnimatedTimelineState();
}

class _AnimatedTimelineState extends State<_AnimatedTimeline>
    with TickerProviderStateMixin {
  late final AnimationController _entryController;
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();

    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..forward();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void didUpdateWidget(covariant _AnimatedTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.steps.length != widget.steps.length) {
      _entryController.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _entryController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final steps = widget.steps;

    if (steps.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(
            'No tracking updates available',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: AppColors.muted,
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 22),
          child: Text(
            'ORDER JOURNEY',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.1,
              color: AppColors.muted,
            ),
          ),
        ),

        ...List.generate(steps.length, (index) {
          final step = steps[index];

          final start = (index * 0.12).clamp(0.0, 0.72);
          final end = (start + 0.28).clamp(0.0, 1.0);

          final entrance = CurvedAnimation(
            parent: _entryController,
            curve: Interval(
              start,
              end,
              curve: Curves.easeOutCubic,
            ),
          );

          final isCompleted = step.completed && !step.current;
          final isCurrent = step.current;

          return _TimelineStep(
            key: ValueKey('tracking_step_$index'),
            title: step.label,
            subtitle: step.timestamp != null
                ? _formatTrackingTime(step.timestamp!)
                : isCurrent
                    ? widget.inProgressLabel
                    : widget.pendingLabel,
            kind: isCompleted ? 0 : (isCurrent ? 1 : 2),
            isLast: index == steps.length - 1,
            entrance: entrance,
            pulse: _pulseController,
          );
        }),
      ],
    );
  }
}

/// Individual timeline row.
class _TimelineStep extends StatelessWidget {
  const _TimelineStep({
    super.key,
    required this.title,
    required this.subtitle,
    required this.kind,
    required this.isLast,
    required this.entrance,
    required this.pulse,
  });

  final String title;
  final String subtitle;

  /// 0 = completed, 1 = current, 2 = pending.
  final int kind;

  final bool isLast;
  final Animation<double> entrance;
  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) {
    final isCompleted = kind == 0;
    final isCurrent = kind == 1;
    final isActive = isCompleted || isCurrent;

    final Color activeColor = AppColors.green;
    const Color pendingColor = Color(0xFFDCE5EC);

    final marker = _buildMarker(
      isCompleted: isCompleted,
      isCurrent: isCurrent,
      activeColor: activeColor,
      pendingColor: pendingColor,
    );

    return FadeTransition(
      opacity: entrance,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.035, 0),
          end: Offset.zero,
        ).animate(entrance),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Timeline dot and connector.
              SizedBox(
                width: 40,
                child: Column(
                  children: [
                    SizedBox(
                      width: 40,
                      height: 40,
                      child: Center(child: marker),
                    ),

                    if (!isLast)
                      Expanded(
                        child: Center(
                          child: Container(
                            width: 2,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(3),
                              color: isCompleted
                                  ? activeColor
                                  : pendingColor,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(width: 12),

              // Step information.
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    top: 7,
                    bottom: isLast ? 4 : 26,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.3,
                                fontWeight: isCurrent
                                    ? FontWeight.w900
                                    : FontWeight.w700,
                                color: isActive
                                    ? AppColors.ink
                                    : AppColors.muted,
                              ),
                            ),
                          ),

                          if (isCurrent) ...[
                            const SizedBox(width: 7),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.mint,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: const Text(
                                'LIVE',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.6,
                                  color: AppColors.greenDark,
                                ),
                              ),
                            ),
                          ],

                          if (isCompleted)
                            const Padding(
                              padding: EdgeInsets.only(left: 6),
                              child: Icon(
                                Icons.check_circle_rounded,
                                size: 15,
                                color: AppColors.green,
                              ),
                            ),
                        ],
                      ),

                      const SizedBox(height: 5),

                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.3,
                          fontWeight: isCurrent
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: isCurrent
                              ? AppColors.greenDark
                              : AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMarker({
    required bool isCompleted,
    required bool isCurrent,
    required Color activeColor,
    required Color pendingColor,
  }) {
    final dot = Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isCompleted || isCurrent
            ? activeColor
            : pendingColor,
        border: Border.all(
          color: isCompleted || isCurrent
              ? activeColor
              : const Color(0xFFD0D9E1),
          width: 1,
        ),
        boxShadow: isCompleted || isCurrent
            ? [
                BoxShadow(
                  color: activeColor.withValues(alpha: 0.16),
                  blurRadius: 7,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: Icon(
        isCompleted
            ? Icons.check_rounded
            : Icons.circle,
        size: isCompleted ? 17 : 9,
        color: isCompleted || isCurrent
            ? Colors.white
            : AppColors.muted,
      ),
    );

    if (!isCurrent) {
      return dot;
    }

    return AnimatedBuilder(
      animation: pulse,
      builder: (context, child) {
        final pulseSize = 32 + (pulse.value * 10);

        return SizedBox(
          width: 40,
          height: 40,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: pulseSize,
                height: pulseSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: activeColor.withValues(
                    alpha: 0.12 * (1 - pulse.value),
                  ),
                ),
              ),
              child!,
            ],
          ),
        );
      },
      child: dot,
    );
  }
}
