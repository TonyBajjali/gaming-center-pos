import 'package:flutter_test/flutter_test.dart';
import 'package:gaming_center_pos/format.dart';
import 'package:gaming_center_pos/models/models.dart';
import 'package:gaming_center_pos/reports_page.dart';

import 'fake_api.dart';

void main() {
  final order = Order.fromJson(Center().orders[1]);

  test('an order adds up products and sessions', () {
    expect(order.total, 43);
    expect(order.itemsCount, 3);
    expect(order.lines.map((l) => l.stationKind), [null, StationKind.consoleA]);
  });

  test('a discount may have cents and never makes the total negative', () {
    expect(order.totalAfter(2.55), 40.45);
    expect(order.totalAfter(50), 0);
  });

  test('sums of prices with cents stay exact', () {
    final o = Order(
      id: '1',
      customerId: '1',
      customerName: '',
      createdAt: DateTime.now(),
      lines: const [
        OrderLine(name: 'a', price: .1, qty: 3, productId: '1'),
        OrderLine(name: 'b', price: .7, productId: '2'),
      ],
    );
    expect(o.total, 1.0);
  });

  test('an unknown role gets the fewest rights', () {
    expect(UserRole.parse('admin'), UserRole.admin);
    expect(UserRole.parse(null), UserRole.worker);
    expect(UserRole.parse('superuser'), UserRole.worker);
  });

  test('a station type follows from the platform name', () {
    expect(StationKind.fromPlatformName('PC'), StationKind.pc);
    expect(StationKind.fromPlatformName('Console A'), StationKind.consoleA);
    expect(StationKind.fromPlatformName('Console B'), StationKind.consoleB);
    expect(StationKind.fromPlatformName('VIP 2'), StationKind.vip);
    expect(StationKind.fromPlatformName('Billiards'), isNull);
  });

  test('amounts are read with a point or a comma, and nothing else', () {
    expect(parseMoney('12.5'), 12.5);
    expect(parseMoney(' 12,50 '), 12.5);
    for (final bad in ['', 'abc', '-1', '1.234', '1e5', '1,000.00']) {
      expect(parseMoney(bad), isNull, reason: bad);
    }
  });

  test('money and durations are formatted', () {
    expect(fmtMoney(20), '\$20');
    expect(fmtMoney(20.5), '\$20.50');
    expect(fmtClock(DateTime(2026, 1, 5, 18, 4, 9)), '18:04:09');
    expect(fmtSigned(-3), '−\$3');
    expect(fmtMinutes(65), '1h 05m');
    expect(
      fmtElapsed(DateTime.now().subtract(const Duration(hours: 2, seconds: 5))),
      '2h 00:05',
    );
  });

  test(
    'the chart axis covers the highest value in at most four clean steps',
    () {
      expect(DailySalesChart.axisStep(0), 1);
      expect(DailySalesChart.axisStep(7), 2);
      expect(DailySalesChart.axisStep(700), 200);
      expect(DailySalesChart.axisStep(1700), 500);
      expect(DailySalesChart.axisStep(2001), 1000);
    },
  );
}
