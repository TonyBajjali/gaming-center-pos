import 'dart:convert';

import 'package:gaming_center_pos/format.dart';
import 'package:gaming_center_pos/services/api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A request the client sent.
class Sent {
  final String method;
  final String path;
  final Map<String, dynamic>? body;
  final Map<String, String> headers;

  Sent(http.Request r)
    : method = r.method,
      path = r.url.path + (r.url.hasQuery ? '?${r.url.query}' : ''),
      body = r.body.isEmpty ? null : jsonDecode(r.body) as Map<String, dynamic>,
      headers = r.headers;

  @override
  String toString() => '$method $path';
}

/// Answers the client's requests from [routes] and records them.
class FakeApi {
  final Map<String, Object? Function(Sent)> routes;
  final List<Sent> sent = [];

  FakeApi(this.routes) {
    ApiClient.httpClient = MockClient((request) async {
      final call = Sent(request);
      sent.add(call);
      final route = routes['$call'];
      if (route == null) return _json(404, _error('NOT_FOUND', 'No $call'));
      final answer = route(call);
      return switch (answer) {
        Refusal() => _json(answer.status, _error(answer.code, answer.message)),
        null => http.Response('', 204),
        _ => _json(200, answer),
      };
    });
  }

  List<String> get writes => [
    for (final s in sent)
      if (s.method != 'GET') '$s',
  ];

  Sent last(String call) => sent.lastWhere((s) => '$s' == call);

  static Map<String, String> _error(String code, String message) => {
    'error': code,
    'message': message,
  };

  static http.Response _json(int status, Object body) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

class Refusal {
  final int status;
  final String code;
  final String message;
  const Refusal(this.status, this.code, this.message);
}

String minutesAgo(int minutes) => DateTime.now()
    .toUtc()
    .subtract(Duration(minutes: minutes))
    .toIso8601String();

/// A small center: two customers, a PC in use, a console and two products.
class Center {
  final customers = [
    {
      'id': 1,
      'name': 'Dana Demo',
      'phone': '555-0101',
      'notes': '',
      'created_at': minutesAgo(5),
    },
    {
      'id': 2,
      'name': 'Sam Sample',
      'phone': '555-0102',
      'notes': '',
      'created_at': minutesAgo(5000),
    },
  ];
  final platforms = [
    {
      'id': 1,
      'name': 'PC',
      'device_label': 'PC 01',
      'hourly_price': 12,
      'capacity': 1,
      'active': true,
    },
    {
      'id': 2,
      'name': 'Console A',
      'device_label': 'Console A1',
      'hourly_price': 20,
      'capacity': 4,
      'active': true,
    },
    {
      'id': 3,
      'name': 'VIP 2',
      'device_label': 'VIP 2 PC',
      'hourly_price': 25,
      'capacity': 4,
      'active': true,
    },
    {
      'id': 4,
      'name': 'PC',
      'device_label': 'PC old',
      'hourly_price': 12,
      'capacity': 1,
      'active': false,
    },
  ];
  final sessions = <Map<String, Object?>>[
    {
      'id': 7,
      'customer_id': 2,
      'platform_id': 1,
      'price_per_hour': 10,
      'start_time': minutesAgo(30),
      'status': 'running',
    },
  ];
  final products = [
    {
      'id': 1,
      'name': 'Cola',
      'price': 6.5,
      'category': 'drink',
      'quantity': 3,
      'active': true,
    },
    {
      'id': 2,
      'name': 'Old bar',
      'price': 4,
      'category': 'snack',
      'quantity': 0,
      'active': false,
    },
  ];
  final orders = <Map<String, Object?>>[
    order(11, 2),
    order(
      10,
      1,
      items: [
        {
          'item_type': 'product',
          'product_id': 1,
          'quantity': 2,
          'unit_price': 6.5,
          'line_total': 13,
          'product': {'id': 1, 'name': 'Cola'},
          'session': null,
        },
        {
          'item_type': 'session',
          'quantity': 1,
          'unit_price': 30,
          'line_total': 30,
          'product': null,
          'platform_name': 'Console A',
          'platform_label': 'Console A1',
          'session': {
            'id': 5,
            'platform_id': 2,
            'start_time': '2026-01-05T10:00:00.000Z',
            'end_time': '2026-01-05T11:30:00.000Z',
            'total_minutes': 90,
            'price_per_hour': 20,
            'total_price': 30,
          },
        },
      ],
    ),
  ];

  static Map<String, Object?> order(
    int id,
    int customer, {
    String status = 'open',
    num discount = 0,
    String? closedAt,
    List<Object> items = const [],
  }) => {
    'order': {
      'id': id,
      'customer_id': customer,
      'status': status,
      'discount': discount,
      'created_at': minutesAgo(3),
      'closed_at': closedAt,
      'payment_method': closedAt == null ? null : 'cash',
    },
    'customer': {
      'id': customer,
      'name': customer == 1 ? 'Dana Demo' : 'Sam Sample',
      'phone': '555-010$customer',
    },
    'items': items,
  };

  /// The query of the default report period.
  static String last30Days() {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day - 29);
    return 'from=${fmtDate(from)}&to=${fmtDate(now)}';
  }

  /// The reads, plus the [writes] a test needs.
  FakeApi serve([Map<String, Object? Function(Sent)> writes = const {}]) =>
      FakeApi({
        'GET /customers': (_) => customers,
        'GET /platforms': (_) => platforms,
        'GET /sessions/active': (_) => sessions,
        'GET /products': (_) => products,
        'GET /orders?include=details': (_) => orders,
        ...writes,
      });
}
