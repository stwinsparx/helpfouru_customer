import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:geolocator/geolocator.dart';
import '../core/services/api_service.dart';
import '../core/services/last_known_location.dart';
import '../core/services/device_info_service.dart';
import '../l10n/app_localizations.dart';
import '../models/app_state.dart';
import '../models/current_user.dart';
import '../core/services/response_cache.dart';
import '../models/home_data.dart';
import '../models/order.dart';
import '../models/service_category.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/home_image_carousel.dart';
import '../widgets/skeleton.dart';
import '../widgets/location_picker_sheet.dart';
import '../widgets/service_selection_sheets.dart';
import 'all_categories_screen.dart';
import 'orders_screen.dart';
import 'providers_screen.dart';
import 'service_search_screen.dart';
import 'shell.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ApiService _apiService = ApiService();
  HomeData? _homeData;
  bool _isLoading = true;
  CurrentUser? _currentUser;
  String? _currentAddress;
  bool _locationPromptShown = false;

  /// False until the first address lookup completes, so the header can show a
  /// blank instead of "Location not available" while it's still loading.
  bool _addressLoaded = false;

  final ScrollController _scrollController = ScrollController();

  /// Once the list has scrolled past the banner, the header gets a solid
  /// brand background so its text stays readable over the list content.
  bool _headerSolid = false;

  List<ServiceCategory> _categories = [];
  bool _isLoadingCategories = true;

  List<PopularService> _popularServices = [];
  bool _isLoadingPopularServices = true;

  /// How many of the customer's orders are currently `in_progress` — shown
  /// as a badge on the "Track Order" quick action so an active job is
  /// visible from Home without opening the orders tab. `0` hides the
  /// badge (and is also the value while the fetch is still in flight).
  int _inProgressOrderCount = 0;

  /// How many category tiles to show before collapsing the rest behind a
  /// "More Services" tile.
  static const _maxVisibleCategories = 7;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    // Deferred to post-frame: _startDashboard reads AppStateScope.of(context)
    // to line up with any zone lookup already in flight (e.g. the one
    // SplashScreen fires right before this screen is even built), and that
    // InheritedWidget lookup isn't safe to resolve from initState itself —
    // the widget isn't fully attached to the element tree yet at this
    // point (seen in practice: this screen can be the very first one
    // built, e.g. when a notification tap cold-launches the app straight
    // to Home, which is exactly when this lookup was failing).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _startDashboard();
    });
  }

  /// Waits for whichever zone lookup is already in flight (normally the
  /// one `SplashScreen` fired on app launch) before firing any of this
  /// screen's own API calls — every one of them is specific to the
  /// customer's zone/location in some way, so there's no point hitting
  /// them at all when the backend has already given a definitive "no
  /// zone covers this location" answer (`AppState.zoneUnavailableMessage`
  /// set). In that case this screen shows a blocking popup + empty state
  /// instead (see `build`), and none of the dashboard fetches below run.
  ///
  /// If the zone lookup is still unresolved (slow GPS fix, not yet
  /// finished) rather than definitively failed, proceeds anyway after it
  /// settles either way — same tolerant behavior as before this existed,
  /// just no longer racing ahead of the zone answer.
  Future<void> _startDashboard() async {
    final state = AppStateScope.of(context);
    _zoneKey = state.zoneId?.toString() ?? 'none';
    // Paint last session's data immediately; fresh responses replace it below.
    unawaited(_restoreCachedDashboard());
    // Unavailable zone: show the popup but still load the dashboard. The
    // backend returns this data on pull-to-refresh even in that case.
    if (state.zoneUnavailableMessage != null) {
      _showZoneUnavailableDialog(state.zoneUnavailableMessage!);
    }
    // Don't wait on the zone here: the launch screen already resolved it, and
    // waiting on a GPS fix left every section on its spinner. Zone-specific
    // work below doesn't need it, since pull-to-refresh runs the same calls
    // without waiting.
    final zoneKnown = state.zoneId != null;
    _fetchHomeData();
    _fetchZoneScopedSections(state);
    _loadCurrentUser();
    CurrentUser.revision.addListener(_loadCurrentUser);
    // Show the last known address at once; the fresh lookup replaces it.
    LastKnownLocation.read().then((saved) {
      if (mounted && !_addressLoaded && saved != null) {
        setState(() => _currentAddress = saved);
      }
    });
    _loadCurrentAddress();
    _fetchSavedAddresses();
    _fetchInProgressOrderCount();
    // A zone lookup still running now may come back "unavailable"; handle that
    // when it lands.
    state.zoneLoadFuture?.then((_) {
      if (!mounted) return;
      if (state.zoneUnavailableMessage != null) {
        _showZoneUnavailableDialog(state.zoneUnavailableMessage!);
        return;
      }
      // These fetches started before the zone was known, so they may have come
      // back empty. Refetch once; the refresh also retries the zone itself.
      if (!zoneKnown) _refreshDashboard();
    });
  }

  /// One-time popup for a definitive "no zone covers this location" answer.
  /// The dashboard still loads behind it.
  bool _zonePopupShown = false;

  void _showZoneUnavailableDialog(String message) {
    if (_zonePopupShown) return;
    _zonePopupShown = true;
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      barrierColor: const Color(0xCC12243B),
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: AppColors.ink.withValues(alpha: 0.18),
                blurRadius: 30,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 76,
                height: 76,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  gradient: AppGradients.brand,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x330BA360),
                      blurRadius: 20,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: const FaIcon(
                  FontAwesomeIcons.mapLocationDot,
                  size: 30,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                l10n.zoneUnavailableTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: AppGradients.primaryButton,
                  ),
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      l10n.okLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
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

  /// Shows a one-time popup when no provider in any category is bookable
  /// right now, so the customer isn't left guessing why Instant booking
  /// turns up nothing. Checked only on app open (not on pull-to-refresh,
  /// which would otherwise re-show it every refresh).
  ///
  /// There's no single "any provider available" endpoint — availability is
  /// only known per category, from the same `GET /customer/services/:id/
  /// providers` list the Providers screen itself uses (`ProviderListing.
  /// isAvailableNow`). This previously checked `GET /customer/slots`
  /// instead, but that's just the admin's generic per-zone time-slot grid
  /// (e.g. "10:00 AM - 11:00 AM" labels) — unrelated to whether any actual
  /// provider is online, so it could report "no instant providers" even
  /// with a provider genuinely free right now.
  ///
  /// Waits for [_categories] (fetched in parallel in `initState`) since
  /// there's nothing to check providers against until categories are in.
  Future<void> _checkInstantAvailability() async {
    try {
      var waited = 0;
      while (_isLoadingCategories && waited < 20) {
        await Future.delayed(const Duration(milliseconds: 250));
        if (!mounted) return;
        waited++;
      }
      if (_categories.isEmpty) return;
      final zoneId = mounted ? AppStateScope.of(context).zoneId : null;
      final results = await Future.wait(
        _categories.map(
          (category) => _hasAvailableProvider(category.id, zoneId),
        ),
      );
      if (!mounted) return;
      final hasAvailableProvider = results.any((hasOne) => hasOne);
      if (!hasAvailableProvider) _showNoInstantProvidersDialog();
    } catch (e) {
      debugPrint('Instant availability check error: $e');
    }
  }

  /// Whether `categoryId`'s provider list has at least one entry bookable
  /// right now. Errors (network, non-success, unexpected shape) count as
  /// "no" for this category rather than aborting the whole dashboard check.
  Future<bool> _hasAvailableProvider(int categoryId, int? zoneId) async {
    try {
      final response = await _apiService.get(
        '/customer/services/$categoryId/providers',
        queryParameters: {'zone_id': ?zoneId},
      );
      final isSuccess =
          response.data is Map && response.data['is_success'] == true;
      if (!isSuccess) return false;
      final result = ProvidersResult.fromJson(
        response.data['data'] as Map<String, dynamic>,
      );
      return result.providers.any((p) => p.isAvailableNow);
    } catch (e) {
      debugPrint('Instant availability check error (category $categoryId): $e');
      return false;
    }
  }

  void _showNoInstantProvidersDialog() {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          l10n.noInstantProvidersTitle,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        content: Text(
          l10n.noInstantProvidersBody,
          style: const TextStyle(fontSize: 13, color: AppColors.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.gotIt),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    CurrentUser.revision.removeListener(_loadCurrentUser);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    // Banner is 16:14 full width; the header sits over its top (status bar + ~140pt).
    final size = MediaQuery.sizeOf(context);
    final threshold =
        size.width * 14 / 16 - (MediaQuery.paddingOf(context).top + 140);
    final solid = _scrollController.offset > threshold;
    if (solid != _headerSolid) setState(() => _headerSolid = solid);
  }

  /// Reloads every dashboard data source in parallel — bound to the pull-to-
  /// refresh gesture so a single pull refreshes the whole screen, not just
  /// the home banner/slider data.
  Future<void> _refreshDashboard() => Future.wait([
    _fetchHomeData(),
    _fetchCategories(),
    _fetchPopularServices(),
    _loadCurrentUser(),
    _loadCurrentAddress(),
    _fetchSavedAddresses(),
    _fetchInProgressOrderCount(),
  ]);

  /// Counts the customer's `in_progress` orders for the "Track Order"
  /// quick action's badge. Uses the same `GET /customer/orders` the orders
  /// tab lists from — there's no count-only endpoint, and the orders tab
  /// filters client-side too (see `OrderFilter.inProgress`), so counting
  /// here keeps the badge and that filter's list in agreement.
  Future<void> _fetchInProgressOrderCount() async {
    try {
      final response = await _apiService.get('/customer/orders');
      if (response.statusCode == 200 && response.data['is_success'] == true) {
        final page = OrdersPage.fromJson(
          response.data['data'] as Map<String, dynamic>,
        );
        final count = page.orders
            .where((o) => o.status == 'in_progress')
            .length;
        if (mounted) setState(() => _inProgressOrderCount = count);
      }
    } catch (e) {
      debugPrint('In-progress order count API error: $e');
    }
  }

  Future<void> _loadCurrentUser() async {
    final user = await CurrentUser.load();
    if (mounted) setState(() => _currentUser = user);
  }

  Future<void> _loadCurrentAddress() async {
    final address = await DeviceInfoService.currentAddress();
    if (!mounted) return;
    setState(() {
      _currentAddress = address;
      _addressLoaded = true;
    });
    // Zone is GPS-based too: retry it when missing so the header can show it
    // (it's cleared when "Use current location" is picked).
    final state = AppStateScope.of(context);
    if (state.zoneName == null && state.zoneUnavailableMessage == null) {
      state.loadZone(
        coordinates: state.selectedAddress?.coordinates,
        force: true,
      );
    }
    if (address == null && !_locationPromptShown) {
      _locationPromptShown = true;
      _promptLocationIfNeeded();
    }
  }

  /// Shown once per Home session when no current location can be read
  /// (GPS off or permission denied): offers to turn it on / allow it, or to
  /// pick an address manually instead.
  Future<void> _promptLocationIfNeeded() async {
    final (status, _) = await DeviceInfoService.currentLocationStatus();
    if (!mounted || status == LocationStatus.available) return;
    final state = AppStateScope.of(context);
    if (state.zoneName != null || state.selectedAddress != null) return;

    final l10n = AppLocalizations.of(context);
    final (body, primaryLabel, openSettings) = switch (status) {
      LocationStatus.serviceDisabled => (
        l10n.locationServiceDisabledBody,
        l10n.turnOnLocationButton,
        Geolocator.openLocationSettings,
      ),
      LocationStatus.permissionDeniedForever => (
        l10n.locationPermissionDeniedBody,
        l10n.openSettingsButton,
        Geolocator.openAppSettings,
      ),
      _ => (
        l10n.locationPermissionDeniedBody,
        l10n.grantPermissionButton,
        null,
      ),
    };

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          l10n.locationNotAvailable,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        content: Text(
          body,
          style: const TextStyle(fontSize: 13, color: AppColors.muted),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              showLocationPickerSheet(context);
            },
            child: Text(l10n.chooseLocationManuallyButton),
          ),
          TextButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              if (openSettings != null) await openSettings();
              _loadCurrentAddress();
            },
            child: Text(primaryLabel),
          ),
        ],
      ),
    );
  }

  /// Populates `AppState.addresses` from `GET /addresses` so the location
  /// picker sheet (and anything else reading the address book) has real
  /// data as soon as Home loads, not just after visiting Saved Addresses.
  Future<void> _fetchSavedAddresses() async {
    try {
      final response = await _apiService.get('/addresses');
      if (response.statusCode == 200 && response.data['is_success'] == true) {
        final data = response.data['data'];
        final rows = (data is Map ? data['addresses'] : data) as List<dynamic>;
        final addresses = rows
            .map((e) => SavedAddress.fromJson(e as Map<String, dynamic>))
            .toList();
        if (mounted) AppStateScope.of(context).setAddresses(addresses);
      }
    } catch (e) {
      debugPrint('Addresses API error: $e');
    }
  }

  /// Cache entries are per zone, so another zone's dashboard never shows here.
  String _zoneKey = 'none';

  Future<void> _restoreCachedDashboard() async {
    final home = await ResponseCache.read('home_$_zoneKey');
    final categories = await ResponseCache.read('categories_$_zoneKey');
    final popular = await ResponseCache.read('popular_$_zoneKey');
    if (!mounted) return;
    setState(() {
      if (home != null && _homeData == null) {
        _homeData = HomeData.fromJson(home);
        _isLoading = false;
      }
      if (categories != null && _categories.isEmpty) {
        _categories = (categories['categories'] as List<dynamic>? ?? [])
            .map((e) => ServiceCategory.fromJson(e as Map<String, dynamic>))
            .toList();
        _isLoadingCategories = false;
      }
      if (popular != null && _popularServices.isEmpty) {
        _popularServices = (popular['popularServices'] as List<dynamic>? ?? [])
            .map((e) => PopularService.fromJson(e as Map<String, dynamic>))
            .toList();
        _isLoadingPopularServices = false;
      }
    });
  }

  /// Decodes the given images into Flutter's memory cache ahead of time, so
  /// they paint at once when the widgets build. Bounded by [timeout].
  Future<void> _precacheImages(
    Iterable<String?> urls, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    if (!mounted) return;
    final futures = <Future<void>>[
      for (final url in urls)
        if (url != null && url.isNotEmpty)
          precacheImage(
            CachedNetworkImageProvider(url),
            context,
          ).catchError((_) {}),
    ];
    await Future.wait(futures).timeout(timeout, onTimeout: () => <void>[]);
  }

  Future<void> _fetchHomeData() async {
    try {
      final response = await _apiService.get('/customer/home');
      debugPrint(
        'HOMEDBG home status=${response.statusCode} success=${response.data is Map ? response.data['is_success'] : '?'} mounted=$mounted',
      );
      if (response.statusCode == 200 && response.data['is_success'] == true) {
        final homeJson = response.data['data'] as Map<String, dynamic>;
        setState(() => _homeData = HomeData.fromJson(homeJson));
        unawaited(ResponseCache.write('home_$_zoneKey', homeJson));
        // Keep the skeleton up until the banner images are ready (capped).
        await _precacheImages([
          for (final slide in _homeData!.homeSliders) slide.image,
          for (final banner in _homeData!.banners) banner.image,
        ]);
      }
    } catch (e) {
      debugPrint('Home API error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Explore (categories) and popular services are zone-scoped, so they go
  /// after the zone lookup. That wait is capped, so a slow GPS fix can't hold
  /// them back for long.
  Future<void> _fetchZoneScopedSections(AppState state) async {
    final pending = state.zoneLoadFuture;
    // Zone already known (the common case after launch): don't wait on a lookup.
    if (pending != null && state.zoneId == null) {
      await pending
          .timeout(const Duration(seconds: 5), onTimeout: () {})
          .catchError((_) {});
    }
    if (!mounted) return;
    await Future.wait([_fetchCategories(), _fetchPopularServices()]);
    // Instant-availability check (per-category providers calls) disabled for testing.
    // _checkInstantAvailability();
  }

  Future<void> _fetchCategories() async {
    try {
      final response = await _apiService.get('/customer/services');
      debugPrint(
        'HOMEDBG categories status=${response.statusCode} success=${response.data is Map ? response.data['is_success'] : '?'}',
      );
      if (response.statusCode == 200 && response.data['is_success'] == true) {
        final data = response.data['data'] as Map<String, dynamic>;
        final categories = (data['categories'] as List<dynamic>? ?? [])
            .map((e) => ServiceCategory.fromJson(e as Map<String, dynamic>))
            .toList();
        setState(() => _categories = categories);
        unawaited(ResponseCache.write('categories_$_zoneKey', data));
        // Warm the tile images in the background; don't hold the grid for them.
        unawaited(_precacheImages(categories.map((c) => c.image)));
      }
    } catch (e) {
      debugPrint('Services API error: $e');
    } finally {
      if (mounted) setState(() => _isLoadingCategories = false);
    }
  }

  Future<void> _fetchPopularServices() async {
    try {
      final response = await _apiService.get('/customer/services/popular');
      if (response.statusCode == 200 && response.data['is_success'] == true) {
        final data = response.data['data'] as Map<String, dynamic>;
        final popularServices =
            (data['popularServices'] as List<dynamic>? ?? [])
                .map((e) => PopularService.fromJson(e as Map<String, dynamic>))
                .toList();
        setState(() => _popularServices = popularServices);
        unawaited(ResponseCache.write('popular_$_zoneKey', data));
      }
    } catch (e) {
      debugPrint('Popular services API error: $e');
    } finally {
      if (mounted) setState(() => _isLoadingPopularServices = false);
    }
  }

  /// Opens the providers list directly. The providers endpoint is scoped to
  /// a single category, so generic "browse everything" entry points (hero
  /// button, promo banner, the CTA card) default to the first fetched
  /// category. If categories haven't loaded yet (or none exist), this
  /// no-ops with a toast rather than opening a screen with no category to
  /// fetch against.
  ///
  /// Unlike [_openCategory], this skips the mandatory filter-sheet,
  /// sub-category-sheet and order-type-sheet detours entirely — those all
  /// belong to whichever specific category/sub-category the user picked,
  /// which is meaningless for this generic "browse everything" entry point
  /// since the category here was picked arbitrarily, not by the user. So
  /// this lands straight on [ProvidersScreen] in
  /// [ProvidersScreen.showAllUnfiltered] mode, which lists every provider
  /// for that category — already scoped server-side to [ProvidersResult]'s
  /// radius — sorted so providers available right now come first.
  void _openProviders(BuildContext context) {
    if (_categories.isEmpty) {
      showAppToast(context, AppLocalizations.of(context).noCategoriesFound);
      return;
    }
    final category = _categories.first;
    AppStateScope.of(
      context,
    ).selectCategory(category.id, category.categoryName);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ProvidersScreen(categoryId: category.id, showAllUnfiltered: true),
      ),
    );
  }

  /// Opens the category/sub-category search screen — searches entirely
  /// client-side across whatever's already loaded here ([_categories] +
  /// [_popularServices]), since there's no backend endpoint that returns a
  /// full category+subcategory tree in one call. Picking a result runs the
  /// exact same flow as tapping that same entry on the Explore Services
  /// grid or Popular Services list.
  void _openSearch(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ServiceSearchScreen(
          categories: _categories,
          popularServices: _popularServices,
          onSelectCategory: (category) => _openCategory(context, category),
          onSelectPopularService: (service) =>
              _openPopularService(context, service),
        ),
      ),
    );
  }

  /// Tapping a category runs a mandatory filter-selection step before
  /// landing on the provider list:
  ///  1. Fetch `/customer/services/:categoryId/providers` once, unfiltered,
  ///     to get `serviceFilters` (and an initial provider list, which is
  ///     discarded here — [ProvidersScreen] re-fetches with whatever filter
  ///     ends up chosen).
  ///  2. Show the filter sheet, if any filters exist. Dismissing it without
  ///     picking one (X, tap-outside, back) cancels the whole flow — the
  ///     user stays on Home, no provider list opens. Skipped entirely (not
  ///     shown, not required) when there are no filters to choose from.
  ///  3. Push [ProvidersScreen], which itself shows the (also mandatory)
  ///     sub-category sheet once it has loaded — see that screen for why
  ///     sub-category selection happens there rather than here.
  Future<void> _openCategory(
    BuildContext context,
    ServiceCategory category,
  ) async {
    final state = AppStateScope.of(context);
    state.selectCategory(category.id, category.categoryName);

    final navigator = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    ProvidersResult? result;
    try {
      // Waits for any zone lookup already in flight (e.g. right after an
      // address change on this screen's header — see
      // `AppState.selectAddress`) so this preliminary filters-only fetch
      // carries `zone_id` too, not just the one `ProvidersScreen` makes
      // after it's pushed.
      if (state.zoneId == null && state.zoneLoadFuture != null) {
        await state.zoneLoadFuture;
      }
      debugPrint("zoneId: ${state.zoneId}");
      if (!context.mounted) return;
      final response = await _apiService.get(
        '/customer/services/${category.id}/providers',
        queryParameters: {'zone_id': state.zoneId},
      );
      if (response.statusCode == 200 && response.data['is_success'] == true) {
        result = ProvidersResult.fromJson(
          response.data['data'] as Map<String, dynamic>,
        );
      }
    } catch (e) {
      debugPrint('Providers API error: $e');
    }
    if (!context.mounted) return;
    navigator.pop(); // dismiss the loading dialog

    int? filterId;
    final filters = result?.serviceFilters ?? const [];
    if (filters.isNotEmpty) {
      if (!context.mounted) return;
      final filter = await showFilterSheet(context, filters: filters);
      if (filter == null) return; // dismissed without picking — cancel
      filterId = filter.id;
    }

    if (!context.mounted) return;
    navigator.push(
      MaterialPageRoute(
        builder: (_) =>
            ProvidersScreen(categoryId: category.id, initialFilterId: filterId),
      ),
    );
  }

  /// Popular Services entries are either a top-level category or a
  /// sub-category (`parentId` tells which) — see [PopularService.isTopLevel].
  /// A top-level entry runs the exact same filter → providers flow as an
  /// Explore Services tile. A sub-category entry already names both its
  /// owning category (`parentId`) and itself, so it skips category-level
  /// browsing (and the mandatory sub-category prompt) entirely and lands
  /// straight on that sub-category's provider list.
  void _openPopularService(BuildContext context, PopularService service) {
    if (service.isTopLevel) {
      _openCategory(
        context,
        ServiceCategory(id: service.id, categoryName: service.categoryName),
      );
      return;
    }
    final state = AppStateScope.of(context);
    state.selectCategory(service.parentId!, service.categoryName);
    state.selectSub(service.id, service.categoryName);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProvidersScreen(
          categoryId: service.parentId!,
          initialSubCategoryId: service.id,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = AppStateScope.of(context);
    final selectedAddress = state.selectedAddress;
    // Picking a saved address re-resolves the zone for its own coordinates
    // (see `AppState.selectAddress`), so once that lands this shows
    // "zone:zoneName" the same as the live-GPS case does; until it resolves
    // (or if it fails), falls back to the full address line so the header
    // isn't blank. With no address selected, shows the zone from
    // `GET /customer/zone` (resolved once on app launch — see
    // `AppState.loadZone`), falling back to the reverse-geocoded device
    // address while that's still resolving.
    final displayAddress = selectedAddress != null
        ? (state.zoneName != null
              ? 'zone:${state.zoneName}'
              : selectedAddress.line.replaceAll('\n', ' '))
        : (state.zoneName != null ? 'zone:${state.zoneName}' : _currentAddress);
    // First load: show the whole page as skeleton until /customer/home lands.
    final showSkeleton = _isLoading && _homeData == null;
    return Container(
      color: AppColors.homeBg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (showSkeleton)
            const HomeSkeleton()
          else
            RefreshIndicator(
              color: AppColors.green,
              onRefresh: _refreshDashboard,
              child: ListView(
                controller: _scrollController,
                padding: EdgeInsets.zero,
                children: [
                  // Banner runs full-bleed from the top; the transparent header is
                  // pinned over it (below) so the banner scrolls up behind it.
                  _BannerArea(
                    sliders: _homeData?.homeSliders ?? const [],
                    isLoadingSliders: _isLoading,
                    onTapSearch: () => _openSearch(context),
                  ),
                  const SizedBox(height: 20),

                  // ── Quick Actions ────────────────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 17),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SectionHead(title: l10n.quickActions),
                        Row(
                          children: [
                            _QuickAction(
                              icon: FontAwesomeIcons.receipt,
                              label: l10n.myOrders,
                              onTap: () => AppShell.goToTab(context, 1),
                            ),
                            _QuickAction(
                              icon: FontAwesomeIcons.locationCrosshairs,
                              label: l10n.trackOrder,
                              badgeCount: _inProgressOrderCount,
                              onTap: () => OrdersScreen.openWithFilter(
                                context,
                                OrderFilter.inProgress,
                              ),
                            ),
                            _QuickAction(
                              icon: FontAwesomeIcons.gavel,
                              label: l10n.postBid,
                              onTap: () => AppShell.goToTab(context, 2),
                            ),
                            _QuickAction(
                              icon: FontAwesomeIcons.bell,
                              label: l10n.alerts,
                              onTap: () => AppShell.goToTab(context, 3),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // ── Explore Services ────────────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 17),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SectionHead(
                          title: l10n.exploreServices,
                          actionLabel: l10n.viewAll,
                          onAction: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => AllCategoriesScreen(
                                categories: _categories,
                                onCategoryTap: (cat) =>
                                    _openCategory(context, cat),
                              ),
                            ),
                          ),
                        ),
                        if (_isLoadingCategories)
                          const SkeletonCategoryGrid()
                        else if (_categories.isEmpty)
                          SizedBox(
                            width: double.infinity,
                            child: EmptyStateCard(
                              title: l10n.noCategoriesFound,
                              padding: const EdgeInsets.symmetric(vertical: 24),
                            ),
                          )
                        else
                          Builder(
                            builder: (context) {
                              final showMoreTile =
                                  _categories.length > _maxVisibleCategories;
                              final visibleCount = showMoreTile
                                  ? _maxVisibleCategories
                                  : _categories.length;
                              final itemCount =
                                  visibleCount + (showMoreTile ? 1 : 0);
                              return GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: itemCount,
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 4,
                                      mainAxisSpacing: 6,
                                      crossAxisSpacing: 9,
                                      childAspectRatio: 0.72,
                                    ),
                                itemBuilder: (_, i) {
                                  if (showMoreTile && i == visibleCount) {
                                    return CategoryTile(
                                      label: l10n.moreServices,
                                      tint: const Color(0xFFEFF2F6),
                                      iconWidget: const Icon(
                                        Icons.grid_view_rounded,
                                        size: 28,
                                        color: AppColors.muted,
                                      ),
                                      onTap: () => Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => AllCategoriesScreen(
                                            categories: _categories,
                                            onCategoryTap: (cat) =>
                                                _openCategory(context, cat),
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                  final cat = _categories[i];
                                  return CategoryTile(
                                    iconUrl: cat.image,
                                    localIconAsset: localCategoryIconFor(
                                      cat.categoryName,
                                    ),
                                    label: cat.categoryName,
                                    tint:
                                        categoryTintPalette[i %
                                            categoryTintPalette.length],
                                    onTap: () => _openCategory(context, cat),
                                  );
                                },
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // ── Special offer banner ────────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 17),
                    child: (_homeData?.banners ?? const []).isNotEmpty
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: HomeImageCarousel(
                              slides: _homeData!.banners,
                              aspectRatio: 16 / 9,
                              onTap: (banner) =>
                                  _openHomeImage(context, banner),
                            ),
                          )
                        : _SpecialOfferBanner(
                            onTap: () => _openProviders(context),
                          ),
                  ),
                  const SizedBox(height: 20),

                  // ── Popular Services ─────────────────────────────────────────
                  if (_isLoadingPopularServices || _popularServices.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 17),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SectionHead(title: l10n.popularServices),
                          if (_isLoadingPopularServices)
                            const SkeletonCategoryGrid(count: 4)
                          else
                            GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: _popularServices.length,
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 4,
                                    mainAxisSpacing: 6,
                                    crossAxisSpacing: 9,
                                    childAspectRatio: 0.72,
                                  ),
                              itemBuilder: (_, i) {
                                final service = _popularServices[i];
                                return CategoryTile(
                                  iconUrl: service.image,
                                  localIconAsset: localCategoryIconFor(
                                    service.categoryName,
                                  ),
                                  label: service.categoryName,
                                  tint:
                                      categoryTintPalette[i %
                                          categoryTintPalette.length],
                                  onTap: () =>
                                      _openPopularService(context, service),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  if (_isLoadingPopularServices || _popularServices.isNotEmpty)
                    const SizedBox(height: 14),

                  // ── Why customers choose HelpFourU ──────────────────────────
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 17),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SectionHead(title: l10n.whyChooseHelpFourU),
                        _Recommendation(
                          icon: FontAwesomeIcons.circleCheck,
                          title: l10n.verifiedProfessionalsTitle,
                          body: l10n.verifiedProfessionalsBody,
                        ),
                        _Recommendation(
                          icon: FontAwesomeIcons.solidStar,
                          title: l10n.realRatingsTitle,
                          body: l10n.realRatingsBody,
                        ),
                        _Recommendation(
                          icon: FontAwesomeIcons.indianRupeeSign,
                          title: l10n.transparentPricingTitle,
                          body: l10n.transparentPricingBody,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // ── Browse providers CTA ─────────────────────────────────────
                  // There is no "top rated near you" endpoint yet (no geo-matching
                  // on the backend), so rather than ship fake provider names/data
                  // this section is a simple CTA into the full providers list.
                  // Styled with the app's signature brand gradient (rather than a
                  // plain white card like the rest of Home) so it reads as its own
                  // distinct "browse everything" entry point, not just another
                  // list item.
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 17),
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        onTap: () => _openProviders(context),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            gradient: AppGradients.brand,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x332563EB),
                                blurRadius: 16,
                                offset: Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 46,
                                height: 46,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                child: const FaIcon(
                                  FontAwesomeIcons.userGroup,
                                  size: 19,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l10n.browseAllProviders,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      l10n.browseProvidersBody,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.white.withValues(
                                          alpha: 0.85,
                                        ),
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.18),
                                  shape: BoxShape.circle,
                                ),
                                child: const FaIcon(
                                  FontAwesomeIcons.chevronRight,
                                  size: 12,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),

                  // ── Bidding banner ──────────────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(17, 0, 17, 20),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: AppGradients.banner,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.cantFindProfessional,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  l10n.publishRequirementBanner,
                                  style: const TextStyle(
                                    color: Color(0xD9FFFFFF),
                                    fontSize: 11,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          ElevatedButton(
                            onPressed: () => AppShell.goToTab(context, 2),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: AppColors.blueDark,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                            child: Text(
                              l10n.startBidding,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ── Gallery ──────────────────────────────────────────────────
                  if ((_homeData?.gallery.isNotEmpty ?? false))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(17, 0, 17, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SectionHead(title: l10n.gallery),
                          HomeGalleryGrid(
                            images: _homeData!.gallery,
                            onTap: (image) => _openHomeImage(context, image),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _Header(
              solid: _headerSolid,
              hasSliders: (_homeData?.homeSliders ?? const []).isNotEmpty,
              user: _currentUser,
              // Blank (not "not available") until the lookup has finished.
              address: displayAddress ?? (_addressLoaded ? null : ''),
              onTapSearch: () => _openSearch(context),
              onTapLocation: () async {
                await showLocationPickerSheet(context);
                if (mounted) _loadCurrentAddress();
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Handles a tap on an API-driven home image (slider, banner or gallery
/// item) — surfaces the redirect URL if one is set, otherwise no-ops.
void _openHomeImage(BuildContext context, HomeImage image) {
  if (image.redirectUrl == null || image.redirectUrl!.isEmpty) return;
  showAppToast(
    context,
    AppLocalizations.of(context).openingLink(image.redirectUrl!),
  );
}

class _Header extends StatelessWidget {
  const _Header({
    this.solid = false,
    this.hasSliders = true,
    this.user,
    this.address,
    this.onTapSearch,
    this.onTapLocation,
  });

  final bool solid;

  /// Whether `_BannerArea` behind this header has a real slider image to
  /// show, as opposed to `_FallbackHeroCard` — see [showGradient] in
  /// [build] for why this matters.
  final bool hasSliders;
  final CurrentUser? user;
  final String? address;
  final VoidCallback? onTapSearch;

  /// Opens the Blinkit-style location picker (current location + saved
  /// addresses + add new) — see `showLocationPickerSheet`.
  final VoidCallback? onTapLocation;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // This header's text/icons are white with only a drop shadow for
    // contrast — normally fine while unscrolled since a home slider image
    // shows through from behind, but with no sliders loaded at all (e.g.
    // the zone-unavailable empty dashboard) there's nothing there and it
    // reads as white-on-white. [showGradient] covers that one case without
    // always painting an opaque background here, which would otherwise
    // permanently crop the top of every real slider image (this header is
    // absolutely positioned over the banner, see the `Positioned` in
    // `_HomeScreenState.build`).
    final showGradient = solid || !hasSliders;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      decoration: showGradient
          ? BoxDecoration(
              gradient: AppGradients.hero,
              borderRadius: solid
                  ? const BorderRadius.vertical(bottom: Radius.circular(24))
                  : null,
            )
          : null,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: onTapLocation,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            size: 18,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.yourLocation,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                    shadows: [
                                      Shadow(
                                        color: Color(0x99000000),
                                        blurRadius: 8,
                                        offset: Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        address ?? l10n.locationNotAvailable,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                          shadows: [
                                            Shadow(
                                              color: Color(0x99000000),
                                              blurRadius: 8,
                                              offset: Offset(0, 1),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => AppShell.goToTab(context, 3),
                    child: Container(
                      width: 38,
                      height: 38,
                      margin: const EdgeInsets.only(left: 8),
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: const Color(0x33FFFFFF),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: Colors.white54),
                      ),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                        child: const Center(
                          child: Icon(
                            Icons.notifications_none_rounded,
                            size: 19,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => AppShell.goToTab(context, 4),
                    child: Container(
                      width: 38,
                      height: 38,
                      margin: const EdgeInsets.only(left: 8),
                      alignment: Alignment.center,
                      clipBehavior: Clip.antiAlias,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: user?.photoUrl != null
                          ? CachedNetworkImage(
                              fadeInDuration: Duration.zero,
                              placeholder: (context, url) =>
                                  const SkeletonBox(),
                              imageUrl: user!.photoUrl!,
                              width: 38,
                              height: 38,
                              fit: BoxFit.cover,
                              errorWidget: (context, url, error) => Text(
                                user!.initials,
                                style: const TextStyle(
                                  color: AppColors.greenDark,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                ),
                              ),
                            )
                          : Text(
                              user?.initials ?? '?',
                              style: const TextStyle(
                                color: AppColors.greenDark,
                                fontWeight: FontWeight.w800,
                                fontSize: 12.5,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
              // Search bar collapses away once the header is solid (scrolled).
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                alignment: Alignment.topCenter,
                child: solid
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                            child: Material(
                              color: const Color(0x33FFFFFF),
                              borderRadius: BorderRadius.circular(14),
                              child: InkWell(
                                onTap: onTapSearch,
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 14,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: Colors.white70),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.search,
                                        size: 19,
                                        color: Colors.white70,
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: AnimatedSearchHint(
                                          hints: [
                                            l10n.searchHintCategory,
                                            l10n.searchHintSubCategory,
                                            l10n.searchHintAcInstallation,
                                            l10n.searchHintCarpenter,
                                          ],
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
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
}

/// Full-width top banner. Sits at the very top of the dashboard list, behind
/// the transparent [_Header].
class _BannerArea extends StatelessWidget {
  const _BannerArea({
    required this.sliders,
    required this.isLoadingSliders,
    this.onTapSearch,
  });

  final List<HomeImage> sliders;
  final bool isLoadingSliders;
  final VoidCallback? onTapSearch;

  @override
  Widget build(BuildContext context) {
    final Widget content;
    if (isLoadingSliders) {
      content = const HomeSliderSkeleton();
    } else if (sliders.isNotEmpty) {
      content = HomeImageCarousel(
        slides: sliders,
        onTap: (slide) => _openHomeImage(context, slide),
      );
    } else {
      // Pushed down so the card sits below the header's location + search rows.
      content = Padding(
        padding: EdgeInsets.fromLTRB(
          17,
          MediaQuery.paddingOf(context).top + 150,
          17,
          20,
        ),
        child: _FallbackHeroCard(onTap: onTapSearch),
      );
    }
    return content;
  }
}

/// Static hero card shown in place of the API slider when there are no home
/// sliders to display.
class _FallbackHeroCard extends StatelessWidget {
  const _FallbackHeroCard({this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        // This card's text/icons are white, meant to sit on a colored
        // background — normally that's whatever home slider image is
        // showing, but this fallback only appears when there are *no*
        // sliders to show at all, so it needs its own gradient fill
        // rather than relying on something else behind it (previously
        // just a near-transparent white tint, which left the white text
        // almost invisible against the plain page background whenever
        // nothing else happened to be colorful here — e.g. the "no
        // service zone" empty-dashboard state).
        decoration: const BoxDecoration(gradient: AppGradients.hero),
        child: Stack(
          children: [
            Positioned(
              right: -55,
              top: -55,
              child: Container(
                width: 145,
                height: 145,
                decoration: const BoxDecoration(
                  color: Color(0x1AFFFFFF),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(17),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.heroEyebrow,
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                      color: Color(0xCCFFFFFF),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    l10n.heroTitle,
                    style: const TextStyle(
                      fontSize: 21,
                      height: 1.18,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    l10n.heroBody,
                    style: const TextStyle(
                      fontSize: 11.5,
                      height: 1.45,
                      color: Color(0xDBFFFFFF),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _HeroButton(
                    label: l10n.findAProfessional,
                    trailing: FontAwesomeIcons.arrowRight,
                    onTap: onTap,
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

class _HeroButton extends StatelessWidget {
  const _HeroButton({required this.label, this.onTap, this.trailing});
  final String label;
  final VoidCallback? onTap;
  final FaIconData? trailing;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(9)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: AppColors.blueDark,
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 6),
                FaIcon(trailing, size: 10, color: AppColors.blueDark),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    this.onTap,
    this.badgeCount = 0,
  });
  final FaIconData icon;
  final String label;
  final VoidCallback? onTap;

  /// Shown as a small count bubble on the icon's top-right; `0` renders no
  /// badge at all. Counts above 9 display as "9+" so the bubble stays
  /// circular at this tile's size.
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3.5),
        child: AspectRatio(
          aspectRatio: 1,
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.line),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0A143250),
                      blurRadius: 12,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        FaIcon(icon, size: 24, color: AppColors.blueDark),
                        if (badgeCount > 0)
                          Positioned(
                            top: -5,
                            right: -9,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              constraints: const BoxConstraints(minWidth: 14),
                              decoration: BoxDecoration(
                                color: AppColors.danger,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.white),
                              ),
                              child: Text(
                                badgeCount > 9 ? '9+' : '$badgeCount',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 8,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF53667C),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SpecialOfferBanner extends StatelessWidget {
  const _SpecialOfferBanner({this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(17),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(17),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: AppGradients.banner,
            borderRadius: BorderRadius.circular(17),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.specialOfferLabel,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xE6FFFFFF),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.flatOffFirstBooking,
                      style: const TextStyle(
                        fontSize: 17,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _HeroButton(
                      label: l10n.bookNow,
                      trailing: FontAwesomeIcons.arrowRight,
                      onTap: onTap,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const FaIcon(
                FontAwesomeIcons.sprayCanSparkles,
                size: 44,
                color: Color(0x59FFFFFF),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Recommendation extends StatelessWidget {
  const _Recommendation({
    required this.icon,
    required this.title,
    required this.body,
  });
  final FaIconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(11),
      margin: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            width: 43,
            height: 43,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.iceBlue,
              borderRadius: BorderRadius.circular(13),
            ),
            child: FaIcon(icon, size: 17, color: AppColors.blue),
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
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  body,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.muted,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
