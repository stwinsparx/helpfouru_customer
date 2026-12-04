import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/services/locale_controller.dart';
import 'core/services/push_notification_service.dart';
import 'l10n/app_localizations.dart';
import 'models/app_state.dart';
import 'screens/order_detail_screen.dart';
import 'screens/orders_screen.dart';
import 'screens/splash_screen.dart';
import 'theme/app_theme.dart';

/// The app's single root [Navigator], reachable from places with no
/// [BuildContext] of their own — e.g. [ApiService]'s interceptor, which
/// needs to push [LoginScreen] on a revoked session from deep inside a
/// Dio callback.
final rootNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  // Must be registered before runApp — a message that arrives while the
  // app is backgrounded/terminated is handled on a separate isolate the OS
  // spawns specifically for this callback, independent of the app's own
  // widget tree lifecycle.
  FirebaseMessaging.onBackgroundMessage(firebaseBackgroundMessageHandler);
  await PushNotificationService.instance.initialize();
  runApp(const HelpFourUApp());
}

class HelpFourUApp extends StatefulWidget {
  const HelpFourUApp({super.key});

  @override
  State<HelpFourUApp> createState() => _HelpFourUAppState();
}

class _HelpFourUAppState extends State<HelpFourUApp> {
  final _state = AppState();
  final _localeController = LocaleController();
  StreamSubscription<Map<String, dynamic>>? _notificationTapSub;
  StreamSubscription<Map<String, dynamic>>? _orderUpdateSub;

  @override
  void initState() {
    super.initState();
    _localeController.addListener(_onLocaleChanged);
    _localeController.load();
    _notificationTapSub = PushNotificationService
        .instance
        .notificationTaps
        .stream
        .listen(_handleNotificationTap);
    _orderUpdateSub = PushNotificationService.instance.orderUpdates.stream
        .listen(_handleOrderUpdate);
    // Picks up the tap that launched the app from fully terminated, if any
    // — that one can't come through the stream above, since it's captured
    // by PushNotificationService.initialize() in main() well before this
    // listener exists to receive it. See consumeInitialTapData's doc.
    final initialTapData = PushNotificationService.instance
        .consumeInitialTapData();
    if (initialTapData != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _handleNotificationTap(initialTapData);
      });
    }
  }

  void _onLocaleChanged() => setState(() {});

  /// Routes a tapped push notification's `data` payload to the right
  /// screen — currently just an order's detail screen when `order_id` is
  /// present, since that's the only payload shape confirmed so far. Any
  /// other/unrecognised payload is a no-op rather than a crash, since the
  /// backend's notification payload contract isn't confirmed yet either.
  ///
  /// `onMessageOpenedApp`'s tap can in principle fire before this widget's
  /// first frame has actually attached `_navigatorKey` (a backgrounded app
  /// being resumed isn't instant) — retrying once post-frame instead of
  /// just dropping the tap on a `null` navigator means a slow resume can't
  /// silently eat a notification tap with zero trace.
  void _handleNotificationTap(
    Map<String, dynamic> data, {
    bool isRetry = false,
  }) {
    debugPrint('Notification tap data: $data (retry=$isRetry)');
    final navigator = rootNavigatorKey.currentState;
    if (navigator == null) {
      if (isRetry) {
        debugPrint('Notification tap dropped: no navigator after retry');
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _handleNotificationTap(data, isRetry: true);
      });
      return;
    }
    final orderId = int.tryParse(data['order_id']?.toString() ?? '');
    if (orderId == null) {
      debugPrint('Notification tap dropped: no usable order_id in $data');
      return;
    }
    navigator.push(
      MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: orderId)),
    );
  }

  /// Refreshes whichever screen an order-status push is actually relevant
  /// to, as soon as it arrives — not waiting for a tap, since a push that
  /// arrives while a screen showing that same data is already open should
  /// make that screen catch up right away. If `OrderDetailScreen` is
  /// currently open for the exact order this push is about, only that
  /// screen refetches; otherwise the Orders list is refreshed instead (via
  /// `OrdersScreen.refreshRequested`, which is a no-op if that tab isn't
  /// even live, same as every other caller of it).
  void _handleOrderUpdate(Map<String, dynamic> data) {
    final orderId = int.tryParse(data['order_id']?.toString() ?? '');
    if (orderId == null) {
      debugPrint('Order update dropped: no usable order_id in $data');
      return;
    }
    if (OrderDetailScreen.activeOrderId == orderId) {
      OrderDetailScreen.refreshOrderId = orderId;
      OrderDetailScreen.refreshRequested.value++;
    } else {
      OrdersScreen.refreshRequested.value++;
    }
  }

  @override
  void dispose() {
    _localeController.removeListener(_onLocaleChanged);
    _localeController.dispose();
    _notificationTapSub?.cancel();
    _orderUpdateSub?.cancel();
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppStateScope(
      state: _state,
      child: LocaleControllerScope(
        controller: _localeController,
        child: MaterialApp(
          navigatorKey: rootNavigatorKey,
          title: 'HelpFourU',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          locale: _localeController.locale,
          supportedLocales: LocaleController.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          // The app's layouts are hand-tuned to specific font sizes
          // throughout (cards, chips, grids) — honoring the device's own
          // text-scale setting would overflow/clip many of them, so the
          // app always renders at a fixed scale regardless of what the
          // user has set under their phone's display/accessibility
          // settings. This only clamps text scaling; everything else
          // (bold text, dark mode, reduced motion) still passes through
          // from the platform as normal.
          builder: (context, child) {
            return MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.noScaling),
              child: child!,
            );
          },
          home: const SplashScreen(),
        ),
      ),
    );
  }
}

/// Lets any screen read the active [LocaleController] and call
/// `setLocale()` without prop-drilling it through every route.
class LocaleControllerScope extends InheritedWidget {
  const LocaleControllerScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final LocaleController controller;

  static LocaleController of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<LocaleControllerScope>();
    assert(scope != null, 'No LocaleControllerScope found in context');
    return scope!.controller;
  }

  @override
  bool updateShouldNotify(LocaleControllerScope oldWidget) =>
      controller != oldWidget.controller;
}
