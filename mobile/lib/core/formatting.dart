import 'package:decimal/decimal.dart';
import 'package:intl/intl.dart';

Decimal _parse(String? raw) {
  try {
    return Decimal.parse((raw ?? '0').trim());
  } catch (_) {
    return Decimal.zero;
  }
}

/// Parses money typed by a user. Returns null when the text is not a number.
Decimal? tryParseDecimal(String? raw) {
  final text = (raw ?? '').trim().replaceAll(',', '');
  if (text.isEmpty) return null;
  try {
    return Decimal.parse(text);
  } catch (_) {
    return null;
  }
}

/// Formats exact money, including report totals larger than a 64-bit integer.
String formatKsh(String? raw) {
  final value = _parse(raw).round(scale: 2);
  final negative = value < Decimal.zero;
  final parts = (negative ? -value : value).toStringAsFixed(2).split('.');
  final digits = parts.first;
  final grouped = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) grouped.write(',');
    grouped.write(digits[i]);
  }
  return '${negative ? '-' : ''}KSh $grouped.${parts.last}';
}

String formatDate(String? raw) {
  final parsed = DateTime.tryParse((raw ?? '').trim());
  if (parsed == null) return raw ?? '';
  return DateFormat('d MMM yyyy, HH:mm').format(parsed.toLocal());
}

String formatDay(String? raw) {
  final parsed = DateTime.tryParse((raw ?? '').trim());
  if (parsed == null) return raw ?? '';
  return DateFormat('d MMM yyyy').format(parsed.toLocal());
}

/// ISO calendar date for report ranges and lending dates.
String apiDate(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

String formatShortDate(String? raw) {
  final parsed = DateTime.tryParse((raw ?? '').trim());
  if (parsed == null) return raw ?? '';
  return DateFormat('d MMM').format(parsed.toLocal());
}

/// Trims trailing zeros from a server quantity string (e.g. 48.500000 → 48.5).
String formatQuantity(String? raw) {
  final text = _parse(raw).toString();
  if (!text.contains('.')) return text;
  return text.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
}
