import 'package:flutter/material.dart';

enum UserRole {
  admin,
  worker;

  /// Anything unknown gets the fewest rights.
  static UserRole parse(Object? value) =>
      value == 'admin' ? UserRole.admin : UserRole.worker;
}

/// The API sends UTC; the UI shows local time.
DateTime? parseDate(Object? value) =>
    value == null ? null : DateTime.tryParse(value.toString())?.toLocal();

double _money(Object? value) => value is num ? value.toDouble() : 0;

/// Money is shown and sent with two decimals, so sums are rounded to cents.
double roundCents(double value) => (value * 100).roundToDouble() / 100;

class Customer {
  final String id;
  String name;
  String phone;
  String notes;
  final DateTime createdAt;

  // The recycle bin lives in this client only, until "delete forever".
  DateTime? removedAt;
  String? removedReason;
  bool hiddenFromWorkers = false;

  bool get isRemoved => removedAt != null;

  Customer({
    required this.id,
    required this.name,
    required this.phone,
    this.notes = '',
    required this.createdAt,
  });

  factory Customer.fromJson(Map<String, dynamic> json) => Customer(
    id: json['id'].toString(),
    name: (json['name'] ?? '').toString(),
    phone: (json['phone'] ?? '').toString(),
    notes: (json['notes'] ?? '').toString(),
    createdAt: parseDate(json['created_at']) ?? DateTime.now(),
  );
}

class FoodItem {
  final String id;
  final String name;
  final double price;
  final String? category;
  final int quantity;
  final bool active;

  const FoodItem({
    required this.id,
    required this.name,
    required this.price,
    this.category,
    this.quantity = 0,
    this.active = true,
  });

  factory FoodItem.fromJson(Map<String, dynamic> json) => FoodItem(
    id: json['id'].toString(),
    name: (json['name'] ?? '').toString(),
    price: _money(json['price']),
    category: json['category']?.toString(),
    quantity: (json['quantity'] as num?)?.toInt() ?? 0,
    active: json['active'] == true,
  );
}

/// The four kinds of station. They differ only in presentation and defaults.
enum StationKind {
  pc('PC', 'PCs', Icons.computer, Color(0xFFFFEB3B)),
  consoleA(
    'Console A',
    'Console A stations',
    Icons.sports_esports,
    Color(0xFF3B89FF),
  ),
  consoleB(
    'Console B',
    'Console B stations',
    Icons.videogame_asset,
    Color(0xFF34C759),
  ),
  vip('VIP', 'VIP stations', Icons.star, Color(0xFFC77DFF));

  const StationKind(this.label, this.plural, this.icon, this.color);

  final String label;
  final String plural;
  final IconData icon;
  final Color color;

  /// From the platform name: "PC", "Console A", "Console B", "VIP 1", "VIP 2".
  static StationKind? fromPlatformName(Object? value) {
    final name = value.toString().toLowerCase();
    if (name.startsWith('vip')) return vip;
    if (name.startsWith('console a')) return consoleA;
    if (name.startsWith('console b')) return consoleB;
    if (name.startsWith('pc')) return pc;
    return null;
  }
}

class Station {
  final String id;
  final StationKind kind;

  /// "PC", "VIP 1", ... For VIP stations this is the room.
  final String platformName;
  final String name;
  final double pricePerHour;
  final int capacity;
  final bool active;

  const Station({
    required this.id,
    required this.kind,
    required this.platformName,
    required this.name,
    required this.pricePerHour,
    required this.capacity,
    this.active = true,
  });

  static Station? fromJson(Map<String, dynamic> json) {
    final kind = StationKind.fromPlatformName(json['name']);
    if (kind == null) return null;
    return Station(
      id: json['id'].toString(),
      kind: kind,
      platformName: json['name'].toString(),
      name: json['device_label'].toString(),
      pricePerHour: _money(json['hourly_price']),
      capacity: (json['capacity'] as num?)?.toInt() ?? 1,
      active: json['active'] == true,
    );
  }
}

/// A running session.
class StationSession {
  final String id;
  final String customerId;
  final String stationId;

  /// Fixed when the session starts; a later price change does not affect it.
  final double pricePerHour;
  final DateTime startedAt;

  const StationSession({
    required this.id,
    required this.customerId,
    required this.stationId,
    required this.pricePerHour,
    required this.startedAt,
  });

  factory StationSession.fromJson(Map<String, dynamic> json) => StationSession(
    id: json['id'].toString(),
    customerId: json['customer_id'].toString(),
    stationId: json['platform_id'].toString(),
    pricePerHour: _money(json['price_per_hour']),
    startedAt: parseDate(json['start_time']) ?? DateTime.now(),
  );
}

/// One line of an order: some units of a product, or one finished session.
class OrderLine {
  final String name;
  final double price;
  final int qty;

  final String? productId;

  final String? sessionId;
  final String? stationId;
  final StationKind? stationKind;
  final int? totalMinutes;
  final double? pricePerHour;
  final DateTime? startAt;
  final DateTime? endAt;

  const OrderLine({
    required this.name,
    required this.price,
    this.qty = 1,
    this.productId,
    this.sessionId,
    this.stationId,
    this.stationKind,
    this.totalMinutes,
    this.pricePerHour,
    this.startAt,
    this.endAt,
  });

  bool get isSession => sessionId != null;
  bool get isProduct => productId != null;
  double get lineTotal => roundCents(price * qty);

  factory OrderLine.fromJson(Map<String, dynamic> json) {
    final session = json['session'];
    if (session is Map) {
      return OrderLine(
        name: (json['platform_label'] ?? 'Session').toString(),
        price: _money(json['line_total']),
        sessionId: session['id'].toString(),
        stationId: session['platform_id'].toString(),
        stationKind: StationKind.fromPlatformName(json['platform_name']),
        totalMinutes: (session['total_minutes'] as num?)?.toInt(),
        pricePerHour: _money(session['price_per_hour']),
        startAt: parseDate(session['start_time']),
        endAt: parseDate(session['end_time']),
      );
    }
    final product = json['product'];
    return OrderLine(
      name: (product is Map ? product['name'] : null)?.toString() ?? 'Product',
      price: _money(json['unit_price']),
      qty: (json['quantity'] as num?)?.toInt() ?? 1,
      productId: json['product_id'].toString(),
    );
  }

  OrderLine withQty(int value) =>
      OrderLine(name: name, price: price, qty: value, productId: productId);
}

class Order {
  final String id;
  final String customerId;
  String customerName;
  String customerPhone;

  /// 'open', 'paid', 'completed' or 'cancelled'.
  final String status;
  final double discount;
  final DateTime createdAt;
  final DateTime? closedAt;
  final String? paymentMethod;
  final List<OrderLine> lines;

  Order({
    required this.id,
    required this.customerId,
    required this.customerName,
    this.customerPhone = '',
    required this.createdAt,
    required this.lines,
    this.status = 'open',
    this.discount = 0,
    this.closedAt,
    this.paymentMethod,
  });

  factory Order.fromJson(Map<String, dynamic> json) {
    final order = json['order'] as Map<String, dynamic>;
    final customer = json['customer'];
    return Order(
      id: order['id'].toString(),
      customerId: order['customer_id'].toString(),
      customerName: customer is Map ? (customer['name'] ?? '').toString() : '',
      customerPhone: customer is Map
          ? (customer['phone'] ?? '').toString()
          : '',
      status: order['status'].toString(),
      discount: _money(order['discount']),
      createdAt: parseDate(order['created_at']) ?? DateTime.now(),
      closedAt: parseDate(order['closed_at']),
      paymentMethod: order['payment_method']?.toString(),
      lines: [
        for (final item in json['items'] as List)
          OrderLine.fromJson(item as Map<String, dynamic>),
      ],
    );
  }

  bool get isOpen => status == 'open';
  bool get isPaid => status == 'paid' || status == 'completed';
  bool get isRemoved => status == 'cancelled';
  DateTime? get paidAt => isPaid ? closedAt : null;
  DateTime? get removedAt => isRemoved ? closedAt : null;

  int get itemsCount => lines.fold(0, (sum, line) => sum + line.qty);
  double get total =>
      roundCents(lines.fold(0, (sum, line) => sum + line.lineTotal));

  /// What the customer pays with [discount], never below zero.
  double totalAfter(double discount) =>
      roundCents((total - discount).clamp(0, double.infinity));

  double get finalTotal => totalAfter(discount);
}
