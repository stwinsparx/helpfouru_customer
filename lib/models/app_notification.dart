/// A single row of `GET /customer/notifications`.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.notificationType,
    required this.orderId,
    required this.isRead,
    required this.sentAt,
  });

  final int id;
  final String title;
  final String body;

  /// `data.notification_type`, e.g. `"promo"`, `"order_status_update"`,
  /// `"welcome"` — drives this row's icon/accent in the UI. Unrecognized or
  /// missing values fall back to a generic bell icon rather than failing.
  final String? notificationType;

  /// `data.order_id`, when this notification is about a specific order —
  /// lets a tap open that order's detail screen. `null` for notifications
  /// with no associated order (promo/welcome).
  final int? orderId;

  final bool isRead;
  final DateTime? sentAt;

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    final data = json['data'] as Map<String, dynamic>?;
    return AppNotification(
      id: json['id'] as int? ?? 0,
      title: json['title'] as String? ?? '',
      body: json['body'] as String? ?? '',
      notificationType: data?['notification_type'] as String?,
      orderId: int.tryParse(data?['order_id']?.toString() ?? ''),
      isRead: json['is_read'] as bool? ?? false,
      sentAt: DateTime.tryParse(json['sent_at'] as String? ?? ''),
    );
  }
}

/// Response payload of `GET /customer/notifications`.
class NotificationsPage {
  const NotificationsPage({
    required this.notifications,
    required this.unreadCount,
  });

  final List<AppNotification> notifications;
  final int unreadCount;

  factory NotificationsPage.fromJson(Map<String, dynamic> json) =>
      NotificationsPage(
        notifications: (json['notifications'] as List<dynamic>? ?? [])
            .map((e) => AppNotification.fromJson(e as Map<String, dynamic>))
            .toList(),
        unreadCount: json['unread_count'] as int? ?? 0,
      );
}
