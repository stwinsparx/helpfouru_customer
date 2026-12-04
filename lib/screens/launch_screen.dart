import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../core/services/dashboard_prefetch.dart';
import '../core/services/device_info_service.dart';
import '../l10n/app_localizations.dart';
import '../models/app_state.dart';
import '../theme/app_theme.dart';
import 'shell.dart';

/// Shown on launch for a logged-in customer while their location and home
/// banner load, so the dashboard opens with its content already in place.
class LaunchScreen extends StatefulWidget {
  const LaunchScreen({super.key});

  @override
  State<LaunchScreen> createState() => _LaunchScreenState();
}

class _LaunchScreenState extends State<LaunchScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();
  String? _address;

  /// The zone name, once resolved. Shown in place of the street address, the
  /// same way the dashboard header shows it (`zone:<name>`).
  String? _zoneName;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    // Resolves the zone too, so the dashboard header opens already showing
    // it. Each load is capped so a slow GPS fix or API never keeps this up.
    final state = AppStateScope.of(context);
    final zoneFuture = state
        .loadZone(force: true)
        .timeout(const Duration(seconds: 5), onTimeout: () {})
        .then((_) {
          if (mounted && state.zoneName != null) {
            setState(() => _zoneName = state.zoneName);
          }
        });
    final addressFuture = DeviceInfoService.currentAddress()
        .timeout(const Duration(seconds: 4), onTimeout: () => null)
        .catchError((_) => null);
    addressFuture.then((address) {
      if (mounted && address != null) setState(() => _address = address);
    });
    final prefetchFuture = DashboardPrefetch.run().timeout(
      const Duration(seconds: 5),
      onTimeout: () => <void>[],
    );
    await Future.wait<void>([
      prefetchFuture,
      zoneFuture,
      addressFuture,
      Future<void>.delayed(const Duration(milliseconds: 2200)),
    ]);
    if (!mounted) return;

    // Images are decoded into the same cache the dashboard reads from, so
    // the banner, categories and popular icons appear without a second load.
    final urls = <String?>{
      ...?DashboardPrefetch.home?.homeSliders.map((e) => e.image),
      DashboardPrefetch.home?.homeBanner?.image,
      ...?DashboardPrefetch.home?.gallery.map((e) => e.image),
      ...?DashboardPrefetch.categories?.map((e) => e.image),
      ...?DashboardPrefetch.popular?.map((e) => e.image),
    };
    await Future.wait<void>([
      for (final url in urls)
        if (url != null && url.isNotEmpty)
          precacheImage(
            CachedNetworkImageProvider(url),
            context,
          ).catchError((_) {}),
    ]).timeout(const Duration(seconds: 4), onTimeout: () => <void>[]);
    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 400),
        pageBuilder: (context, animation, secondaryAnimation) =>
            const AppShell(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  Widget _ring(double t) {
    final size = 150 * (0.4 + 0.6 * t);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.5 * (1 - t)),
          width: 2,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      // Expanded to the whole screen explicitly so the gradient never sits in
      // just part of it.
      body: SizedBox.expand(
        child: DecoratedBox(
          decoration: const BoxDecoration(gradient: AppGradients.hero),
          child: SafeArea(
            child: Column(
              children: [
                const Spacer(),
                SizedBox(
                  width: 150,
                  height: 150,
                  child: AnimatedBuilder(
                    animation: _pulse,
                    builder: (context, _) {
                      final t = _pulse.value;
                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          _ring(t),
                          _ring((t + 0.5) % 1),
                          Container(
                            width: 72,
                            height: 72,
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.location_on_rounded,
                              color: AppColors.green,
                              size: 36,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  l10n.launchFindingServices,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'YOUR LOCATION',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 10),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  switchInCurve: Curves.easeOutBack,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(scale: animation, child: child),
                  ),
                  child: (_zoneName ?? _address) == null
                      ? const SizedBox(
                          key: ValueKey('detecting'),
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Container(
                          key: ValueKey(_zoneName ?? _address),
                          constraints: const BoxConstraints(maxWidth: 320),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x26000000),
                                blurRadius: 18,
                                offset: Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.check_circle_rounded,
                                color: AppColors.green,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  _zoneName != null
                                      ? 'zone:$_zoneName'
                                      : _address!,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.ink,
                                    fontSize: 15,
                                    height: 1.3,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
                const Spacer(),
                const Padding(
                  padding: EdgeInsets.only(bottom: 40),
                  child: Text(
                    'HelpFourU',
                    style: TextStyle(
                      color: Color(0xB3FFFFFF),
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
