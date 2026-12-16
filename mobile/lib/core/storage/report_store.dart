import 'package:decimal/decimal.dart';
import 'package:sqflite/sqflite.dart';

import '../local_data_exception.dart';
import 'storage_values.dart';

/// Read-only reports from the signed-in owner's database. Rows use the
/// existing report DTO field names, including decimal strings for money.
class ReportStore {
  ReportStore(this._db, this._now);

  final Database _db;
  final DateTime Function() _now;

  static const overdueDebtDays = paymentGraceDays;
  static const _debtStatuses = ['UNPAID', 'PARTIALLY_PAID', 'PAID'];
  static const _periods = ['daily', 'weekly', 'monthly'];
  static const _timeZone = 'Africa/Nairobi';

  Future<Row> sales({
    String period = 'daily',
    String? start,
    String? end,
  }) async {
    if (!_periods.contains(period)) {
      throw const LocalDataException('Select a valid sales report period.');
    }
    final range = _dateRange(start, end);
    final rows = await _db.rawQuery('''
      SELECT sale_type, total_cents, discount_cents, created_at
      FROM sales
      WHERE created_at >= ? AND created_at < ?
      ORDER BY created_at
    ''', _utcBounds(range));

    final totals = _SalesTotals();
    final buckets = <String, _SalesTotals>{};
    for (final row in rows) {
      final day = businessDate(DateTime.parse(row['created_at'] as String));
      final label = switch (period) {
        'weekly' => _dateText(day.subtract(Duration(days: day.weekday - 1))),
        'monthly' => _dateText(day).substring(0, 7),
        _ => _dateText(day),
      };
      totals.add(row);
      buckets.putIfAbsent(label, _SalesTotals.new).add(row);
    }
    return {
      'period': period,
      'start': _dateText(range.start),
      'end': _dateText(range.end),
      'timezone': _timeZone,
      'totals': totals.toRow(),
      'buckets': [
        for (final bucket in buckets.entries)
          {'period': bucket.key, ...bucket.value.toRow()},
      ],
    };
  }

  Future<Row> debts({String? status, bool overdueOnly = false}) async {
    if (status != null && !_debtStatuses.contains(status)) {
      throw const LocalDataException('Select a valid debt status.');
    }
    final now = _now();
    final today = businessDate(now);
    final rows = await _db.rawQuery('''
      SELECT d.id, d.sale_id, d.customer_id, c.name AS customer_name,
             d.original_cents, d.paid_cents, d.created_at, d.due_date
      FROM debts d JOIN customers c ON c.id = d.customer_id
      ORDER BY d.created_at DESC, d.id
    ''');

    final byStatus = {
      for (final key in _debtStatuses)
        key: (count: 0, outstanding: BigInt.zero),
    };
    var originalTotal = BigInt.zero;
    var paidTotal = BigInt.zero;
    var overdueAmount = BigInt.zero;
    var overdueCount = 0;
    final debts = <Row>[];
    for (final row in rows) {
      // Repayments update paid_cents in the same transaction as the payment.
      final original = BigInt.from(row['original_cents'] as int);
      final paid = BigInt.from(row['paid_cents'] as int);
      final balance = original - paid;
      final debtStatus = balance <= BigInt.zero
          ? 'PAID'
          : paid == BigInt.zero
              ? 'UNPAID'
              : 'PARTIALLY_PAID';
      final createdAt = row['created_at'] as String;
      final age =
          today.difference(businessDate(DateTime.parse(createdAt))).inDays;
      final dueDate = row['due_date'] as String?;
      final overdue = balance > BigInt.zero &&
          paymentPastDue(asOf: now, createdAt: createdAt, dueDate: dueDate);
      originalTotal += original;
      paidTotal += paid;
      final bucket = byStatus[debtStatus]!;
      byStatus[debtStatus] = (
        count: bucket.count + 1,
        outstanding: bucket.outstanding + balance,
      );
      if (overdue) {
        overdueCount++;
        overdueAmount += balance;
      }
      if ((status != null && status != debtStatus) ||
          (overdueOnly && !overdue)) {
        continue;
      }
      debts.add({
        'id': row['id'],
        'sale_id': row['sale_id'],
        'customer_id': row['customer_id'],
        'customer_name': row['customer_name'],
        'created_at': createdAt,
        'due_date': dueDate,
        'original_amount': _money(original),
        'amount_paid': _money(paid),
        'balance': _money(balance),
        'status': debtStatus,
        'age_days': age < 0 ? 0 : age,
        'overdue': overdue,
      });
    }
    return {
      'overdue_days': overdueDebtDays,
      'totals': {
        'count': rows.length,
        'original_amount': _money(originalTotal),
        'amount_paid': _money(paidTotal),
        'outstanding': _money(originalTotal - paidTotal),
        'overdue_count': overdueCount,
        'overdue_amount': _money(overdueAmount),
      },
      'by_status': {
        for (final entry in byStatus.entries)
          entry.key: {
            'count': entry.value.count,
            'outstanding': _money(entry.value.outstanding),
          },
      },
      'debts': debts,
    };
  }

  Future<Row> inventory({bool lowStockOnly = false}) async {
    final rows = await _db.rawQuery('''
      SELECT p.id, p.name, p.category, p.code, u.name AS unit,
             p.stock_micros, p.threshold_micros, p.cost_cents, p.price_cents
      FROM products p JOIN units u ON u.id = p.unit_id
      ORDER BY p.name, p.id
    ''');

    var totalCost = BigInt.zero;
    var totalRetail = BigInt.zero;
    var lowCount = 0;
    final products = <Row>[];
    for (final row in rows) {
      final stock = row['stock_micros'] as int;
      final threshold = row['threshold_micros'] as int;
      final cost = row['cost_cents'] as int;
      final price = row['price_cents'] as int;
      final low = stock <= threshold;
      if (low) lowCount++;

      // Calculate and round each product in Dart: a stock × price product
      // can exceed SQLite's integer range even when both operands fit.
      final quantity = Decimal.fromInt(stock).shift(-6);
      final costValue = (quantity * Decimal.fromInt(cost)).round().toBigInt();
      final retailValue =
          (quantity * Decimal.fromInt(price)).round().toBigInt();
      totalCost += costValue;
      totalRetail += retailValue;
      if (lowStockOnly && !low) continue;
      products.add({
        'id': row['id'],
        'name': row['name'],
        'category': row['category'],
        'code': row['code'],
        'unit': row['unit'],
        'quantity': qtyText(stock),
        'threshold': qtyText(threshold),
        'cost': moneyText(cost),
        'price': moneyText(price),
        'cost_value': _money(costValue),
        'retail_value': _money(retailValue),
        'low': low,
      });
    }
    return {
      'totals': {
        'product_count': rows.length,
        'low_stock_count': lowCount,
        'cost_value': _money(totalCost),
        'retail_value': _money(totalRetail),
      },
      'products': products,
    };
  }

  Future<Row> borrowings() async {
    final today = businessDate(_now());
    final rows = await _db.rawQuery('''
      WITH returned AS (
        SELECT borrowing_id, SUM(quantity_micros) AS total,
               SUM(CASE WHEN condition = 'GOOD' THEN quantity_micros ELSE 0 END) AS good,
               SUM(CASE WHEN condition = 'DAMAGED' THEN quantity_micros ELSE 0 END) AS damaged,
               SUM(CASE WHEN condition = 'MISSING' THEN quantity_micros ELSE 0 END) AS missing
        FROM item_returns
        GROUP BY borrowing_id
      )
      SELECT b.id, b.item_id, b.customer_id, i.name AS item_name,
             c.name AS customer_name, b.quantity_micros, b.unit,
             b.borrowed_at, b.due_date,
             COALESCE(r.total, 0) AS returned,
             COALESCE(r.good, 0) AS returned_good,
             COALESCE(r.damaged, 0) AS returned_damaged,
             COALESCE(r.missing, 0) AS returned_missing
      FROM borrowings b
      JOIN lending_items i ON i.id = b.item_id
      JOIN customers c ON c.id = b.customer_id
      LEFT JOIN returned r ON r.borrowing_id = b.id
      WHERE b.quantity_micros > COALESCE(r.total, 0)
      ORDER BY b.due_date, b.borrowed_at, b.id
    ''');

    var overdueCount = 0;
    var outstandingUnits = BigInt.zero;
    var overdueUnits = BigInt.zero;
    final borrowings = <Row>[];
    for (final row in rows) {
      // All recorded returns, even damaged or missing units, resolve the
      // corresponding part of the loan. Only GOOD units go back into stock.
      final quantityMicros = row['quantity_micros'] as int;
      final returned = row['returned'] as int;
      final outstandingMicros = quantityMicros - returned;
      final dueDate = row['due_date'] as String;
      final daysPastDue = today.difference(_parseDate(dueDate)).inDays;
      final overdue = daysPastDue > 0;
      outstandingUnits += BigInt.from(outstandingMicros);
      if (overdue) {
        overdueCount++;
        overdueUnits += BigInt.from(outstandingMicros);
      }
      borrowings.add({
        'id': row['id'],
        'item_id': row['item_id'],
        'item_name': row['item_name'],
        'customer_id': row['customer_id'],
        'customer_name': row['customer_name'],
        'quantity': quantityValue(quantityMicros),
        'unit': row['unit'],
        'returned_good': quantityValue(row['returned_good'] as int),
        'returned_damaged': quantityValue(row['returned_damaged'] as int),
        'returned_missing': quantityValue(row['returned_missing'] as int),
        'outstanding': quantityValue(outstandingMicros),
        'borrowed_on':
            businessDay(DateTime.parse(row['borrowed_at'] as String)),
        'due_date': dueDate,
        'overdue': overdue,
        'days_overdue': overdue ? daysPastDue : 0,
        'status': overdue
            ? 'OVERDUE'
            : returned > 0
                ? 'PARTIALLY_RETURNED'
                : 'OUT',
      });
    }
    if (!outstandingUnits.isValidInt) {
      throw const LocalDataException('Too many outstanding units to report.');
    }
    return {
      'date': _dateText(today),
      'totals': {
        'active_loans': borrowings.length,
        'overdue_loans': overdueCount,
        'total_outstanding_units': quantityValue(outstandingUnits.toInt()),
        'overdue_units': quantityValue(overdueUnits.toInt()),
      },
      'borrowings': borrowings,
    };
  }

  Future<Row> repayments({
    String? start,
    String? end,
    String? customerId,
  }) async {
    final range = _dateRange(start, end);
    final rows = await _db.rawQuery('''
      SELECT p.id, p.debt_id, d.customer_id, c.name AS customer_name,
             p.amount_cents, p.method, p.reference, p.paid_at
      FROM payments p
      JOIN debts d ON d.id = p.debt_id
      JOIN customers c ON c.id = d.customer_id
      WHERE p.paid_at >= ? AND p.paid_at < ?
      ${customerId == null ? '' : 'AND d.customer_id = ?'}
      ORDER BY p.paid_at DESC, p.id DESC
    ''', [
      ..._utcBounds(range),
      if (customerId != null) localId(customerId, 'customer'),
    ]);

    var total = BigInt.zero;
    var cash = BigInt.zero;
    var mpesa = BigInt.zero;
    final repayments = <Row>[];
    for (final row in rows) {
      final amount = BigInt.from(row['amount_cents'] as int);
      final method = row['method'];
      total += amount;
      if (method == 'CASH') cash += amount;
      if (method == 'MPESA') mpesa += amount;
      repayments.add({
        'id': row['id'],
        'debt_id': row['debt_id'],
        'customer_id': row['customer_id'],
        'customer_name': row['customer_name'],
        'amount': _money(amount),
        'method': method,
        'reference': row['reference'],
        // An on-device payment (even with an M-Pesa reference) is manual.
        'verification': 'MANUAL',
        'created_at': row['paid_at'],
      });
    }
    return {
      'start': _dateText(range.start),
      'end': _dateText(range.end),
      'timezone': _timeZone,
      'totals': {
        'count': repayments.length,
        'total': _money(total),
        'cash': _money(cash),
        'mpesa': _money(mpesa),
      },
      'repayments': repayments,
    };
  }

  _DateRange _dateRange(String? start, String? end) {
    final last = end == null ? businessDate(_now()) : _parseDate(end);
    final first = start == null
        ? last.subtract(const Duration(days: 29))
        : _parseDate(start);
    if (last.isBefore(first)) {
      throw const LocalDataException('End date cannot be before start date.');
    }
    if (last.difference(first).inDays > 3660) {
      throw const LocalDataException('Date range cannot exceed 10 years.');
    }
    return (start: first, end: last);
  }
}

typedef _DateRange = ({DateTime start, DateTime end});

final _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

DateTime _parseDate(String value) {
  final date = _datePattern.hasMatch(value)
      ? DateTime.tryParse('${value}T00:00:00Z')
      : null;
  if (date == null || date.year < 1 || _dateText(date) != value) {
    throw const LocalDataException('Enter a valid date (YYYY-MM-DD).');
  }
  return date;
}

String _dateText(DateTime date) => date.toIso8601String().split('T').first;

List<String> _utcBounds(_DateRange range) {
  // Date ranges are inclusive in Nairobi (UTC+03:00). SQLite compares the
  // canonical UTC timestamp strings against these half-open boundaries.
  const offset = Duration(hours: 3);
  return [
    timestamp(range.start.subtract(offset)),
    timestamp(range.end.add(const Duration(days: 1)).subtract(offset)),
  ];
}

String _money(BigInt cents) =>
    Decimal.fromBigInt(cents).shift(-2).toStringAsFixed(2);

class _SalesTotals {
  int count = 0;
  BigInt total = BigInt.zero;
  BigInt cash = BigInt.zero;
  BigInt credit = BigInt.zero;
  BigInt discount = BigInt.zero;

  void add(Row row) {
    final amount = BigInt.from(row['total_cents'] as int);
    count++;
    total += amount;
    discount += BigInt.from(row['discount_cents'] as int);
    if (row['sale_type'] == 'CASH') cash += amount;
    if (row['sale_type'] == 'CREDIT') credit += amount;
  }

  Row toRow() => {
        'sales_count': count,
        'total': _money(total),
        'cash': _money(cash),
        'credit': _money(credit),
        'discount': _money(discount),
      };
}
