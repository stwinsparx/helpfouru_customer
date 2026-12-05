import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

enum NavTab { home, orders, bid, alerts, profile }

class AppBottomNav extends StatefulWidget {
  const AppBottomNav({super.key, required this.active, required this.onSelect});

  final NavTab active;
  final ValueChanged<NavTab> onSelect;

  @override
  State<AppBottomNav> createState() => _AppBottomNavState();
}

class _AppBottomNavState extends State<AppBottomNav> {
  static const Color activeColor = AppColors.green;
  // Inactive icons sit on the coloured bar, so they are white.
  static const Color inactiveColor = Colors.white;

  // Wide enough that the first tab's centre clears the bar's rounded end.
  static const double _sidePadding = 30;
  static const double _barMargin = 8;

  List<(NavTab, FaIconData, String)> _items(AppLocalizations l10n) => [
    (NavTab.home, FontAwesomeIcons.house, l10n.navHome),
    (NavTab.orders, FontAwesomeIcons.receipt, l10n.navOrders),
    (NavTab.bid, FontAwesomeIcons.gavel, l10n.navBid),
    (NavTab.alerts, FontAwesomeIcons.bell, l10n.navAlerts),
    (NavTab.profile, FontAwesomeIcons.user, l10n.navProfile),
  ];

  @override
  Widget build(BuildContext context) {
    final items = _items(AppLocalizations.of(context));

    final activeIndex = items.indexWhere((item) => item.$1 == widget.active);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _barMargin),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 94,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;

              final itemWidth = (width - 2 * _sidePadding) / items.length;

              final targetX = _sidePadding + itemWidth * (activeIndex + 0.5);

              return TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: targetX, end: targetX),
                duration: const Duration(milliseconds: 400),
                curve: Curves.easeInOutCubic,
                builder: (context, animatedX, child) {
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // Transparent outside the actual white bar.
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _NotchedNavPainter(
                            selectedX: animatedX,
                            color: AppColors.greenDark,
                          ),
                        ),
                      ),

                      // Navigation icons.
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 28,
                        bottom: 0,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: _sidePadding,
                          ),
                          child: Row(
                            children: items.map((item) {
                              final selected = item.$1 == widget.active;

                              return Expanded(
                                child: InkWell(
                                  onTap: () => widget.onSelect(item.$1),
                                  splashColor: activeColor.withValues(
                                    alpha: 0.08,
                                  ),
                                  highlightColor: Colors.transparent,
                                  child: SizedBox.expand(
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        selected
                                            ? const SizedBox(height: 24)
                                            : FaIcon(
                                                item.$2,
                                                size: 21,
                                                color: inactiveColor,
                                              ),
                                        // Active tab shows only the floating circle, no label.
                                        if (!selected) ...[
                                          const SizedBox(height: 6),
                                          Text(
                                            item.$3,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 10),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),

                      // Active floating circular icon.
                      Positioned(
                        left: animatedX - 27,
                        top: 6,
                        width: 54,
                        height: 54,
                        child: IgnorePointer(
                          child: Container(
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white,
                            ),
                            padding: const EdgeInsets.all(4),
                            child: Container(
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: activeColor,
                              ),
                              alignment: Alignment.center,
                              child: FaIcon(
                                items[activeIndex].$2,
                                size: 22,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

// Custom painter for transparent rounded notched navigation bar.
class _NotchedNavPainter extends CustomPainter {
  const _NotchedNavPainter({required this.selectedX, required this.color});

  final double selectedX;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const double top = 28;
    const double cornerRadius = 26;
    const double iconCenterY = 33;
    const double notchRadius = 31;

    // Top edge flares down into the notch over this width on each side.
    const double flare = 36;
    // Where the bowl meets the active circle (165deg from the right, mirrored).
    const double bowlAngle = 165 * math.pi / 180;

    final cx = selectedX.clamp(
      cornerRadius + flare,
      size.width - cornerRadius - flare,
    );

    final path = Path();

    // Top-left rounded corner.
    path.moveTo(0, top + cornerRadius);

    path.quadraticBezierTo(0, top, cornerRadius, top);

    // Left edge of notch.
    path.lineTo(cx - flare, top);

    // Smooth bowl: top edge curves down, tangent to the notch circle.
    final sinA = math.sin(bowlAngle);
    final cosA = math.cos(bowlAngle);
    path.cubicTo(
      cx - flare + 6,
      top,
      cx + notchRadius * cosA - 10 * sinA,
      iconCenterY + notchRadius * sinA + 10 * cosA,
      cx + notchRadius * cosA,
      iconCenterY + notchRadius * sinA,
    );

    // Circular concave notch.
    final notchRect = Rect.fromCircle(
      center: Offset(cx, iconCenterY),
      radius: notchRadius,
    );

    // Arc under the icon, from the left bowl point to the right one.
    path.arcTo(notchRect, bowlAngle, -(2 * bowlAngle - math.pi), false);

    // Mirror bowl back up to the top edge on the right.
    path.cubicTo(
      cx - notchRadius * cosA + 10 * sinA,
      iconCenterY + notchRadius * sinA + 10 * cosA,
      cx + flare - 6,
      top,
      cx + flare,
      top,
    );

    // Right edge and rounded corner.
    path.lineTo(size.width - cornerRadius, top);

    path.quadraticBezierTo(size.width, top, size.width, top + cornerRadius);

    // Bottom-right corner.
    path.lineTo(size.width, size.height - cornerRadius);

    path.quadraticBezierTo(
      size.width,
      size.height,
      size.width - cornerRadius,
      size.height,
    );

    // Bottom-left corner.
    path.lineTo(cornerRadius, size.height);

    path.quadraticBezierTo(0, size.height, 0, size.height - cornerRadius);

    path.close();

    // Draw only the white navigation shape.
    // No shadow is applied, so the outside remains transparent.
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(covariant _NotchedNavPainter oldDelegate) {
    return oldDelegate.selectedX != selectedX || oldDelegate.color != color;
  }
}
