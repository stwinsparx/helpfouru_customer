import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'api_service.dart';
import 'token_storage.dart';

/// Handles an incoming FCM message while the app is fully terminated or in
/// the background. Must be a top-level (or static) function — the OS spawns
/// a separate isolate to run it, so it can't close over any app state.
///
/// Does nothing beyond logging today: a background/terminated push already
/// shows the OS's own notification tray entry from the message's `notification`
/// payload with no app code involved, and tap-to-open is handled by
/// [PushNotificationService._handleMessageOpenedApp] once the app launches.
/// This only exists so a future data-only payload (silent sync, badge
/// update) has somewhere to run.
@pragma('vm:entry-point')
Future<void> firebaseBackgroundMessageHandler(RemoteMessage message) async {
  debugPrint('FCM background message: ${message.messageId}');
}

/// Sets up Firebase Cloud Messaging: token retrieval,
/// foreground message display (via a local notification, since FCM's own
/// system tray entry is suppressed while the app is in the foreground),
/// and notification-tap handling.
///
/// Call [initialize] once, after `Firebase.initializeApp()` in `main()` —
/// see that call site for why. [getToken] is what `OtpScreen`'s verify-otp
/// call uses to send a real `firebase_token` instead of the empty-string
/// placeholder that was there before this.
class PushNotificationService {
  PushNotificationService._();
  static final instance = PushNotificationService._();

  final _messaging = FirebaseMessaging.instance;
  final _localNotifications = FlutterLocalNotificationsPlugin();

  static const _androidChannel = AndroidNotificationChannel(
    'default_channel',
    'Notifications',
    description: 'Booking updates, order status, and other alerts.',
    importance: Importance.high,
  );

  /// Fires with the notification's `data` payload whenever the customer
  /// taps a push notification — while the app is in the background, or
  /// (via [_initialMessage]) the one that actually launched it from
  /// terminated. `main.dart`/the navigator listens on this to route to the
  /// right screen (e.g. an order's tracking screen) once a `Navigator` is
  /// available; nothing here imports a single app screen, so this service
  /// stays free of a dependency on any particular route.
  final notificationTaps = StreamController<Map<String, dynamic>>.broadcast();

  /// Fires with the notification's `data` payload whenever an order-status
  /// push arrives — while the app is in the foreground ([_showForegroundNotification])
  /// or opened via a background tap ([_handleMessageOpenedApp]) — so the
  /// Orders list/Order Detail screens can refresh their data to match,
  /// without waiting for the customer to tap anything. Deliberately
  /// separate from [notificationTaps]: that one is for *navigation*
  /// (open this order's detail screen), this one is for *refetching data
  /// a screen that's already open/alive should now show as stale*. A
  /// foreground arrival has no tap at all, so it could never flow through
  /// [notificationTaps] regardless.
  final orderUpdates = StreamController<Map<String, dynamic>>.broadcast();

  bool _isInitialized = false;

  /// The tap data for whichever push actually launched the app from fully
  /// terminated (see the `getInitialMessage()` call in [initialize]),
  /// captured here instead of only being pushed onto [notificationTaps].
  ///
  /// [initialize] runs in `main()` before `runApp()`, so nothing has
  /// subscribed to [notificationTaps] yet when that initial tap would
  /// otherwise be added — [notificationTaps] is a *broadcast* stream
  /// controller, which drops any event added before a listener attaches,
  /// so that first tap was silently lost and the app never navigated
  /// anywhere on cold-start tap. `main.dart` reads this getter once its
  /// listener is attached (and clears it via [consumeInitialTapData]) to
  /// pick up that same tap instead of relying on the stream for it.
  Map<String, dynamic>? initialTapData;

  Future<void> initialize() async {
    if (_isInitialized) return;
    _isInitialized = true;

    // No permission prompt here: permissions are requested on PermissionsIntroScreen.
    await _localNotifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload == null || payload.isEmpty) return;
        try {
          final decoded = jsonDecode(payload);
          if (decoded is Map) {
            notificationTaps.add(Map<String, dynamic>.from(decoded));
          }
        } catch (e) {
          debugPrint('Local notification payload decode error: $e');
        }
      },
    );
    await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_androidChannel);

    FirebaseMessaging.onMessage.listen(_showForegroundNotification);
    FirebaseMessaging.onMessageOpenedApp.listen(_handleMessageOpenedApp);

    // Firebase can rotate this device's token at any time (reinstall, app
    // data cleared, periodic rotation) — without this, a token rotating
    // while the customer stays logged in (no fresh verify-otp call) leaves
    // the backend pushing to a now-dead token until the next login.
    FirebaseMessaging.instance.onTokenRefresh.listen(sendTokenIfLoggedIn);

    // The message that actually launched the app from fully terminated
    // (tapped from the system tray while the app wasn't running at all) —
    // `onMessageOpenedApp` only fires for a background→foreground tap, not
    // this cold-start case, so it needs its own check. Stashed in
    // [initialTapData] rather than just added to [notificationTaps] — see
    // that field's doc for why the stream alone isn't enough here.
    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) initialTapData = initialMessage.data;
  }

  /// Returns and clears [initialTapData] — called once by `main.dart` after
  /// it attaches its [notificationTaps] listener, so the cold-start tap (if
  /// any) is handled exactly once alongside any later background taps.
  Map<String, dynamic>? consumeInitialTapData() {
    final data = initialTapData;
    initialTapData = null;
    return data;
  }

  void _showForegroundNotification(RemoteMessage message) {
    orderUpdates.add(message.data);
    final notification = message.notification;
    if (notification == null) return;
    _localNotifications.show(
      id: notification.hashCode,
      title: notification.title,
      body: notification.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _androidChannel.id,
          _androidChannel.name,
          channelDescription: _androidChannel.description,
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: const DarwinNotificationDetails(),
      ),
      // jsonEncode (not just the bare order_id) so the tap handler above
      // can decode the full data map back — matches `notificationTaps`'
      // other sources (onMessageOpenedApp/getInitialMessage), which both
      // already deliver the whole map rather than a single field.
      payload: jsonEncode(message.data),
    );
  }

  void _handleMessageOpenedApp(RemoteMessage message) {
    debugPrint('FCM notification tap: ${message}');
    notificationTaps.add(message.data);
    orderUpdates.add(message.data);
  }

  /// The device's current FCM registration token, or `null` if it couldn't
  /// be obtained (permission denied, no network, simulator without APNs,
  /// or the call just fails). Sent as `firebase_token` on
  /// `auth/verify-otp` so the backend can push to this device.
  ///
  /// Deliberately uses the deprecated `FirebaseMessaging.getToken()` rather
  /// than the newer `register()` + `onRegistered` stream the plugin now
  /// recommends: two earlier attempts at using that stream-based API here
  /// both left `firebase_token` empty on a real device (`onRegistered`
  /// fires only on an actual registration *event*, which a device that's
  /// already registered from a previous app session may never re-emit, no
  /// matter the caching/timeout strategy tried). `getToken()` returns the
  /// token directly from a single call with no stream-timing dependency,
  /// which is what actually works — deprecated is not the same as broken,
  /// and correctness here matters more than avoiding the lint.
  Future<String?> getToken() async {
    // shortcut: max 3 tries, 1s apart (~2s worst case), covers brief first-launch APNs/FCM lag; upgrade to onRegistered stream if still null after this.
    for (var i = 0; i < 3; i++) {
      try {
        // ignore: deprecated_member_use
        final token = await _messaging.getToken();
        if (token != null) return token;
      } catch (e) {
        debugPrint('FCM getToken failed: $e');
      }
      if (i < 2) await Future.delayed(const Duration(seconds: 1));
    }
    return null;
  }

  /// Pushes [newToken] to the backend — only while a session exists
  /// ([TokenStorage.readToken] is non-null), since a logged-out device has
  /// no account to attach the token to (the next login's own `verify-otp`
  /// call sends it anyway). Used both by [onTokenRefresh] above (a token
  /// rotating at runtime) and by `PermissionsIntroScreen` right after the
  /// customer grants notification permission while already logged in
  /// (e.g. revisiting permission settings after first granting it) — a
  /// freshly granted permission can be the first time [getToken] actually
  /// returns a real value instead of `null`. Best-effort: a failure here
  /// just means this device's push delivery stays stale until the next
  /// launch or login, not a crash.
  Future<void> sendTokenIfLoggedIn(String newToken) async {
    try {
      final sessionToken = await TokenStorage.readToken();
      if (sessionToken == null) return;
      await ApiService().post(
        '/customer/update-fcm-token',
        data: {'firebase_token': newToken},
      );
    } catch (e) {
      debugPrint('FCM token refresh send failed: $e');
    }
  }
}
