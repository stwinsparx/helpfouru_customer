import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../core/services/token_storage.dart';
import '../l10n/app_localizations.dart';
import '../models/current_user.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'personal_info_screen.dart';
import 'saved_addresses_screen.dart';
import 'help_support_screen.dart';
import 'reported_issues_screen.dart';
import 'privacy_screen.dart';
import 'login_screen.dart';
import 'shell.dart';

class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  CurrentUser? _user;
  String? _appVersion;

  @override
  void initState() {
    super.initState();
    _loadCurrentUser();
    _loadAppVersion();
    CurrentUser.revision.addListener(_loadCurrentUser);
  }

  @override
  void dispose() {
    CurrentUser.revision.removeListener(_loadCurrentUser);
    super.dispose();
  }

  Future<void> _loadCurrentUser() async {
    final user = await CurrentUser.load();
    if (mounted) setState(() => _user = user);
  }

  Future<void> _loadAppVersion() async {
    final info = await PackageInfo.fromPlatform();
    if (mounted) {
      setState(() => _appVersion = 'v${info.version} (${info.buildNumber})');
    }
  }

  /// Reloads the cached profile on return — Personal Information can save
  /// a new name/photo, and without this the header card here kept showing
  /// whatever was already loaded when this screen first opened.
  Future<void> _openPersonalInfo(BuildContext context) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const PersonalInfoScreen()));
    _loadCurrentUser();
  }

  void _confirmLogout(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          l10n.logOutQuestion,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        content: Text(
          l10n.logOutConfirmBody,
          style: const TextStyle(fontSize: 13, color: AppColors.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(
              l10n.cancel,
              style: const TextStyle(color: AppColors.muted),
            ),
          ),
          TextButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await TokenStorage.clearToken();
              if (!context.mounted) return;
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const LoginScreen()),
                (route) => false,
              );
            },
            child: Text(
              l10n.logOut,
              style: const TextStyle(
                color: AppColors.danger,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      color: AppColors.screenBg,
      child: SafeArea(
        bottom: false,
        child: ListView(
          // Extra bottom padding so Logout (the last menu row) doesn't sit
          // under the shell's floating bottom nav bar — that bar is ~94px
          // tall and overlays content (`extendBody: true` in shell.dart),
          // same clearance amount `OrdersScreen` already uses for its own
          // floating action button.
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
          children: [
            Text(
              l10n.myProfileTitle,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 14),

            // Profile hero: gradient card with avatar, details and edit pill.
            Container(
              padding: const EdgeInsets.all(16),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                gradient: AppGradients.hero,
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33086B3F),
                    blurRadius: 18,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Positioned(
                    top: -40,
                    right: -30,
                    child: Container(
                      width: 130,
                      height: 130,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0x1FFFFFFF),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: -46,
                    left: -24,
                    child: Container(
                      width: 96,
                      height: 96,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0x14FFFFFF),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Container(
                        width: 60,
                        height: 60,
                        alignment: Alignment.center,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Colors.white, width: 3),
                        ),
                        child: _user?.photoUrl != null
                            ? CachedNetworkImage(
                                imageUrl: _user!.photoUrl!,
                                width: 60,
                                height: 60,
                                fit: BoxFit.cover,
                                errorWidget: (context, url, error) => Text(
                                  _user?.initials ?? '?',
                                  style: const TextStyle(
                                    color: AppColors.greenDark,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              )
                            : Text(
                                _user?.initials ?? '?',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _user?.name ?? l10n.guestName,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              [
                                if (_user?.phone.isNotEmpty ?? false)
                                  _user!.phone,
                                if (_user?.email.isNotEmpty ?? false)
                                  _user!.email,
                              ].join(' · '),
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xDDFFFFFF),
                              ),
                            ),
                          ],
                        ),
                      ),
                      GestureDetector(
                        onTap: () => _openPersonalInfo(context),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            l10n.edit,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.greenDark,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Quick shortcuts to the most-used account screens.
            Row(
              children: [
                _QuickTile(
                  icon: FontAwesomeIcons.receipt,
                  label: l10n.navOrders,
                  tint: AppColors.mint,
                  iconColor: AppColors.greenDark,
                  onTap: () => AppShell.goToTab(context, 1),
                ),
                const SizedBox(width: 10),
                _QuickTile(
                  icon: FontAwesomeIcons.locationDot,
                  label: l10n.savedAddressesTitle,
                  tint: AppColors.iceBlue,
                  iconColor: AppColors.blue,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const SavedAddressesScreen(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                _QuickTile(
                  icon: FontAwesomeIcons.heart,
                  label: l10n.helpAndSupportTitle,
                  tint: const Color(0xFFFFF4D6),
                  iconColor: const Color(0xFFB7791F),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const HelpSupportScreen(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: AppColors.line),
                borderRadius: BorderRadius.circular(15),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  _AccountItem(
                    icon: FontAwesomeIcons.user,
                    title: l10n.personalInformationTitle,
                    subtitle: l10n.personalInformationSubtitle,
                    onTap: () => _openPersonalInfo(context),
                  ),
                  _AccountItem(
                    icon: FontAwesomeIcons.bell,
                    title: l10n.notificationsTitle,
                    subtitle: l10n.notificationsSubtitle,
                    onTap: () => AppShell.goToTab(context, 3),
                  ),
                  _AccountItem(
                    icon: FontAwesomeIcons.globe,
                    title: l10n.languageTitle,
                    subtitle: l10n.languageSubtitleBoth,
                    onTap: () => showLanguagePicker(context),
                  ),
                  _AccountItem(
                    icon: FontAwesomeIcons.shieldHalved,
                    title: l10n.privacyPolicyTitle,
                    subtitle: l10n.privacyPolicySubtitle,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const PrivacyScreen()),
                    ),
                  ),
                  _AccountItem(
                    icon: FontAwesomeIcons.triangleExclamation,
                    title: l10n.reportedIssuesTitle,
                    subtitle: l10n.reportedIssuesSubtitle,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ReportedIssuesScreen(),
                      ),
                    ),
                  ),
                  _AccountItem(
                    icon: FontAwesomeIcons.solidStar,
                    title: l10n.rateHelpFourUTitle,
                    subtitle: l10n.rateHelpFourUSubtitle,
                    onTap: () => launchAppStoreListing(context),
                  ),
                  _AccountItem(
                    icon: FontAwesomeIcons.rightFromBracket,
                    title: l10n.logoutTitle,
                    subtitle: l10n.logoutSubtitle,
                    isLast: true,
                    danger: true,
                    onTap: () => _confirmLogout(context),
                  ),
                ],
              ),
            ),
            if (_appVersion != null) ...[
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF1FE),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    _appVersion!,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.blue,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AccountItem extends StatelessWidget {
  const _AccountItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.isLast = false,
    this.danger = false,
  });

  final FaIconData icon;
  final bool danger;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
        decoration: BoxDecoration(
          border: isLast
              ? null
              : const Border(bottom: BorderSide(color: Color(0xFFEDF1F4))),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: danger
                    ? const Color(0xFFFDE9E9)
                    : const Color(0xFFEAF1FE),
                borderRadius: BorderRadius.circular(10),
              ),
              child: FaIcon(
                icon,
                size: 13,
                color: danger ? AppColors.danger : AppColors.blue,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const FaIcon(
              FontAwesomeIcons.chevronRight,
              size: 12,
              color: Color(0xFFA4B0BD),
            ),
          ],
        ),
      ),
    );
  }
}

/// Square shortcut tile under the profile hero.
class _QuickTile extends StatelessWidget {
  const _QuickTile({
    required this.icon,
    required this.label,
    required this.tint,
    required this.iconColor,
    required this.onTap,
  });

  final FaIconData icon;
  final String label;
  final Color tint;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.line),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tint,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: FaIcon(icon, size: 16, color: iconColor),
                ),
                const SizedBox(height: 8),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                    height: 1.2,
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
