import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'brand.dart';
import 'customers_page.dart';
import 'food_page.dart';
import 'format.dart';
import 'fullscreen_frame.dart';
import 'history_page.dart';
import 'home_page.dart';
import 'models/user.dart';
import 'order_dialog.dart';
import 'reports_page.dart';
import 'services/auth_service.dart';
import 'services/window_control.dart';
import 'settings_manager.dart';
import 'settings_screen.dart';
import 'station_page.dart';
import 'users_page.dart';
import 'widgets.dart';

enum _Page { home, stations, food, customers, history, users, reports }

/// The main window of a signed-in user: top bar, current page and the
/// sliding panel of ongoing orders.
class CashScreen extends StatefulWidget {
  final User user;

  const CashScreen({super.key, required this.user});

  @override
  State<CashScreen> createState() => _CashScreenState();
}

class _CashScreenState extends State<CashScreen> {
  static const double _tabWidth = 55;
  static const double _panelWidth = 320;

  late final AppState _state = AppState(role: widget.user.role);
  final _orderSearch = TextEditingController();

  _Page _page = _Page.home;
  StationKind _kind = StationKind.pc;
  String? _room;
  bool _ordersOpen = false;
  bool _settingsOpen = false;

  late final Timer _afkTimer;
  DateTime _lastActivity = DateTime.now();
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    _state.ensureOrdersLoaded();
    // Global, so that work inside dialogs counts as activity too.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    HardwareKeyboard.instance.addHandler(_onKey);
    _afkTimer = Timer.periodic(const Duration(seconds: 1), (_) => _checkAfk());
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _afkTimer.cancel();
    _orderSearch.dispose();
    _state.dispose();
    super.dispose();
  }

  void _onPointer(PointerEvent _) => _lastActivity = DateTime.now();

  bool _onKey(KeyEvent _) {
    _lastActivity = DateTime.now();
    return false;
  }

  void _checkAfk() {
    if (!SettingsManager.afkEnabled) return;
    if (DateTime.now().difference(_lastActivity).inMinutes >=
        SettingsManager.afkMinutes) {
      _lock();
    }
  }

  /// Signs out and shows the lock screen.
  void _lock() {
    if (_signingOut) return;
    _signingOut = true;
    AuthService.logout();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const FullscreenFrame()),
      (route) => false,
    );
  }

  void _open(_Page page) {
    if (page == _Page.home) _state.refreshAll();
    setState(() => _page = page);
  }

  void _openStations(StationKind kind, [String? room]) => setState(() {
    _page = _Page.stations;
    _kind = kind;
    _room = room;
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: LayoutBuilder(
      builder: (context, c) {
        // A minimized window is almost nothing: do not lay out into it.
        if (c.maxHeight < 60 || c.maxWidth < 120) return const SizedBox();
        return Column(
          children: [
            SizedBox(
              height: c.maxHeight < 240 ? c.maxHeight / 2 : 120,
              child: _topBar(),
            ),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(right: _tabWidth, child: _currentPage()),
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: 0,
                    width: _tabWidth,
                    child: _ordersTab(),
                  ),
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOut,
                    top: 0,
                    bottom: 0,
                    right: _ordersOpen ? 0 : -_panelWidth,
                    width: _panelWidth,
                    child: MouseRegion(
                      onExit: (_) => setState(() => _ordersOpen = false),
                      child: Container(
                        color: const Color(0xFF121212),
                        padding: const EdgeInsets.all(12),
                        child: _ordersPanel(),
                      ),
                    ),
                  ),
                  if (_settingsOpen) _settingsPopup(),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _currentPage() => switch (_page) {
    _Page.home => HomePage(
      appState: _state,
      onOpenStations: _openStations,
      onOpenFood: () => _open(_Page.food),
    ),
    _Page.stations => StationPage(
      key: ValueKey((_kind, _room)),
      appState: _state,
      kind: _kind,
      initialRoom: _room,
    ),
    _Page.food => FoodPage(appState: _state),
    _Page.customers => CustomersPage(appState: _state),
    _Page.history => HistoryPage(appState: _state),
    _Page.users => const UsersPage(),
    _Page.reports => const ReportsPage(),
  };

  Widget _settingsPopup() => Positioned(
    top: 20,
    right: 60,
    child: Container(
      width: 300,
      constraints: BoxConstraints(
        maxHeight: (MediaQuery.sizeOf(context).height - 160).clamp(120, 600),
      ),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF121218),
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 12)],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          child: SettingsScreen(
            onClose: () => setState(() => _settingsOpen = false),
          ),
        ),
      ),
    ),
  );

  // ------------------------------------------------------------------ Orders

  Widget _ordersTab() => MouseRegion(
    onEnter: (_) => setState(() => _ordersOpen = true),
    child: GestureDetector(
      onTap: () => setState(() => _ordersOpen = true),
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF17171F),
          border: Border(left: BorderSide(color: Colors.white12)),
        ),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.receipt_long, color: Colors.white70, size: 28),
            SizedBox(height: 10),
            RotatedBox(
              quarterTurns: 3,
              child: Text(
                'ORDERS',
                style: TextStyle(
                  color: Colors.white70,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _ordersPanel() => EverySecond(
    builder: (context) => ListenableBuilder(
      listenable: _state,
      builder: (context, _) {
        final q = _orderSearch.text.trim().toLowerCase();
        final orders = _state.orders
            .where(
              (o) =>
                  o.isOpen &&
                  (o.customerName.toLowerCase().contains(q) ||
                      o.customerPhone.toLowerCase().contains(q)),
            )
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 10),
            const Text(
              'Ongoing Orders',
              style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Unpaid: ${orders.length}',
              style: const TextStyle(
                color: Colors.white70,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            SearchField(
              controller: _orderSearch,
              hint: 'Search (name / phone)...',
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: orders.isEmpty
                  ? const Center(
                      child: Text(
                        'No ongoing orders.',
                        style: TextStyle(color: Colors.white70, fontSize: 16),
                      ),
                    )
                  : ListView.builder(
                      itemCount: orders.length,
                      itemBuilder: (context, i) => _orderCard(orders[i]),
                    ),
            ),
          ],
        );
      },
    ),
  );

  Widget _orderCard(Order o) {
    final running = _state.sessionsOfCustomer(o.customerId);
    final kinds = {
      for (final s in running) _state.stationOf(s)?.kind,
      for (final l in o.lines) l.stationKind,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => showOrderDialog(context, _state, o.id),
        child: Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.person, color: Colors.white70, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      o.customerName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    fmtElapsed(o.createdAt),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (o.customerPhone.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 26, top: 2),
                  child: Text(
                    o.customerPhone,
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(left: 26, top: 6),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final kind in StationKind.values)
                      if (kinds.contains(kind))
                        Icon(kind.icon, color: kind.color, size: 16),
                    if (o.lines.any((l) => l.isProduct))
                      const Icon(
                        Icons.restaurant,
                        color: Colors.white70,
                        size: 16,
                      ),
                  ],
                ),
              ),
              for (final s in running)
                Padding(
                  padding: const EdgeInsets.only(left: 26, top: 4),
                  child: Text(
                    '${_state.stationNameOf(s)} • ${fmtElapsed(s.startedAt)}',
                    style: TextStyle(
                      color: _state.stationOf(s)?.kind.color,
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              const SizedBox(height: 6),
              Text.rich(
                TextSpan(
                  text:
                      '${o.itemsCount} ${o.itemsCount == 1 ? 'item' : 'items'}   ',
                  style: const TextStyle(color: Colors.white70),
                  children: [
                    TextSpan(
                      text: fmtMoney(o.finalTotal),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ----------------------------------------------------------------- Top bar

  Widget _topBar() => Stack(
    children: [
      const Positioned.fill(child: BrandBackdrop()),
      const Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: Divider(height: 1, color: Colors.white12),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          children: [
            _group(Alignment.centerLeft, [
              _button('Sign out', Icons.arrow_back, _lock),
              InkWell(
                customBorder: const CircleBorder(),
                onTap: () => _open(_Page.home),
                child: const Tooltip(
                  message: 'Home',
                  child: BrandLogo(size: 100),
                ),
              ),
              const SizedBox(width: 12),
              if (_state.isCurrentUserAdmin) ...[
                _button(
                  'Users',
                  Icons.manage_accounts,
                  () => _open(_Page.users),
                  active: _page == _Page.users,
                ),
                _button(
                  'Reports & cash',
                  Icons.bar_chart,
                  () => _open(_Page.reports),
                  active: _page == _Page.reports,
                ),
              ],
              _button(
                'Customers',
                Icons.people,
                () => _open(_Page.customers),
                active: _page == _Page.customers,
              ),
              _button(
                'History',
                Icons.history,
                () => _open(_Page.history),
                active: _page == _Page.history,
              ),
            ]),
            _group(Alignment.center, [
              for (final kind in StationKind.values)
                _button(
                  kind.label,
                  kind.icon,
                  () => _openStations(kind),
                  color: kind.color,
                  active: _page == _Page.stations && _kind == kind,
                ),
              _button(
                'Food & Drinks',
                Icons.restaurant,
                () => _open(_Page.food),
                color: Colors.orangeAccent,
                active: _page == _Page.food,
              ),
            ]),
            _group(Alignment.centerRight, [
              const _Clock(),
              const SizedBox(width: 14),
              _button(
                'Settings',
                Icons.settings,
                () => setState(() => _settingsOpen = !_settingsOpen),
                active: _settingsOpen,
              ),
              if (!SettingsManager.isFullscreen)
                _button('Minimize', Icons.minimize, WindowControl.minimize),
              _button(
                'Close',
                Icons.close,
                WindowControl.requestClose,
                hover: Colors.redAccent,
              ),
            ]),
          ],
        ),
      ),
    ],
  );

  /// A third of the top bar; shrinks its buttons when the window is narrow.
  Widget _group(Alignment alignment, List<Widget> children) => Expanded(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    ),
  );

  Widget _button(
    String label,
    IconData icon,
    VoidCallback onTap, {
    Color color = Colors.white,
    Color? hover,
    bool active = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: IconButton(
      tooltip: label,
      onPressed: onTap,
      iconSize: 40,
      padding: const EdgeInsets.all(18),
      style: IconButton.styleFrom(
        foregroundColor: color,
        backgroundColor: active ? color.withValues(alpha: .18) : null,
        hoverColor: hover ?? color.withValues(alpha: .22),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      icon: Icon(icon),
    ),
  );
}

class _Clock extends StatelessWidget {
  const _Clock();

  @override
  Widget build(BuildContext context) => EverySecond(
    builder: (context) {
      return Text(
        fmtClock(DateTime.now()),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 48,
          fontWeight: FontWeight.bold,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      );
    },
  );
}
