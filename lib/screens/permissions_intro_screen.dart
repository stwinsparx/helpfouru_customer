import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/services/push_notification_service.dart';
import '../core/services/token_storage.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import 'login_screen.dart';

/// First-run screen shown once after onboarding, before login. Lists every
/// permission the app relies on, each with its reason, so nothing pops up
/// unexpectedly later. There is no skip: the user taps "Allow & continue".
///
/// Mirrors the equivalent screen in the sibling Partner app
/// (lib/features/onboarding/permissions_screen.dart) — same flow and
/// card-list UI, pared down to the permissions this customer app actually
/// uses (no full-screen-intent/sound-setup, which exist there only for the
/// provider's incoming-order ringing alert).
class PermissionsIntroScreen extends StatefulWidget {
  const PermissionsIntroScreen({super.key});

  @override
  State<PermissionsIntroScreen> createState() => _PermissionsIntroScreenState();
}

class _PermissionsIntroScreenState extends State<PermissionsIntroScreen>
    with WidgetsBindingObserver {
  bool _busy = false;
  List<bool> _allowed = const [];

  late final List<_Entry> _entries = [
    _Entry(
      permissions: [Permission.notification],
      icon: Icons.notifications_active_rounded,
      color: AppColors.green,
      title: (l10n) => l10n.permNotificationTitle,
      description: (l10n) => l10n.permNotificationDesc,
    ),
    _Entry(
      permissions: [Permission.locationWhenInUse],
      icon: Icons.location_on_rounded,
      color: AppColors.blue,
      title: (l10n) => l10n.permLocationTitle,
      description: (l10n) => l10n.permLocationDesc,
    ),
    _Entry(
      permissions: [Permission.camera],
      icon: Icons.photo_camera_rounded,
      color: const Color(0xFFE11D48),
      title: (l10n) => l10n.permCameraTitle,
      description: (l10n) => l10n.permCameraDesc,
    ),
    _Entry(
      // photos covers Android 13+, storage covers Android 12 and below.
      permissions: [Permission.photos, Permission.storage],
      icon: Icons.photo_library_rounded,
      color: AppColors.purple,
      title: (l10n) => l10n.permPhotosTitle,
      description: (l10n) => l10n.permPhotosDesc,
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshStatuses();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The settings screen (for a permanently-denied permission) does not
  /// return a result, so re-read statuses when the user comes back to the
  /// app.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _refreshStatuses();
  }

  Future<bool> _isEntryAllowed(_Entry e) async {
    for (final p in e.permissions) {
      final s = await p.status;
      if (s == PermissionStatus.granted || s == PermissionStatus.limited)
        return true;
    }
    return false;
  }

  Future<void> _refreshStatuses() async {
    final results = <bool>[];
    for (final e in _entries) {
      results.add(await _isEntryAllowed(e));
    }
    if (mounted) setState(() => _allowed = results);
  }

  /// Asks for a permission. If the user previously chose "never", the
  /// system will not show the dialog again, so open app settings instead.
  Future<void> _requestEntry(_Entry e) async {
    for (final p in e.permissions) {
      if (await p.status == PermissionStatus.permanentlyDenied) {
        await openAppSettings();
        return;
      }
    }
    for (final p in e.permissions) {
      await p.request();
    }
    await _refreshStatuses();
    if (e.permissions.contains(Permission.notification) &&
        await _isEntryAllowed(e)) {
      _fetchAndSendFcmToken();
    }
  }

  /// Grabs the FCM token right away once notification permission is
  /// granted, rather than waiting for the next login's `verify-otp` call
  /// to be the first time this app ever asks Firebase for one — on
  /// Android this permission gates whether FCM delivers at all, so
  /// fetching immediately on grant surfaces a registration problem now
  /// instead of silently at the next login. Sends it on immediately in
  /// case this screen is reached again while already logged in (e.g. the
  /// customer revisits permission settings), via the same path a token
  /// rotation at runtime uses.
  Future<void> _fetchAndSendFcmToken() async {
    final token = await PushNotificationService.instance.getToken();
    if (token != null) {
      await PushNotificationService.instance.sendTokenIfLoggedIn(token);
    }
  }

  void _goToLogin() {
    TokenStorage.markPermissionsIntroSeen();
    if (LoginScreen.isShowing) return;
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  /// One tap walks through every permission still off, in order, each via
  /// its own system dialog.
  Future<void> _allowAndContinue() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      for (final e in _entries) {
        if (await _isEntryAllowed(e)) continue;
        await _requestEntry(e);
      }
      _goToLogin();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppGradients.onboardBg),
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(26, 32, 26, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          height: 88,
                          width: 88,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: AppGradients.brand,
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.green.withValues(alpha: 0.3),
                                blurRadius: 18,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.verified_user_rounded,
                            color: Colors.white,
                            size: 40,
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      Text(
                        l10n.permissionsTitle,
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        l10n.permissionsSubtitle,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 24),
                      for (var i = 0; i < _entries.length; i++) ...[
                        _buildCard(
                          _entries[i],
                          allowed: i < _allowed.length && _allowed[i],
                          l10n: l10n,
                        ),
                        const SizedBox(height: 14),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        l10n.permFooterNote,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.muted.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(26, 8, 26, 20),
                child: SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: _busy ? null : AppGradients.primaryButton,
                      color: _busy ? const Color(0xFFCCD7E3) : null,
                    ),
                    child: ElevatedButton(
                      onPressed: _busy ? null : _allowAndContinue,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        disabledBackgroundColor: Colors.transparent,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: _busy
                          ? const SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              l10n.permAllowAll,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCard(
    _Entry e, {
    required bool allowed,
    required AppLocalizations l10n,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => _requestEntry(e),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.line),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 44,
              width: 44,
              decoration: BoxDecoration(
                color: e.color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(e.icon, color: e.color, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.title(l10n),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    e.description(l10n),
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            _statusChip(allowed: allowed, l10n: l10n),
          ],
        ),
      ),
    );
  }

  Widget _statusChip({required bool allowed, required AppLocalizations l10n}) {
    final color = allowed ? AppColors.success : AppColors.green;
    final label = allowed ? l10n.permStatusAllowed : l10n.permOpenSettings;
    final icon = allowed ? Icons.check_circle_rounded : Icons.settings_rounded;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _Entry {
  const _Entry({
    required this.permissions,
    required this.icon,
    required this.color,
    required this.title,
    required this.description,
  });

  final List<Permission> permissions;
  final IconData icon;
  final Color color;
  final String Function(AppLocalizations) title;
  final String Function(AppLocalizations) description;
}
