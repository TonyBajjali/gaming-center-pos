import 'package:flutter/material.dart' hide Center;
import 'package:flutter_test/flutter_test.dart';
import 'package:gaming_center_pos/app_state.dart';
import 'package:gaming_center_pos/cash_screen.dart';
import 'package:gaming_center_pos/format.dart';
import 'package:gaming_center_pos/login_screen.dart';
import 'package:gaming_center_pos/models/user.dart';
import 'package:gaming_center_pos/order_dialog.dart';
import 'package:gaming_center_pos/services/api_client.dart';

import 'fake_api.dart';

/// Also finds buttons with an icon, which are a private subclass.
Finder button(String text) => find.ancestor(
  of: find.text(text),
  matching: find.bySubtype<ElevatedButton>(),
);

void main() {
  late Center center;
  setUp(() => center = Center());
  tearDown(ApiClient.clearSession);

  /// The size of a full HD screen.
  Future<void> show(WidgetTester tester, Widget child) async {
    tester.view
      ..physicalSize = const Size(1920, 1080)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: child));
    await tester.pump(const Duration(milliseconds: 100));
  }

  CashScreen screen(UserRole role) => CashScreen(
    user: User(id: 1, name: 'Demo', username: 'demo', role: role),
  );

  testWidgets('workers do not get the administrator pages', (tester) async {
    center.serve();
    await show(tester, screen(UserRole.worker));
    expect(find.byTooltip('Users'), findsNothing);
    expect(find.byTooltip('Reports & cash'), findsNothing);
    expect(find.byTooltip('History'), findsOneWidget);
  });

  testWidgets('the start page shows how busy each zone is', (tester) async {
    center.serve();
    await show(tester, screen(UserRole.admin));
    expect(find.byTooltip('Users'), findsOneWidget);
    expect(find.text('1 / 1'), findsOneWidget, reason: 'PC');
    expect(find.text('FULL'), findsOneWidget);
    expect(find.text('0 / 1'), findsNWidgets(2), reason: 'Console A, VIP 2');
    expect(find.text('EMPTY'), findsNWidgets(2), reason: 'Console B, VIP 1');
  });

  testWidgets('every page opens at common window sizes', (tester) async {
    center.serve({
      'GET /users': (_) => [
        for (final role in ['admin', 'worker'])
          {
            'id': role.length,
            'name': 'Demo',
            'username': role,
            'phone': null,
            'role': role,
            'active': true,
            'created_at': minutesAgo(9),
          },
      ],
      'GET /cash/drawer': (_) => {
        'shift_id': 1,
        'opened_at': minutesAgo(90),
        'opening_balance': 200,
        'cashSales': 50.5,
        'totalIn': 0,
        'totalOut': 10,
        'balance': 240.5,
        'events': [
          {
            'type': 'out',
            'amount': 10,
            'note': 'Milk',
            'created_at': minutesAgo(5),
          },
        ],
      },
      'GET /reports/summary?${Center.last30Days()}': (_) => {
        'orders': 2,
        'gross_sales': 60,
        'discounts': 2.5,
        'net_sales': 57.5,
        'average_order': 28.75,
        'by_day': [
          {'day': fmtDate(DateTime.now()), 'orders': 2, 'net': 57.5},
        ],
        'by_payment_method': [
          {'method': 'cash', 'orders': 2, 'net': 57.5},
        ],
        'by_station_type': [
          {'station_type': 'PC', 'sessions': 2, 'minutes': 130, 'gross': 40},
        ],
        'top_products': [
          {'product_id': 1, 'name': 'Cola', 'quantity': 3, 'gross': 19.5},
        ],
      },
    });
    for (final size in const [Size(1920, 1080), Size(1280, 720)]) {
      await show(tester, screen(UserRole.admin));
      tester.view.physicalSize = size;
      for (final page in [
        'PC',
        'Console A',
        'Console B',
        'VIP',
        'Food & Drinks',
        'Customers',
        'Users',
        'Reports & cash',
        'History',
      ]) {
        await tester.tap(find.byTooltip(page));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull, reason: '$page at $size');
        expect(find.byType(CircularProgressIndicator), findsNothing);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a session is started from the station page', (tester) async {
    final api = center.serve({
      'POST /sessions/start': (s) => {
        'id': 8,
        ...s.body!,
        'price_per_hour': 20,
        'start_time': minutesAgo(0),
        'status': 'running',
      },
    });
    await show(tester, screen(UserRole.worker));
    await tester.tap(find.byTooltip('Console A'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Console A1'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Select a customer first.'), findsOneWidget);

    await tester.tap(find.widgetWithText(ListTile, 'Dana Demo'));
    await tester.pump();
    await tester.tap(find.text('Console A1'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(api.last('POST /sessions/start').body, {
      'customer_id': 1,
      'platform_id': 2,
      'open_order': true,
    });
    expect(find.text('RUNNING (1)'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  group('order dialog', () {
    Future<FakeApi> open(
      WidgetTester tester,
      String id, [
      Map<String, Object? Function(Sent)> writes = const {},
    ]) async {
      final api = center.serve(writes);
      final state = AppState();
      await tester.runAsync(state.ensureOrdersLoaded);
      await show(
        tester,
        Scaffold(
          body: OrderDialog(appState: state, orderId: id),
        ),
      );
      return api;
    }

    ElevatedButton payButton(WidgetTester tester) =>
        tester.widget(button('Mark Paid'));

    testWidgets('takes a cash payment with discount and shows the change', (
      tester,
    ) async {
      final api = await open(tester, '10', {
        'PUT /orders/10': (_) => {},
        'POST /orders/10/checkout': (_) => {},
      });
      await tester.enterText(find.byType(TextField), '2,50');
      await tester.pump();
      expect(find.text('\$40.50'), findsOneWidget);

      await tester.tap(find.text('Mark Paid'));
      await tester.pump(const Duration(milliseconds: 300));
      final confirm = button('Confirm & Mark Paid');
      await tester.enterText(find.byType(TextField).last, '40');
      await tester.pump();
      expect(find.text('Remaining to pay'), findsOneWidget);
      expect(tester.widget<ElevatedButton>(confirm).onPressed, isNull);

      await tester.enterText(find.byType(TextField).last, '50');
      await tester.pump();
      expect(find.text('\$9.50'), findsOneWidget);
      await tester.tap(confirm);
      await tester.pump(const Duration(milliseconds: 500));
      expect(api.last('POST /orders/10/checkout').body, {
        'payment_method': 'cash',
        'amount_given': 50.0,
        'discount_amount': 2.5,
      });
      expect(api.writes, [
        'POST /orders/10/checkout',
      ], reason: 'the pending discount is sent with the checkout only');
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('refuses a discount above the total or without a number', (
      tester,
    ) async {
      final api = await open(tester, '10');
      for (final text in ['44', 'abc']) {
        await tester.enterText(find.byType(TextField), text);
        await tester.pump(const Duration(seconds: 1));
        expect(payButton(tester).onPressed, isNull, reason: text);
      }
      expect(api.writes, isEmpty);
    });

    testWidgets('a discount typed just before closing is saved', (
      tester,
    ) async {
      final api = await open(tester, '10', {'PUT /orders/10': (_) => {}});
      await tester.enterText(find.byType(TextField), '3');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(api.last('PUT /orders/10').body, {'discount': 3.0});
    });

    testWidgets('running sessions must be stopped before removing the order', (
      tester,
    ) async {
      final api = await open(tester, '11');
      await tester.tap(find.textContaining('Added by mistake'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Stop all running sessions'), findsOneWidget);
      expect(api.writes, isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  testWidgets('a failed login shows the reason', (tester) async {
    FakeApi({
      'POST /auth/login': (_) =>
          const Refusal(401, 'BAD', 'Wrong username or password'),
    });
    var signedIn = false;
    await show(
      tester,
      Scaffold(
        body: LoginCard(
          onCancel: () {},
          onLoginSuccess: (_) => signedIn = true,
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'demo');
    await tester.enterText(find.byType(TextField).last, 'wrong');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Wrong username or password'), findsOneWidget);
    expect(signedIn, isFalse);
  });
}
