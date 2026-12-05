import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../widgets/skeleton.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/services/api_service.dart';
import '../l10n/app_localizations.dart';
import '../models/service_category.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'booking_screen.dart';

/// Fetches and renders `GET /customer/providers/:providerId`.
class ProviderProfileScreen extends StatefulWidget {
  const ProviderProfileScreen({super.key, required this.providerId});

  final int providerId;

  @override
  State<ProviderProfileScreen> createState() => _ProviderProfileScreenState();
}

class _ProviderProfileScreenState extends State<ProviderProfileScreen> {
  final ApiService _apiService = ApiService();
  bool _isLoading = true;
  ProviderProfileResult? _result;

  @override
  void initState() {
    super.initState();
    _fetchProfile();
  }

  Future<void> _fetchProfile() async {
    try {
      final response = await _apiService.get(
        '/customer/providers/${widget.providerId}',
      );
      if (response.statusCode == 200 && response.data['is_success'] == true) {
        setState(
          () => _result = ProviderProfileResult.fromJson(
            response.data['data'] as Map<String, dynamic>,
          ),
        );
      }
    } catch (e) {
      debugPrint('Provider profile API error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String get _initials {
    final name = _result?.provider.name ?? '';
    return name.split(' ').where((p) => p.isNotEmpty).map((p) => p[0]).join();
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
                child: MiniHeader(title: l10n.providerProfileTitle),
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
              MiniHeader(title: l10n.providerProfileTitle),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Text(
                    l10n.providerProfileUnavailable,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.muted,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final provider = result.provider;
    final ratingText = provider.totalReviews > 0
        ? '${provider.rating}'
        : l10n.noRatingsYet;
    final experienceText = provider.yearsOfExperience != null
        ? l10n.yearsExperienceValue(provider.yearsOfExperience!)
        : l10n.experienceNotAvailable;
    final aboutText = (provider.about != null && provider.about!.isNotEmpty)
        ? provider.about!
        : l10n.noProviderBioYet;

    return Scaffold(
      backgroundColor: AppColors.screenBg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            MiniHeader(title: l10n.providerProfileTitle),
            const SizedBox(height: 8),

            // Identity card: gradient band, overlapping avatar, name and stats.
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1A143250),
                    blurRadius: 14,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  Container(
                    height: 74,
                    decoration: const BoxDecoration(
                      gradient: AppGradients.brand,
                    ),
                  ),
                  Transform.translate(
                    offset: const Offset(0, -36),
                    child: Column(
                      children: [
                        _Avatar(
                          imageUrl: provider.profileImage,
                          initials: _initials,
                        ),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Column(
                            children: [
                              Text(
                                provider.name,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.ink,
                                ),
                              ),
                              if (provider.isVerifiedProvider) ...[
                                const SizedBox(height: 6),
                                _VerifiedChip(label: l10n.verifiedBadge),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Transform.translate(
                    offset: const Offset(0, -26),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFFF6F9FB),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: IntrinsicHeight(
                          child: Row(
                            children: [
                              _StatCell(
                                icon: FontAwesomeIcons.solidStar,
                                iconColor: AppColors.star,
                                value: ratingText,
                                label: l10n.ratingLabel,
                              ),
                              const _VerticalLine(),
                              _StatCell(
                                icon: FontAwesomeIcons.briefcase,
                                iconColor: AppColors.blue,
                                value: '${provider.completedJobs}+',
                                label: l10n.jobsLabel,
                              ),
                              const _VerticalLine(),
                              _StatCell(
                                icon: FontAwesomeIcons.award,
                                iconColor: AppColors.purple,
                                value: experienceText,
                                label: l10n.experienceLabel,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 4),
            _SectionCard(
              icon: FontAwesomeIcons.circleInfo,
              title: l10n.aboutProvider,
              child: Text(
                aboutText,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.muted,
                  height: 1.55,
                ),
              ),
            ),

            AppCard(
              radius: 14,
              margin: const EdgeInsets.only(top: 22, bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.servicesAndPricing,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (result.services.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        l10n.noServicesListed,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                      ),
                    )
                  else
                    for (var i = 0; i < result.services.length; i++)
                      _ServiceRow(
                        categoryName: result.services[i].serviceCategoryName,
                        imageUrl: result.services[i].image,
                        label: result.services[i].displayLabel,
                        price: result.services[i].displayPrice ?? '—',
                        showDivider: i != result.services.length - 1,
                        onAddToCart: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                BookingScreen(serviceId: result.services[i].id),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.imageUrl, required this.initials});

  final String? imageUrl;
  final String initials;

  @override
  Widget build(BuildContext context) {
    final fallback = Text(
      initials,
      style: const TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w900,
        color: AppColors.blueDark,
      ),
    );
    return Container(
      width: 80,
      height: 80,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: AppGradients.providerAvatar,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white, width: 4),
        boxShadow: const [
          BoxShadow(
            color: Color(0x26143250),
            blurRadius: 14,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: imageUrl != null && imageUrl!.isNotEmpty
          ? CachedNetworkImage(
              fadeInDuration: Duration.zero,
              placeholder: (context, url) => const SkeletonBox(),
              imageUrl: imageUrl!,
              width: 80,
              height: 80,
              fit: BoxFit.cover,
              errorWidget: (context, url, error) => fallback,
            )
          : fallback,
    );
  }
}

class _VerifiedChip extends StatelessWidget {
  const _VerifiedChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.mint,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const FaIcon(
            FontAwesomeIcons.circleCheck,
            size: 10,
            color: AppColors.greenDark,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: AppColors.greenDark,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.label,
  });

  final FaIconData icon;
  final Color iconColor;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        child: Column(
          children: [
            FaIcon(icon, size: 14, color: iconColor),
            const SizedBox(height: 6),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 10.5, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _VerticalLine extends StatelessWidget {
  const _VerticalLine();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      margin: const EdgeInsets.symmetric(vertical: 12),
      color: AppColors.line,
    );
  }
}

/// White section card with a small icon + title header.
class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.icon,
    required this.title,
    required this.child,
  });

  final FaIconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14143250),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.iceBlue,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: FaIcon(icon, size: 12, color: AppColors.blue),
              ),
              const SizedBox(width: 10),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w900,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// A single "Services & Pricing" row — name/price plus a cart button that
/// opens Review & Schedule for that specific service.
class _ServiceRow extends StatelessWidget {
  const _ServiceRow({
    this.categoryName,
    this.imageUrl,
    required this.label,
    required this.price,
    required this.showDivider,
    required this.onAddToCart,
  });

  /// Looked up against the same local category-icon set Home's Explore
  /// Services grid and the orders list use, so a service's category reads
  /// consistently across the app instead of as a bare text label here.
  final String? categoryName;
  final String? imageUrl;
  final String label;
  final String price;
  final bool showDivider;
  final VoidCallback onAddToCart;

  Widget _fallbackIcon() => SizedBox(
    width: 26,
    height: 26,
    child: SvgPicture.asset(
      localCategoryIconFor(categoryName ?? ''),
      fit: BoxFit.contain,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: showDivider
            ? const Border(bottom: BorderSide(color: Color(0xFFEEF2F5)))
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            alignment: Alignment.center,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppColors.mint,
              borderRadius: BorderRadius.circular(14),
            ),
            child: imageUrl != null && imageUrl!.isNotEmpty
                ? CachedNetworkImage(
                    fadeInDuration: Duration.zero,
                    placeholder: (context, url) => const SkeletonBox(),
                    imageUrl: imageUrl!,
                    width: 54,
                    height: 54,
                    fit: BoxFit.cover,
                    errorWidget: (context, url, error) => _fallbackIcon(),
                  )
                : _fallbackIcon(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                height: 1.25,
                color: AppColors.ink,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.mint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  price,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: AppColors.greenDark,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Tooltip(
                message: l10n.addToCart,
                child: Material(
                  color: AppColors.green,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    onTap: onAddToCart,
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 36,
                      height: 34,
                      alignment: Alignment.center,
                      child: const FaIcon(
                        FontAwesomeIcons.cartPlus,
                        size: 14,
                        color: Colors.white,
                      ),
                    ),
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
