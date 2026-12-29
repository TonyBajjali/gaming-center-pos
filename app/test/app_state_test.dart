import 'package:flutter_test/flutter_test.dart';
import 'package:gaming_center_pos/app_state.dart';

import 'fake_api.dart';

void main() {
  late Center center;
  setUp(() => center = Center());

  Future<AppState> load([UserRole role = UserRole.worker]) async {
    final state = AppState(role: role);
    await Future.wait([state.ensureOrdersLoaded(), state.ensureFoodsLoaded()]);
    return state;
  }

  Station station(AppState s, StationKind kind) => s.stations(kind).single;

  test('loading asks for each list once, also when called twice', () async {
    final api = center.serve();
    final state = AppState();
    await Future.wait([state.ensureOrdersLoaded(), state.ensureOrdersLoaded()]);
    expect(api.sent.map((s) => '$s').toSet().length, api.sent.length);
    expect(state.orders, hasLength(2));
  });

  test('deleted stations and products are not offered', () async {
    center.serve();
    final state = await load();
    expect(state.stations(StationKind.pc).map((s) => s.name), ['PC 01']);
    expect(state.foods.map((f) => f.name), ['Cola']);
  });

  group('starting a session', () {
    test('needs a customer and a free place', () async {
      final api = center.serve();
      final state = await load();
      final pc = station(state, StationKind.pc);
      expect(await state.startSession(pc), 'Select a customer first.');
      state.selectCustomer(state.customerById('1'));
      expect(await state.startSession(pc), 'PC 01 is already in use.');
      state.selectCustomer(state.customerById('2'));
      expect(await state.startSession(pc), contains('already using'));
      expect(api.writes, isEmpty);
    });

    test('opens the order in the same request and sends UTC', () async {
      final api = center.serve({
        'POST /sessions/start': (s) => {
          'id': 8,
          ...s.body!,
          'price_per_hour': 20,
          'start_time': minutesAgo(10),
          'status': 'running',
        },
      });
      final state = await load();
      state.selectCustomer(state.customerById('1'));
      final start = DateTime.now().subtract(const Duration(minutes: 10));
      expect(
        await state.startSession(
          station(state, StationKind.consoleA),
          startAt: start,
        ),
        isNull,
      );
      expect(api.writes, ['POST /sessions/start']);
      expect(api.last('POST /sessions/start').body, {
        'customer_id': 1,
        'platform_id': 2,
        'open_order': true,
        'start_time': start.toUtc().toIso8601String(),
      });
      expect(state.sessionsOfCustomer('1', StationKind.consoleA), hasLength(1));
      expect(state.sessionsOfCustomer('1', StationKind.pc), isEmpty);
    });
  });

  test('stopping bills in the same request', () async {
    final api = center.serve({
      'POST /sessions/7/stop': (_) => {'id': 7},
    });
    final state = await load();
    expect(await state.stopSession('7'), isNull);
    expect(api.last('POST /sessions/7/stop').body, {'add_to_order': true});
    expect(state.sessionsOfCustomer('2'), isEmpty);
  });

  test('a refused stop keeps the session running and says why', () async {
    center.serve({
      'POST /sessions/7/stop': (_) => const Refusal(409, 'X', 'Not now'),
    });
    final state = await load();
    expect(await state.stopSession('7'), 'Not now');
    expect(state.sessionsOfCustomer('2'), hasLength(1));
  });

  test('a running session keeps its own price', () async {
    center.serve();
    final state = await load();
    expect(state.sessionsOfCustomer('2').single.pricePerHour, 10);
    expect(station(state, StationKind.pc).pricePerHour, 12);
  });

  group('orders', () {
    test('a product goes to the open order of the customer', () async {
      final api = center.serve({'POST /orders/10/add-product': (_) => {}});
      final state = await load();
      expect(
        await state.addFoodToSelectedCustomer(state.foods.single),
        'Select a customer first.',
      );
      state.selectCustomer(state.customerById('1'));
      expect(await state.addFoodToSelectedCustomer(state.foods.single), isNull);
      expect(api.writes, ['POST /orders/10/add-product']);
    });

    test('an order is opened when there is none', () async {
      center.orders.removeLast();
      final api = center.serve({
        'POST /orders/open': (_) => {'id': 12},
        'POST /orders/12/add-product': (_) => {},
      });
      final state = await load();
      state.selectCustomer(state.customerById('1'));
      expect(await state.addFoodToSelectedCustomer(state.foods.single), isNull);
      expect(api.writes, ['POST /orders/open', 'POST /orders/12/add-product']);
    });

    test('missing stock is reported', () async {
      center.serve({
        'POST /orders/10/add-product': (_) =>
            const Refusal(409, 'OUT_OF_STOCK', 'Only 0 left'),
      });
      final state = await load();
      state.selectCustomer(state.customerById('1'));
      expect(
        await state.addFoodToSelectedCustomer(state.foods.single),
        'Only 0 left',
      );
    });

    test(
      'a refused checkout is shown and never repeated without the discount',
      () async {
        final api = center.serve({
          'POST /orders/10/checkout': (_) =>
              const Refusal(400, 'X', 'The discount is too high'),
        });
        final state = await load();
        expect(
          await state.checkoutOrder(
            '10',
            paymentMethod: 'cash',
            amountGiven: 50,
            discount: 2.5,
          ),
          'The discount is too high',
        );
        expect(api.writes, ['POST /orders/10/checkout']);
        expect(api.last('POST /orders/10/checkout').body, {
          'payment_method': 'cash',
          'amount_given': 50.0,
          'discount_amount': 2.5,
        });
        expect(state.orderById('10')!.isOpen, isTrue);
      },
    );

    test('a payment can be undone for 20 minutes', () async {
      center.orders
        ..add(Center.order(20, 1, status: 'paid', closedAt: minutesAgo(19)))
        ..add(Center.order(21, 1, status: 'paid', closedAt: minutesAgo(21)));
      center.serve();
      final state = await load();
      expect(state.undoTimeLeft(state.orderById('20')!), isNotNull);
      expect(state.undoTimeLeft(state.orderById('21')!), isNull);
      expect(state.undoTimeLeft(state.orderById('10')!), isNull);
    });

    test('a deleted station blocks undoing the payment', () async {
      center.serve();
      final state = await load();
      final order = state.orderById('10')!;
      expect(await state.undoBlockReasons(order), isEmpty);
      center.platforms[1]['active'] = false;
      expect(await state.undoBlockReasons(order), [
        'A station on this order was deleted.',
      ]);
    });
  });

  test('things on an open order cannot be deleted', () async {
    final api = center.serve();
    final state = await load(UserRole.admin);
    expect(await state.deleteFood('1'), contains('open order'));
    expect(
      await state.deleteStation(station(state, StationKind.consoleA)),
      contains('open order'),
    );
    expect(api.writes, isEmpty);
  });

  group('customers', () {
    test('a refused edit changes nothing', () async {
      center.serve({
        'PUT /customers/2': (_) =>
            const Refusal(409, 'PHONE', 'Phone is taken'),
      });
      final state = await load();
      expect(
        await state.updateCustomer(
          customerId: '2',
          name: 'New',
          phone: '555-0101',
          notes: '',
        ),
        'Phone is taken',
      );
      expect(state.customerById('2')!.name, 'Sam Sample');
      expect(state.canUndoCustomerEdit(state.customerById('2')!), isFalse);
    });

    test('an edit reaches the orders and can be undone', () async {
      center.serve({
        'PUT /customers/2': (s) => {...center.customers[1], ...s.body!},
      });
      final state = await load();
      expect(
        await state.updateCustomer(
          customerId: '2',
          name: 'New',
          phone: '555-0199',
          notes: 'x',
        ),
        isNull,
      );
      expect(state.orderById('11')!.customerName, 'New');
      expect(await state.undoCustomerEdit('2'), isNull);
      expect(state.customerById('2')!.phone, '555-0102');
      expect(state.canUndoCustomerEdit(state.customerById('2')!), isFalse);
    });

    test(
      'workers may remove only new customers, nobody one with an open order',
      () async {
        center.orders.clear();
        center.serve();
        final worker = await load();
        worker.markCustomerRemovedByMistake('2');
        expect(worker.customers, hasLength(2), reason: 'too old, and playing');
        worker.markCustomerRemovedByMistake('1');
        expect(worker.customers.map((c) => c.id), ['2']);
        worker.undoCustomerRemoval('1');
        expect(worker.customers, hasLength(2));

        final admin = await load(UserRole.admin);
        admin.markCustomerRemovedByMistake('2');
        expect(admin.customers, hasLength(2), reason: 'still playing');
      },
    );
  });

  test('answers that arrive after signing out are ignored', () async {
    center.serve();
    final state = AppState();
    final loading = state.ensureOrdersLoaded();
    state.dispose();
    await loading;
  });
}
