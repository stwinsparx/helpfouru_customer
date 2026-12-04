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
    final steps = result.timeline;
    final done = steps.where((s) => s.completed && !s.current).length;
    final progress = steps.isEmpty ? 0.0 : done / steps.length;

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        // Hero: order number, service, status and a progress bar that fills.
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
              const SizedBox(height: 14),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: progress),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: value,
                    minHeight: 6,
                    backgroundColor: Colors.white.withValues(alpha: 0.25),
                    valueColor: const AlwaysStoppedAnimation(Colors.white),
                  ),
                ),
              ),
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
                  width: 40,
                  height: 40,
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
                          imageUrl: provider.profileImage!,
                          width: 40,
                          height: 40,
                          fit: BoxFit.cover,
                          errorWidget: (context, url, error) => const FaIcon(
                            FontAwesomeIcons.userGear,
                            size: 15,
                            color: AppColors.blueDark,
                          ),
                        )
                      : const FaIcon(
                          FontAwesomeIcons.userGear,
                          size: 15,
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
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        order.statusLabel,
                        style: const TextStyle(
                          fontSize: 11.5,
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
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.mint,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const FaIcon(
                        FontAwesomeIcons.phone,
                        size: 13,
                        color: AppColors.greenDark,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 10),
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

String _formatTrackingTime(DateTime dt) {
  final local = dt.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour >= 12 ? 'PM' : 'AM';
  return '$hour:$minute $period';
}

/// Timeline whose steps fade and slide in one after another, whose connector
/// lines grow down to the next step, and whose current step pulses.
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
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..forward();

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat();

  @override
  void dispose() {
    _enter.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final steps = widget.steps;
    final n = steps.length;
    // The index the order has reached: the current step, else the last done one.
    var reached = steps.indexWhere((s) => s.current);
    if (reached < 0) reached = steps.lastIndexWhere((s) => s.completed);
    if (reached < 0) reached = 0;
    // Runs top to bottom: each line fills in its own slice of time up to the
    // dot of the reached step, and the dots pop in along the way.
    final span = reached == 0 ? 1 : reached;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(n, (i) {
        final step = steps[i];
        final dotStart = (i / span * 0.85).clamp(0.0, 0.85);
        final entrance = _enter.drive(
          CurveTween(
            curve: Interval(
              dotStart,
              (dotStart + 0.15).clamp(0.0, 1.0),
              curve: Curves.easeOutCubic,
            ),
          ),
        );
        final line = i < reached
            ? _enter.drive(
                CurveTween(
                  curve: Interval(
                    (i / span * 0.85).clamp(0.0, 1.0),
                    ((i + 1) / span * 0.85).clamp(0.0, 1.0),
                    curve: Curves.easeInOut,
                  ),
                ),
              )
            : kAlwaysDismissedAnimation;
        return _TimelineStep(
          title: step.label,
          subtitle: step.timestamp != null
              ? _formatTrackingTime(step.timestamp!)
              : (step.current ? widget.inProgressLabel : widget.pendingLabel),
          kind: step.completed && !step.current ? 0 : (step.current ? 1 : 2),
          icon: step.completed && !step.current
              ? FontAwesomeIcons.check
              : FontAwesomeIcons.circle,
          isLast: i == n - 1,
          entrance: entrance,
          line: line,
          pulse: _pulse,
        );
      }),
    );
  }
}

class _TimelineStep extends StatelessWidget {
  const _TimelineStep({
    required this.title,
    required this.subtitle,
    required this.kind,
    required this.icon,
    required this.isLast,
    required this.entrance,
    required this.line,
    required this.pulse,
  });

  final String title;
  final String subtitle;
  final int kind; // 0 done, 1 current, 2 pending
  final FaIconData icon;
  final bool isLast;
  final Animation<double> entrance;

  /// Fill of the connector below this dot, 0 to 1.
  final Animation<double> line;
  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) {
    final done = kind == 0;
    final current = kind == 1;
    final lit = done || current;

    // Done and current steps get a green gradient disc with a soft glow;
    // pending steps stay a flat grey disc.
    final dot = Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: lit ? AppGradients.primaryButton : null,
        color: lit ? null : const Color(0xFFDCE5EC),
        boxShadow: lit
            ? const [
                BoxShadow(
                  color: Color(0x3300A35A),
                  blurRadius: 8,
                  offset: Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: FaIcon(
        icon,
        size: done ? 12 : 10,
        color: lit ? Colors.white : AppColors.muted,
      ),
    );

    final marker = current
        ? Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              AnimatedBuilder(
                animation: pulse,
                builder: (context, _) => Container(
                  width: 30 + 18 * pulse.value,
                  height: 30 + 18 * pulse.value,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.green.withValues(
                      alpha: 0.28 * (1 - pulse.value),
                    ),
                  ),
                ),
              ),
              dot,
            ],
          )
        : dot;

    return IntrinsicHeight(
      child: FadeTransition(
        opacity: entrance,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.08, 0),
            end: Offset.zero,
          ).animate(entrance),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  // Pops in as the step appears.
                  ScaleTransition(scale: entrance, child: marker),
                  if (!isLast)
                    Expanded(
                      child: AnimatedBuilder(
                        animation: line,
                        builder: (context, _) => Align(
                          alignment: Alignment.topCenter,
                          heightFactor: line.value,
                          child: Container(
                            width: 2,
                            decoration: BoxDecoration(
                              gradient: done
                                  ? const LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        AppColors.green,
                                        AppColors.mintBorder,
                                      ],
                                    )
                                  : null,
                              color: done ? null : const Color(0xFFDCE5EC),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(bottom: isLast ? 0 : 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: current
                                    ? FontWeight.w900
                                    : FontWeight.w800,
                                color: lit ? AppColors.ink : AppColors.muted,
                              ),
                            ),
                          ),
                          if (current) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.mint,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                'LIVE',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.6,
                                  color: AppColors.greenDark,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.muted,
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
}
