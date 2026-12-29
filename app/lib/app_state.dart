import 'package:flutter/foundation.dart';

import 'models/models.dart';
import 'services/api_client.dart';

export 'models/models.dart';

/// What the signed-in user sees of the server's data, plus the selected
/// customer and the recycle bin, which exist only here.
///
/// Methods that change something return null on success and otherwise the
/// message to show. The server decides every rule; checks made here only give
/// an earlier answer.
class AppState extends ChangeNotifier {
  AppState({this.role = UserRole.worker});

  final UserRole role;
  bool get isCurrentUserAdmin => role == UserRole.admin;

  static const Duration undoPaidWindow = Duration(minutes: 20);
  static const Duration customerRemoveWindow = Duration(minutes: 20);
  static const Duration undoWindow = Duration(minutes: 20);

  final List<Customer> _customers = [];
  final List<Station> _stations = [];
  final List<StationSession> _sessions = [];
  final List<Order> _orders = [];
  final Map<String, FoodItem> _productsById = {};
  final Map<String, _CustomerEdit> _customerEdits = {};
  Customer? _selectedCustomer;

  final Map<String, Future<void>> _loading = {};
  final Set<String> _loaded = {};
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Requests may still be under way when the user signs out.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  Future<String?> _attempt(
    String fallback,
    Future<void> Function() action,
  ) async {
    try {
      await action();
      return null;
    } catch (e) {
      debugPrint('$fallback ($e)');
      return apiErrorMessage(e, fallback);
    } finally {
      notifyListeners();
    }
  }

  /// Loads [key] once. Callers that arrive meanwhile share the same request.
  Future<void> _ensure(String key, Future<void> Function() load) async {
    if (!_loaded.contains(key)) await _reload(key, load);
  }

  Future<void> _reload(String key, Future<void> Function() load) =>
      _loading[key] ??= () async {
        try {
          await load();
          _loaded.add(key);
        } catch (e) {
          debugPrint('Could not load $key: $e');
        } finally {
          _loading.remove(key);
          notifyListeners();
        }
      }();

  /// Like [_reload], but never satisfied by a request sent before the change
  /// that made the reload necessary.
  Future<void> _refresh(String key, Future<void> Function() load) async {
    await _loading[key];
    await _reload(key, load);
  }

  static Future<List<Map<String, dynamic>>> _list(String path) async =>
      ((await ApiClient.getJson(path)) as List).cast<Map<String, dynamic>>();

  // --------------------------------------------------------------- Customers

  List<Customer> get customers =>
      List.unmodifiable(_customers.where((c) => !c.isRemoved));
  List<Customer> get removedCustomers =>
      List.unmodifiable(_customers.where((c) => c.isRemoved));
  Customer? get selectedCustomer => _selectedCustomer;

  Customer? customerById(String id) {
    for (final c in _customers) {
      if (c.id == id) return c;
    }
    return null;
  }

  Future<void> ensureCustomersLoaded() => _ensure('customers', () async {
    final rows = await _list('/customers');
    _customers
      ..clear()
      ..addAll(rows.map(Customer.fromJson));
  });

  Future<List<Customer>> fetchDeletedCustomers() async =>
      (await _list('/customers/deleted')).map(Customer.fromJson).toList();

  void selectCustomer(Customer? customer) {
    if (customer != null && customer.isRemoved) return;
    _selectedCustomer = customer;
    notifyListeners();
  }

  Future<String?> addCustomer({
    required String name,
    required String phone,
    String notes = '',
  }) => _attempt('The customer could not be added.', () async {
    final json = await ApiClient.postJson('/customers', {
      'name': name.trim(),
      'phone': phone.trim(),
      'notes': notes.trim(),
    });
    _customers.insert(0, Customer.fromJson(json));
  });

  Future<String?> updateCustomer({
    required String customerId,
    required String name,
    required String phone,
    required String notes,
  }) async {
    final customer = customerById(customerId);
    if (customer == null) return 'Customer not found.';
    final before = _CustomerEdit(customer);
    final error = await _saveCustomer(customer, name, phone, notes);
    if (error == null) _customerEdits[customerId] = before;
    return error;
  }

  Future<String?> _saveCustomer(
    Customer customer,
    String name,
    String phone,
    String notes,
  ) => _attempt('The customer could not be saved.', () async {
    final saved = Customer.fromJson(
      await ApiClient.putJson('/customers/${customer.id}', {
        'name': name.trim(),
        'phone': phone.trim(),
        'notes': notes.trim(),
      }),
    );
    customer
      ..name = saved.name
      ..phone = saved.phone
      ..notes = saved.notes;
    for (final order in _orders) {
      if (order.customerId != customer.id) continue;
      order
        ..customerName = saved.name
        ..customerPhone = saved.phone;
    }
  });

  bool canUndoCustomerEdit(Customer c) => customerEditUndoTimeLeft(c) != null;

  Duration? customerEditUndoTimeLeft(Customer c) =>
      c.isRemoved ? null : _timeLeft(_customerEdits[c.id]?.at, undoWindow);

  Future<String?> undoCustomerEdit(String customerId) async {
    final customer = customerById(customerId);
    final edit = _customerEdits[customerId];
    if (customer == null || edit == null || !canUndoCustomerEdit(customer)) {
      return 'There is nothing to undo.';
    }
    final error = await _saveCustomer(
      customer,
      edit.name,
      edit.phone,
      edit.notes,
    );
    if (error == null) _customerEdits.remove(customerId);
    return error;
  }

  /// Administrators may always remove a customer, workers only a new one.
  bool canRemoveCustomer(Customer c) =>
      !c.isRemoved &&
      (isCurrentUserAdmin ||
          _timeLeft(c.createdAt, customerRemoveWindow) != null);

  /// Null when there is no limit or no time left.
  Duration? removeTimeLeft(Customer c) => isCurrentUserAdmin || c.isRemoved
      ? null
      : _timeLeft(c.createdAt, customerRemoveWindow);

  /// Moves a customer to the recycle bin of this client.
  void markCustomerRemovedByMistake(String customerId) {
    final c = customerById(customerId);
    if (c == null || !canRemoveCustomer(c) || _isInUse(customerId)) return;
    c
      ..removedAt = DateTime.now()
      ..removedReason = 'Added by mistake';
    _customerEdits.remove(customerId);
    if (_selectedCustomer?.id == customerId) _selectedCustomer = null;
    notifyListeners();
  }

  bool canUndoCustomerRemoval(Customer c) =>
      customerRemovalUndoTimeLeft(c) != null;

  Duration? customerRemovalUndoTimeLeft(Customer c) =>
      _timeLeft(c.removedAt, undoWindow);

  void undoCustomerRemoval(String customerId) {
    final c = customerById(customerId);
    if (c == null || !canUndoCustomerRemoval(c)) return;
    c
      ..removedAt = null
      ..removedReason = null
      ..hiddenFromWorkers = false;
    notifyListeners();
  }

  void hideCustomerForWorkers(String customerId) {
    final c = customerById(customerId);
    if (c != null && c.isRemoved) _hide(c);
    notifyListeners();
  }

  void hideAllRemovedCustomersForWorkers() {
    removedCustomers.forEach(_hide);
    notifyListeners();
  }

  void _hide(Customer c) {
    if (c.hiddenFromWorkers) return;
    c
      ..hiddenFromWorkers = true
      ..removedReason = '${c.removedReason} (hidden from workers)';
  }

  Future<String?> deleteCustomerForever(String customerId) =>
      _attempt('The customer could not be deleted.', () async {
        await ApiClient.postJson('/customers/$customerId/archive', const {});
        _customers.removeWhere((c) => c.id == customerId);
      });

  Future<String?> deleteAllRemovedCustomersForever() async {
    final refused = <String>[];
    for (final c in removedCustomers) {
      final error = await deleteCustomerForever(c.id);
      if (error != null) refused.add('${c.name}: $error');
    }
    return refused.isEmpty ? null : 'Not deleted. ${refused.join(' ')}';
  }

  bool _isInUse(String customerId) =>
      _sessions.any((s) => s.customerId == customerId) ||
      _orders.any((o) => o.isOpen && o.customerId == customerId);

  /// Whether the customer has an open order or a running session.
  Future<bool> customerHasOngoingOrder(String customerId) async {
    await ensureOrdersLoaded();
    return _isInUse(customerId);
  }

  // ---------------------------------------------------------------- Stations

  List<Station> stations(StationKind kind) =>
      List.unmodifiable(_stations.where((s) => s.active && s.kind == kind));

  Future<void> ensureStationsLoaded() => _ensure('stations', _loadStations);

  Future<void> _loadStations() async {
    final loaded = (await _list('/platforms')).map(Station.fromJson);
    _stations
      ..clear()
      ..addAll(loaded.nonNulls);
  }

  Future<String?> addStation({
    required String platformName,
    required String name,
    required double pricePerHour,
  }) => _attempt('The station could not be added.', () async {
    final json = await ApiClient.postJson('/platforms', {
      'name': platformName,
      'device_label': name.trim(),
      'hourly_price': pricePerHour,
    });
    _stations.insertAll(0, [Station.fromJson(json)].nonNulls);
  });

  Future<String?> updateStation(
    Station station, {
    required String platformName,
    required String name,
    required double pricePerHour,
  }) => _attempt('The station could not be saved.', () async {
    await _replaceStation(station.id, {
      'name': platformName,
      'device_label': name.trim(),
      'hourly_price': pricePerHour,
    });
  });

  /// Stations are switched off rather than deleted: old bills refer to them.
  Future<String?> deleteStation(
    Station station,
  ) => _attempt('The station could not be deleted.', () async {
    if (_orders.any(
      (o) => o.isOpen && o.lines.any((l) => l.stationId == station.id),
    )) {
      throw const ApiException(
        'STATION_ON_OPEN_ORDER',
        'This station is on an open order. Check out or cancel the order first.',
      );
    }
    await _replaceStation(station.id, {'active': false});
  });

  Future<void> _replaceStation(String id, Map<String, dynamic> change) async {
    final saved = Station.fromJson(
      await ApiClient.putJson('/platforms/$id', change),
    );
    final index = _stations.indexWhere((s) => s.id == id);
    if (saved != null && index >= 0) _stations[index] = saved;
  }

  // ---------------------------------------------------------------- Sessions

  Future<void> ensureSessionsLoaded() => _ensure('sessions', _loadSessions);

  Future<void> _loadSessions() async {
    final rows = await _list('/sessions/active');
    _sessions
      ..clear()
      ..addAll(rows.map(StationSession.fromJson));
  }

  Station? stationOf(StationSession session) {
    for (final s in _stations) {
      if (s.id == session.stationId) return s;
    }
    return null;
  }

  String stationNameOf(StationSession session) =>
      stationOf(session)?.name ?? 'Station ${session.stationId}';

  String customerNameOf(StationSession session) =>
      customerById(session.customerId)?.name ??
      'Customer ${session.customerId}';

  /// Oldest first.
  List<StationSession> sessionsOnStation(String stationId) =>
      _sessions.where((s) => s.stationId == stationId).toList()
        ..sort((a, b) => a.startedAt.compareTo(b.startedAt));

  List<StationSession> sessionsOfCustomer(
    String customerId, [
    StationKind? kind,
  ]) => _sessions
      .where(
        (s) =>
            s.customerId == customerId &&
            (kind == null || stationOf(s)?.kind == kind),
      )
      .toList();

  /// Why the selected customer cannot start on [station], or null.
  String? startBlockedReason(Station station) {
    final customer = _selectedCustomer;
    if (customer == null) return 'Select a customer first.';
    final here = sessionsOnStation(station.id);
    if (here.any((s) => s.customerId == customer.id)) {
      return 'This customer is already using ${station.name}.';
    }
    if (here.length < station.capacity) return null;
    return station.capacity == 1
        ? '${station.name} is already in use.'
        : '${station.name} is full (max ${station.capacity} players).';
  }

  Future<String?> startSession(Station station, {DateTime? startAt}) async {
    final blocked = startBlockedReason(station);
    if (blocked != null) return blocked;
    final customer = _selectedCustomer!;
    return _attempt('The session could not be started.', () async {
      final json = await ApiClient.postJson('/sessions/start', {
        'customer_id': int.parse(customer.id),
        'platform_id': int.parse(station.id),
        'open_order': true,
        if (startAt != null) 'start_time': startAt.toUtc().toIso8601String(),
      });
      _sessions.add(StationSession.fromJson(json));
      await reloadOrders();
    });
  }

  /// Stops the session and puts it on the customer's order in one step.
  Future<String?> stopSession(String sessionId, {DateTime? endAt}) =>
      _attempt('The session could not be stopped.', () async {
        await ApiClient.postJson('/sessions/$sessionId/stop', {
          'add_to_order': true,
          if (endAt != null) 'end_time': endAt.toUtc().toIso8601String(),
        });
        _sessions.removeWhere((s) => s.id == sessionId);
        await reloadOrders();
      });

  // ---------------------------------------------------------------- Products

  List<FoodItem> get foods =>
      List.unmodifiable(_productsById.values.where((p) => p.active));
  bool get foodsLoaded => _loaded.contains('products');

  Future<void> ensureFoodsLoaded() => _ensure('products', _loadProducts);
  Future<void> reloadFoods() => _refresh('products', _loadProducts);

  Future<void> _loadProducts() async {
    final products = (await _list('/products')).map(FoodItem.fromJson);
    _productsById
      ..clear()
      ..addEntries(products.map((p) => MapEntry(p.id, p)));
  }

  Future<String?> addFood({
    required String name,
    required double price,
    required String category,
    required int quantity,
  }) => _attempt('The product could not be added.', () async {
    await ApiClient.postJson('/products', {
      'name': name.trim(),
      'price': price,
      'category': category,
      'quantity': quantity,
    });
    await reloadFoods();
  });

  Future<String?> updateFood({
    required String foodId,
    required String name,
    required double price,
    required String category,
    int? quantity,
  }) => _attempt('The product could not be saved.', () async {
    await ApiClient.putJson('/products/$foodId', {
      'name': name.trim(),
      'price': price,
      'category': category,
      'quantity': ?quantity,
    });
    await reloadFoods();
  });

  Future<bool> foodUsedInOngoingOrder(String foodId) async {
    await ensureOrdersLoaded();
    return _orders.any(
      (o) => o.isOpen && o.lines.any((l) => l.productId == foodId),
    );
  }

  /// Products are taken off sale rather than deleted: old bills refer to them.
  Future<String?> deleteFood(
    String foodId,
  ) => _attempt('The product could not be deleted.', () async {
    if (await foodUsedInOngoingOrder(foodId)) {
      throw const ApiException(
        'PRODUCT_ON_OPEN_ORDER',
        'This product is on an open order. Check out or cancel the order first.',
      );
    }
    await ApiClient.putJson('/products/$foodId', {'active': false});
    await reloadFoods();
  });

  // ------------------------------------------------------------------ Orders

  List<Order> get orders => List.unmodifiable(_orders);

  Order? orderById(String id) {
    for (final o in _orders) {
      if (o.id == id) return o;
    }
    return null;
  }

  Future<void> ensureOrdersLoaded() async {
    await Future.wait([
      ensureCustomersLoaded(),
      ensureStationsLoaded(),
      ensureSessionsLoaded(),
      _ensure('orders', _loadOrders),
    ]);
  }

  Future<void> reloadOrders() => _refresh('orders', _loadOrders);

  Future<void> _loadOrders() async {
    final rows = await _list('/orders?include=details');
    _orders
      ..clear()
      ..addAll(rows.map(Order.fromJson));
  }

  /// Reloads everything other clients may have changed.
  Future<void> refreshAll() async {
    await Future.wait([
      _refresh('stations', _loadStations),
      _refresh('sessions', _loadSessions),
      reloadFoods(),
      reloadOrders(),
    ]);
  }

  Future<String?> addFoodToSelectedCustomer(FoodItem item) async {
    final customer = _selectedCustomer;
    if (customer == null) return 'Select a customer first.';
    return _attempt('The product could not be added to the order.', () async {
      await ApiClient.postJson(
        '/orders/${await _openOrderId(customer)}/add-product',
        {'product_id': int.parse(item.id), 'quantity': 1},
      );
      await Future.wait([reloadOrders(), reloadFoods()]);
    });
  }

  Future<String> _openOrderId(Customer customer) async {
    for (final o in _orders) {
      if (o.isOpen && o.customerId == customer.id) return o.id;
    }
    final json = await ApiClient.postJson('/orders/open', {
      'customer_id': int.parse(customer.id),
    });
    return json['id'].toString();
  }

  Future<String?> changeProductQty({
    required String orderId,
    required String productId,
    required int delta,
  }) => _attempt('The quantity could not be changed.', () async {
    await ApiClient.postJson('/orders/$orderId/update-product-qty', {
      'product_id': int.parse(productId),
      'delta': delta,
    });
    await Future.wait([reloadOrders(), reloadFoods()]);
  });

  /// Takes a finished session off the bill.
  Future<String?> cancelSessionLine({
    required String orderId,
    required String sessionId,
  }) => _attempt('The session could not be taken off the order.', () async {
    await ApiClient.delete('/orders/$orderId/sessions/$sessionId');
    await reloadOrders();
  });

  Future<String?> setOrderDiscount(String orderId, double discount) =>
      _attempt('The discount could not be saved.', () async {
        await ApiClient.putJson('/orders/$orderId', {'discount': discount});
        await reloadOrders();
      });

  Future<String?> checkoutOrder(
    String orderId, {
    required String paymentMethod,
    required double amountGiven,
    required double discount,
  }) => _attempt('The order could not be checked out.', () async {
    await ApiClient.postJson('/orders/$orderId/checkout', {
      'payment_method': paymentMethod,
      'amount_given': amountGiven,
      'discount_amount': discount,
    });
    await reloadOrders();
  });

  /// Cancels an order that was opened by mistake.
  Future<String?> cancelOrder(String orderId) =>
      _attempt('The order could not be removed.', () async {
        await ApiClient.putJson('/orders/$orderId', {'status': 'cancelled'});
        await Future.wait([reloadOrders(), reloadFoods()]);
      });

  Duration? undoTimeLeft(Order o) => _timeLeft(o.paidAt, undoPaidWindow);

  Future<String?> undoPaid(String orderId) =>
      _attempt('The payment could not be undone.', () async {
        await ApiClient.postJson('/orders/$orderId/undo-checkout', const {});
        await reloadOrders();
      });

  /// Reasons that make undoing a payment pointless, for the undo dialog.
  Future<List<String>> undoBlockReasons(Order o) async {
    await Future.wait([reloadFoods(), _refresh('stations', _loadStations)]);
    final activeStations = {
      for (final s in _stations)
        if (s.active) s.id,
    };
    return [
      if (customerById(o.customerId) == null) 'The customer was deleted.',
      if (o.lines.any(
        (l) => l.isProduct && !(_productsById[l.productId]?.active ?? false),
      ))
        'A product on this order was deleted.',
      if (o.lines.any(
        (l) => l.isSession && !activeStations.contains(l.stationId),
      ))
        'A station on this order was deleted.',
    ];
  }

  static Duration? _timeLeft(DateTime? since, Duration window) {
    if (since == null) return null;
    final left = window - DateTime.now().difference(since);
    return left > Duration.zero ? left : null;
  }
}

/// The values before the last edit, kept for undo.
class _CustomerEdit {
  final String name;
  final String phone;
  final String notes;
  final DateTime at = DateTime.now();

  _CustomerEdit(Customer c) : name = c.name, phone = c.phone, notes = c.notes;
}
