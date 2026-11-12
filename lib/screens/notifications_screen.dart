import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/services/api_service.dart';
import '../l10n/app_localizations.dart';
import '../models/app_notification.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'order_detail_screen.dart';

/// Reads `GET /customer/notifications` and renders the real list — replaces
/// this screen's original hardcoded sample notices.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _apiService = ApiService();
  bool _isLoading = true;
  bool _hasError = false;
  List<AppNotification> _notifications = const [];

  @override
  void initState() {
    super.initState();
    _fetchNotifications();
  }

  Future<void> _fetchNotifications() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });
    try {
      final response = await _apiService.get('/customer/notifications');
      if (response.statusCode == 200 && response.data['is_success'] == true) {
        final page = NotificationsPage.fromJson(
          response.data['data'] as Map<String, dynamic>,
        );
        setState(() => _notifications = page.notifications);
      } else {
        debugPrint(
          'Notifications API non-success: ${response.statusCode} ${response.data}',
        );
        setState(() => _hasError = true);
      }
    } catch (e) {
      debugPrint('Notifications API error: $e');
      if (mounted) setState(() => _hasError = true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _openNotification(AppNotification notification) {
    final orderId = notification.orderId;
    if (orderId == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: orderId)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Container(
      color: AppColors.screenBg,
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.blue,
          onRefresh: _fetchNotifications,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Text(
                l10n.notificationsTitleHeading,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 14),
              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_hasError)
                _ErrorState(
                  message: l10n.notificationsLoadError,
                  onRetry: _fetchNotifications,
                )
              else if (_notifications.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: EmptyStateCard(title: l10n.noNotificationsMessage),
                )
              else
                for (final notification in _notifications)
                  _Notice(
                    notification: notification,
                    onTap: () => _openNotification(notification),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Same illustration + layout as [EmptyStateCard] (a failed fetch reads the
/// same as "nothing here" visually), plus a retry action underneath.
class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          SvgPicture.asset(
            'assets/icons/illustrations/no_data.svg',
            width: 120,
            height: 120,
          ),
          const SizedBox(height: 14),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: onRetry,
            child: Text(
              l10n.retryLabel,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: AppColors.blue,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Icon + accent colour for a notification row, derived from its
/// `notification_type` — unrecognized/missing types fall back to a plain
/// bell rather than failing.
({FaIconData icon, Color accent}) _presentationFor(String? notificationType) {
  switch (notificationType) {
    case 'order_status_update':
      return (icon: FontAwesomeIcons.truck, accent: AppColors.blue);
    case 'promo':
      return (icon: FontAwesomeIcons.tag, accent: AppColors.purple);
    case 'welcome':
      return (icon: FontAwesomeIcons.handHoldingHeart, accent: AppColors.green);
    default:
      return (icon: FontAwesomeIcons.bell, accent: AppColors.muted);
  }
}

/// "2h ago" / "Yesterday" / "12 Oct" — coarse relative time matching the
/// precision this list actually needs, with no third-party dependency.
String _relativeTime(DateTime? sentAt, AppLocalizations l10n) {
  if (sentAt == null) return '';
  final local = sentAt.toLocal();
  final now = DateTime.now();
  final diff = now.difference(local);

  if (diff.inSeconds < 60) return l10n.justNowLabel;
  if (diff.inMinutes < 60) return l10n.minutesAgoLabel(diff.inMinutes);
  if (diff.inHours < 24 && local.day == now.day) {
    return l10n.hoursAgoLabel(diff.inHours);
  }
  final yesterday = now.subtract(const Duration(days: 1));
  if (local.year == yesterday.year &&
      local.month == yesterday.month &&
      local.day == yesterday.day) {
    return l10n.yesterdayLabel;
  }
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${local.day} ${months[local.month - 1]}';
}

class _Notice extends StatelessWidget {
  const _Notice({required this.notification, required this.onTap});

  final AppNotification notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final presentation = _presentationFor(notification.notificationType);
    final unread = !notification.isRead;

    return GestureDetector(
      onTap: notification.orderId != null ? onTap : null,
      child: Container(
        margin: const EdgeInsets.only(bottom: 9),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppColors.line),
          borderRadius: BorderRadius.circular(14),
        ),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Accent rail is always laid out so read and unread cards
              // share one text baseline; only its colour changes.
              Container(
                width: 3,
                color: unread ? presentation.accent : Colors.transparent,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(13),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: presentation.accent.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: FaIcon(
                          presentation.icon,
                          size: 14,
                          color: presentation.accent,
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              notification.title,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              notification.body,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.muted,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _relativeTime(notification.sentAt, l10n),
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF9AA7B6),
                              ),
                            ),
                          ],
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
