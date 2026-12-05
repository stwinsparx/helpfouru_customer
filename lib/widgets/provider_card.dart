import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'skeleton.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

/// Provider listing card: avatar, name and role, then highlighted stat chips
/// for rating, jobs done and distance, with availability and price.
class ProviderCard extends StatelessWidget {
  const ProviderCard({
    super.key,
    required this.name,
    required this.role,
    required this.rating,
    required this.price,
    this.distance,
    this.jobs,
    this.profileImage,
    this.isVerified = true,
    this.availabilityLabel,
    this.isAvailableNow = false,
    this.onViewProfile,
    this.onBook,
  });

  final String name;
  final String role;
  final String rating;
  final String price;

  /// "Available now" / "Next: Tomorrow 10 AM" line, when known. `null` omits
  /// the bar entirely.
  final String? availabilityLabel;

  /// Colors [availabilityLabel] green when the provider can be booked now.
  final bool isAvailableNow;

  /// Distance to the provider (e.g. "2.1 km"). `null` drops its column.
  final String? distance;

  /// Jobs-done label; defaults to the localized "128 jobs" when omitted.
  final String? jobs;

  /// Provider photo URL. `null` (or a failed load) falls back to initials.
  final String? profileImage;

  /// Whether to show the verified badge on the avatar.
  final bool isVerified;
  final VoidCallback? onViewProfile;
  final VoidCallback? onBook;

  String get _initials =>
      name.split(' ').where((p) => p.isNotEmpty).map((p) => p[0]).join();

  /// Each word capitalised, rest lowercase: "RAHUL kUMAR" -> "Rahul Kumar".
  String get _displayName => name
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final jobsLabel = (jobs ?? l10n.jobsCount(128)).toUpperCase();
    final ratingValue = double.tryParse(rating) ?? 0;
    final topRated = ratingValue >= 4.5;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x21143250),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // Identity band: avatar, name and role on a soft tint.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFF1FAF6), Color(0xFFEAF1FE)],
              ),
            ),
            child: Row(
              children: [
                _Avatar(
                  initials: _initials,
                  imageUrl: profileImage,
                  isVerified: isVerified,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      if (topRated) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF4DF),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FaIcon(
                                FontAwesomeIcons.trophy,
                                size: 9,
                                color: AppColors.star,
                              ),
                              SizedBox(width: 5),
                              Text(
                                'TOP RATED',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.6,
                                  color: AppColors.star,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                      if (role.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.iceBlue,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            role,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.blueDark,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (price.isNotEmpty)
                  Text(
                    price,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: AppColors.greenDark,
                    ),
                  ),
              ],
            ),
          ),
          // Stat strip: each figure in its own column, separated by hairlines.
          IntrinsicHeight(
            child: Row(
              children: [
                _Stat(
                  icon: FontAwesomeIcons.solidStar,
                  iconColor: AppColors.star,
                  value: rating,
                ),
                const _Divider(),
                _Stat(
                  icon: FontAwesomeIcons.briefcase,
                  iconColor: AppColors.blue,
                  value: jobsLabel,
                ),
                if (distance != null) ...[
                  const _Divider(),
                  _Stat(
                    icon: FontAwesomeIcons.locationDot,
                    iconColor: AppColors.purple,
                    value: distance!,
                  ),
                ],
              ],
            ),
          ),
          if (availabilityLabel != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
              decoration: BoxDecoration(
                color: isAvailableNow
                    ? AppColors.mint
                    : const Color(0xFFF1F4F8),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  FaIcon(
                    isAvailableNow
                        ? FontAwesomeIcons.solidCircleCheck
                        : FontAwesomeIcons.clock,
                    size: 12,
                    color: isAvailableNow
                        ? AppColors.greenDark
                        : AppColors.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      availabilityLabel!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: isAvailableNow
                            ? AppColors.greenDark
                            : AppColors.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: Row(
              children: [
                Expanded(
                  child: _OutlineButton(
                    label: l10n.viewProfile,
                    onTap: onViewProfile,
                  ),
                ),
                const SizedBox(width: 10),
                _CartButton(onTap: onBook, tooltip: l10n.addToCart),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.icon,
    required this.iconColor,
    required this.value,
  });

  final FaIconData icon;
  final Color iconColor;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FaIcon(icon, size: 16, color: iconColor),
            const SizedBox(height: 6),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w900,
                color: AppColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, color: AppColors.line);
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.initials,
    required this.imageUrl,
    required this.isVerified,
  });

  final String initials;
  final String? imageUrl;
  final bool isVerified;

  @override
  Widget build(BuildContext context) {
    final fallback = Text(
      initials,
      style: const TextStyle(
        fontWeight: FontWeight.w900,
        color: AppColors.blueDark,
        fontSize: 16,
      ),
    );
    return SizedBox(
      width: 58,
      height: 58,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 58,
            height: 58,
            alignment: Alignment.center,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              gradient: AppGradients.providerAvatar,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: imageUrl != null && imageUrl!.isNotEmpty
                ? CachedNetworkImage(
                    fadeInDuration: Duration.zero,
                    placeholder: (context, url) => const SkeletonBox(),
                    imageUrl: imageUrl!,
                    width: 58,
                    height: 58,
                    fit: BoxFit.cover,
                    errorWidget: (context, url, error) => fallback,
                  )
                : fallback,
          ),
          if (isVerified)
            Positioned(
              right: -4,
              bottom: -4,
              child: Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: const FaIcon(
                  FontAwesomeIcons.solidCircleCheck,
                  size: 18,
                  color: AppColors.green,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _OutlineButton extends StatelessWidget {
  const _OutlineButton({required this.label, this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.line),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
        ),
      ),
    );
  }
}

/// Filled green cart button: tapping it opens Review & Schedule for this
/// card's service.
class _CartButton extends StatelessWidget {
  const _CartButton({this.onTap, required this.tooltip});
  final VoidCallback? onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: AppGradients.primaryButton,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(
              color: Color(0x380BA360),
              blurRadius: 12,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              height: 36,
              padding: const EdgeInsets.fromLTRB(12, 0, 15, 0),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const FaIcon(
                    FontAwesomeIcons.cartShopping,
                    size: 12,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 7),
                  Text(
                    AppLocalizations.of(context).bookNow,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
