import 'package:flutter/material.dart';
import '../widgets/bottom_nav.dart';
import 'emergency_contacts_screen.dart';
import 'home_screen.dart';
import 'orders_screen.dart';
import 'my_bids_screen.dart';
import 'notifications_screen.dart';
import 'account_screen.dart';

/// Tab host for the five bottom-nav destinations.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  /// Switch the shell's active tab, popping any pushed routes on the way.
  ///
  /// Uses [_instance] rather than `context.findAncestorStateOfType` — that
  /// lookup only succeeds when [context] belongs to a widget that's
  /// actually nested *inside* `AppShell`'s own subtree (e.g. one of the
  /// `IndexedStack` tabs themselves, like `HomeScreen`/`AccountScreen`).
  /// It silently returns `null` for a context from a route pushed on top
  /// of `AppShell` on the shared root `Navigator` (e.g.
  /// `OrderSuccessScreen`, reached via Home -> BookingScreen ->
  /// PaymentScreen) — that route is a *sibling* overlay entry next to
  /// `AppShell`'s route, never a descendant of it, no matter how deep the
  /// push stack goes. [_instance] works from either case.
  static void goToTab(BuildContext context, int index) {
    final shell = _instance;
    if (shell == null) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    shell.setTab(index);
  }

  static _AppShellState? _instance;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  /// Tabs are built on first visit only, so launch doesn't fire every tab's
  /// API calls at once. Once built, IndexedStack keeps them alive.
  final Set<int> _visitedTabs = {0};

  @override
  void initState() {
    super.initState();
    AppShell._instance = this;
  }

  @override
  void dispose() {
    if (AppShell._instance == this) AppShell._instance = null;
    super.dispose();
  }

  void setTab(int index) {
    if (!mounted) return;
    setState(() {
      _index = index;
      _visitedTabs.add(index);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // On any tab but Home, the hardware back button returns to Home
      // instead of exiting the app (or popping whatever's beneath this
      // shell) — only a second back press, now on Home, actually exits.
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        setTab(0);
      },
      child: Scaffold(
        // Body runs under the nav so page content shows through its gaps.
        extendBody: false,
        body: IndexedStack(
          index: _index,
          children: [
            _visitedTabs.contains(0) ? const HomeScreen() : const SizedBox(),
            _visitedTabs.contains(1) ? const OrdersScreen() : const SizedBox(),
            _visitedTabs.contains(2) ? const MyBidsScreen() : const SizedBox(),
            _visitedTabs.contains(3)
                ? const NotificationsScreen()
                : const SizedBox(),
            _visitedTabs.contains(4) ? const AccountScreen() : const SizedBox(),
          ],
        ),
        // Only shown on the Home tab — the other tabs have their own
        // primary actions and don't need a floating emergency shortcut.
        floatingActionButton: _index == 0
            ? GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const EmergencyContactsScreen(),
                  ),
                ),
                child: Container(
                  width: 56,
                  height: 56,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.red.withValues(alpha: 0.9),
                      width: 2,
                    ),
                  ),
                  padding: const EdgeInsets.all(12),
                  child: Image.asset(
                    'assets/icons/categories/siren.png',
                    fit: BoxFit.contain,
                  ),
                ),
              )
            : null,
        bottomNavigationBar: AppBottomNav(
          active: NavTab.values[_index],
          onSelect: (tab) => setTab(NavTab.values.indexOf(tab)),
        ),
      ),
    );
  }
}
