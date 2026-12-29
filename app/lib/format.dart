import 'brand.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// $20 or $20.50.
String fmtMoney(double v) =>
    '${Brand.currency}${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2)}';

/// Reads an amount typed with a point or a comma. Null when it is not one:
/// the server accepts at most two decimals.
double? parseMoney(String text) {
  final cleaned = text.trim().replaceAll(',', '.');
  return RegExp(r'^\d{1,9}(\.\d{0,2})?$').hasMatch(cleaned)
      ? double.parse(cleaned)
      : null;
}

String fmtDate(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}-${_two(dt.month)}-${_two(dt.day)}';

String fmtTime(DateTime dt) => '${_two(dt.hour)}:${_two(dt.minute)}';

/// 24-hour clock with seconds.
String fmtClock(DateTime dt) => '${fmtTime(dt)}:${_two(dt.second)}';

String fmtDateTime(DateTime dt) => '${fmtDate(dt)} ${fmtTime(dt)}';

/// "2026-01-05 18:00→19:30"; the end shows its date only on another day.
String fmtRange(DateTime start, DateTime end) =>
    '${fmtDateTime(start)}→'
    '${fmtDate(start) == fmtDate(end) ? fmtTime(end) : fmtDateTime(end)}';

/// Running time, "07:15" or "2h 07:15".
String fmtElapsed(DateTime since) {
  final d = DateTime.now().difference(since);
  if (d.isNegative) return '00:00';
  return '${d.inHours > 0 ? '${d.inHours}h ' : ''}${fmtCountdown(d)}';
}

/// Minutes and seconds, without the hours.
String fmtCountdown(Duration d) =>
    '${_two(d.inMinutes % 60)}:${_two(d.inSeconds % 60)}';

/// "45m" or "1h 05m".
String fmtMinutes(int minutes) =>
    minutes >= 60 ? '${minutes ~/ 60}h ${_two(minutes % 60)}m' : '${minutes}m';

/// "+$5", "−$5" or "$0", for differences.
String fmtSigned(double v) =>
    '${v > 0
        ? '+'
        : v < 0
        ? '−'
        : ''}${fmtMoney(v.abs())}';
