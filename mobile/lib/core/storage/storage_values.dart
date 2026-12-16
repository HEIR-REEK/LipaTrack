import 'package:decimal/decimal.dart';

import '../local_data_exception.dart';

/// SQLite stores money in cents and stock in millionths of a unit. Restrict
/// stored values to a common safe range; use exact arithmetic for totals.
typedef Row = Map<String, Object?>;

const maxStoredUnits = 999999999999999;
final _maxUnits = BigInt.from(maxStoredUnits);
final _decimalInput = RegExp(r'^-?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)$');

int minorUnits(Object? value, {required String field}) =>
    _parseScaled(value, 2, field);

int microUnits(Object? value, {required String field}) =>
    _parseScaled(value, 6, field);

int _parseScaled(Object? input, int places, String field) {
  final value = input?.toString().trim() ?? '';
  if (value.length > 40 || !_decimalInput.hasMatch(value)) {
    throw LocalDataException('Enter a valid $field.');
  }
  return scaledUnits(Decimal.parse(value), places: places, field: field);
}

int scaledUnits(
  Decimal value, {
  required int places,
  required String field,
  bool round = false,
}) {
  final scaled = value.shift(places);
  if (!round && !scaled.isInteger) {
    throw LocalDataException('Use at most $places decimal places for $field.');
  }
  final units = (round ? scaled.round() : scaled).toBigInt();
  if (units.abs() > _maxUnits) {
    throw LocalDataException('The $field is too large.');
  }
  return units.toInt();
}

String moneyText(int cents) =>
    Decimal.fromInt(cents).shift(-2).toStringAsFixed(2);
String qtyText(int micros) => Decimal.fromInt(micros).shift(-6).toString();
num quantityValue(int micros) => micros % 1000000 == 0
    ? micros ~/ 1000000
    : Decimal.fromInt(micros).shift(-6).toDouble();

/// UTC, to consistent millisecond precision so that date ranges order as text.
String timestamp(DateTime time) => DateTime.fromMillisecondsSinceEpoch(
      time.millisecondsSinceEpoch,
      isUtc: true,
    ).toIso8601String();

/// The Nairobi calendar date, carried as a UTC date-only value for arithmetic.
DateTime businessDate(DateTime time) {
  final nairobi = time.toUtc().add(const Duration(hours: 3));
  return DateTime.utc(nairobi.year, nairobi.month, nairobi.day);
}

String businessDay(DateTime time) =>
    businessDate(time).toIso8601String().split('T').first;

const paymentGraceDays = 30;

/// Undated records use the same grace period as the pay-later ledger.
String paymentCutoff(DateTime time) => timestamp(businessDate(time)
    .subtract(const Duration(days: paymentGraceDays, hours: 3)));

bool paymentPastDue(
        {required DateTime asOf, required String createdAt, String? dueDate}) =>
    dueDate == null
        ? createdAt.compareTo(paymentCutoff(asOf)) < 0
        : dueDate.compareTo(businessDay(asOf)) < 0;

int localId(Object? value, String field) {
  final id = int.tryParse(value?.toString() ?? '');
  if (id == null || id < 1) throw LocalDataException('Invalid $field.');
  return id;
}

String cleanText(
  Object? value, {
  required String field,
  int maxLength = 200,
  bool requiredValue = true,
}) {
  final text = value is String ? value.trim() : '';
  if (text.isEmpty && requiredValue) {
    throw LocalDataException('Enter $field.');
  }
  if (text.length > maxLength) {
    throw LocalDataException('Use at most $maxLength characters for $field.');
  }
  return text;
}
