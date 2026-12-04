import 'package:flutter/material.dart';
import '../core/services/token_storage.dart';
import '../theme/app_theme.dart';
import 'login_screen.dart';
import 'onboarding_screen.dart';
import 'permissions_intro_screen.dart';
import 'launch_screen.dart';

/// Decides where the app opens:
/// - a saved login (from a prior successful `auth/verify-otp` + profile
///   save) found in local storage → straight into [AppShell];
/// - no saved login, but onboarding AND the permissions intro have both
///   been shown before → [LoginScreen];
/// - no saved login, onboarding seen but the permissions intro has not
///   (e.g. the app was closed between the two) → [PermissionsIntroScreen];
/// - otherwise (first ever launch) → [OnboardingScreen].
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    // Deferred to a post-frame callback — `initState` hasn't finished
    // mounting this element yet, and `AppStateScope.of` inside `_route`
    // depends on the inherited widget, which Flutter forbids until the
    // first build completes.
    WidgetsBinding.instance.addPostFrameCallback((_) => _route());
  }

  Future<void> _route() async {
    // Fired in parallel, not awaited — resolving the zone can take as long
    // as a fresh GPS fix does, and nothing on this screen should block on
    // it. By the time Home (or any other zone-filtered screen) mounts and
    // reads `AppState.zoneId`, it's very likely already resolved; if not,
    // those screens just proceed with no zone filter until it notifies.
    if (!mounted) return;
    final isLoggedIn = await TokenStorage.hasAuthData();
    final hasSeenOnboarding = await TokenStorage.hasSeenOnboarding();
    final hasSeenPermissionsIntro =
        await TokenStorage.hasSeenPermissionsIntro();
    if (!mounted) return;
    // No zone load here: it needs GPS, which would prompt for location at
    // launch. Home and the zone-filtered screens resolve it themselves.
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => isLoggedIn
            ? const LaunchScreen()
            : !hasSeenOnboarding
            ? const OnboardingScreen()
            : !hasSeenPermissionsIntro
            ? const PermissionsIntroScreen()
            : const LoginScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.authBg,
      body: Center(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Image.asset(
            'assets/logo.png',
            width: 72,
            height: 72,
            fit: BoxFit.cover,
          ),
        ),
      ),
    );
  }
}
