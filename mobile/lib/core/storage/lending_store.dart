import 'package:decimal/decimal.dart';
import 'package:sqflite/sqflite.dart';

import '../formatting.dart';
import '../local_data_exception.dart';
import 'storage_values.dart';

const _maxLendingQuantityMicros = 2147483647000000;
const _quantityScale = 1000000;
final _quantityPattern = RegExp(r'^-?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)$');
const lendingSchema = <String>[
  '''CREATE TABLE lending_items (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL COLLATE NOCASE UNIQUE,
    description TEXT NOT NULL DEFAULT '',
    total_micros INTEGER NOT NULL CHECK(total_micros BETWEEN 1 AND $_maxLendingQuantityMicros),
    available_micros INTEGER NOT NULL CHECK(available_micros BETWEEN 0 AND total_micros),
    unit TEXT NOT NULL DEFAULT 'item',
    unit_price_cents INTEGER NOT NULL DEFAULT 0 CHECK(unit_price_cents BETWEEN 0 AND $maxStoredUnits)
  )''',
  '''CREATE TABLE borrowings (
    id INTEGER PRIMARY KEY,
    item_id INTEGER NOT NULL REFERENCES lending_items(id),
    customer_id INTEGER NOT NULL REFERENCES customers(id),
    quantity_micros INTEGER NOT NULL CHECK(quantity_micros BETWEEN 1 AND $_maxLendingQuantityMicros),
    unit TEXT NOT NULL DEFAULT 'item',
    unit_price_cents INTEGER NOT NULL DEFAULT 0 CHECK(unit_price_cents BETWEEN 0 AND $maxStoredUnits),
    amount_cents INTEGER NOT NULL DEFAULT 0 CHECK(amount_cents BETWEEN 0 AND $maxStoredUnits),
    condition TEXT NOT NULL DEFAULT 'Good',
    due_date TEXT NOT NULL,
    borrowed_at TEXT NOT NULL,
    notes TEXT NOT NULL DEFAULT ''
  )''',
  'CREATE INDEX borrowings_customer ON borrowings(customer_id)',
  'CREATE INDEX borrowings_due ON borrowings(due_date)',
  '''CREATE TABLE item_returns (
    id INTEGER PRIMARY KEY,
    borrowing_id INTEGER NOT NULL REFERENCES borrowings(id),
    quantity_micros INTEGER NOT NULL CHECK(quantity_micros BETWEEN 1 AND $_maxLendingQuantityMicros),
    condition TEXT NOT NULL CHECK(condition IN ('GOOD', 'DAMAGED', 'MISSING')),
    returned_at TEXT NOT NULL,
    notes TEXT NOT NULL DEFAULT ''
  )''',
  'CREATE INDEX item_returns_borrowing ON item_returns(borrowing_id)',
];

class LendingStore {
  LendingStore(this._db, this._now);

  final Database _db;
  final DateTime Function() _now;

  Future<List<Row>> listItems() async => (await _db.query(
        'lending_items',
        orderBy: 'name COLLATE NOCASE, id',
      ))
          .map(_item)
          .toList();

  Future<Row> saveItem(
      {Object? id,
      required String name,
      required Object? total,
      String unit = 'item',
      Object? unitPrice = '0'}) async {
    final totalMicros = _quantityMicros(total);
    final priceCents = minorUnits(unitPrice, field: 'unit price');
    if (priceCents < 0) {
      throw const LocalDataException('The unit price cannot be negative.');
    }
    final label = cleanText(name, field: 'an item name', maxLength: 160);
    final measurement = cleanText(unit, field: 'a measurement unit', maxLength: 32);
    try {
      return await _db.transaction((txn) async {
        var availableMicros = totalMicros;
        final updating = id != null;
        final itemId = updating ? localId(id, 'lending item') : null;
        if (itemId != null) {
          final old = await _find(txn, 'lending_items', itemId, 'Lending item');
          if (measurement != old['unit']) {
            final loans = Sqflite.firstIntValue(await txn.rawQuery(
                  'SELECT COUNT(*) FROM borrowings WHERE item_id = ?',
                  [itemId],
                )) ??
                0;
            if (loans > 0) {
              throw const LocalDataException(
                'The measurement unit cannot change after lending history exists.',
              );
            }
          }
          availableMicros = totalMicros -
              (old['total_micros'] as int) +
              (old['available_micros'] as int);
          if (availableMicros < 0) {
            throw const LocalDataException(
                'Cannot remove more than the available quantity.');
          }
        }
        final fields = {
          'name': label,
          'total_micros': totalMicros,
          'available_micros': availableMicros,
          'unit': measurement,
          'unit_price_cents': priceCents,
        };
        if (itemId == null) {
          return _item({
            ...fields,
            'id': await txn.insert('lending_items', fields),
          });
        }
        await txn.update('lending_items', fields,
            where: 'id = ?', whereArgs: [itemId]);
        return _item({...fields, 'id': itemId});
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw const LocalDataException(
            'That lending item name is already in use.');
      }
      rethrow;
    }
  }

  Future<int> borrow(
      {required Object? itemId,
      required Object? customerId,
      required Object? quantity,
      required DateTime? dueDate,
      String condition = 'Good'}) async {
    final quantityMicros = _quantityMicros(quantity);
    final item = localId(itemId, 'lending item');
    final customer = localId(customerId, 'customer');
    final note =
        cleanText(condition, field: 'the lending condition', maxLength: 160);
    return _db.transaction((txn) async {
      final now = _now();
      final due = dueDate == null ? '' : apiDate(dueDate);
      if (dueDate != null && due.compareTo(businessDay(now)) < 0) {
        throw const LocalDataException(
            'The due date cannot precede the borrowing date.');
      }
      final row = await _find(txn, 'lending_items', item, 'Lending item');
      await _find(txn, 'customers', customer, 'Customer');
      final priceCents = row['unit_price_cents'] as int;
      final amountCents = _amountCents(quantityMicros, priceCents);
      return txn.insert('borrowings', {
        'item_id': item,
        'customer_id': customer,
        'quantity_micros': quantityMicros,
        'unit': row['unit'],
        'unit_price_cents': priceCents,
        'amount_cents': amountCents,
        'due_date': due,
        'condition': note,
        'borrowed_at': timestamp(now),
      });
    });
  }

  Future<int> recordReturn(
      {required Object? borrowingId,
      required Object? quantity,
      required String condition}) async {
    final quantityMicros = _quantityMicros(quantity);
    if (!const {'GOOD', 'DAMAGED', 'MISSING'}.contains(condition)) {
      throw const LocalDataException('Choose a return condition.');
    }
    final loanId = localId(borrowingId, 'borrowing');
    return _db.transaction((txn) async {
      final loan = await _find(txn, 'borrowings', loanId, 'Borrowing');
      final returned = Sqflite.firstIntValue(await txn.rawQuery(
            'SELECT COALESCE(SUM(quantity_micros), 0) FROM item_returns WHERE borrowing_id = ?',
            [loanId],
          )) ??
          0;
      if (quantityMicros > (loan['quantity_micros'] as int) - returned) {
        throw const LocalDataException('Quantity exceeds outstanding items.');
      }
      return txn.insert('item_returns', {
        'borrowing_id': loanId,
        'quantity_micros': quantityMicros,
        'condition': condition,
        'returned_at': timestamp(_now()),
      });
    });
  }

  Future<List<Row>> listBorrowings({Object? customerId}) =>
      _db.transaction((txn) async {
        final filtered = customerId != null;
        final where = filtered ? 'WHERE b.customer_id = ?' : '';
        final args = [if (filtered) localId(customerId, 'customer')];
        final loans = await txn.rawQuery('''
          SELECT b.*, i.name AS item, c.name AS customer FROM borrowings b
          JOIN lending_items i ON i.id = b.item_id JOIN customers c ON c.id = b.customer_id
          $where ORDER BY b.borrowed_at DESC, b.id DESC
        ''', args);
        final returns = <int, List<Row>>{};
        if (loans.isNotEmpty) {
          final history = await txn.rawQuery('''
            SELECT r.*, r.returned_at AS created_at FROM item_returns r
            JOIN borrowings b ON b.id = r.borrowing_id
            $where ORDER BY r.returned_at, r.id
          ''', args);
          for (final row in history) {
            returns.putIfAbsent(row['borrowing_id'] as int, () => []).add(row);
          }
        }
        final today = businessDay(_now());
        return [
          for (final loan in loans)
            _borrowing(loan, returns[loan['id']] ?? const [], today)
        ];
      });
}

Row _borrowing(Row loan, List<Row> returns, String today) {
  final quantityMicros = loan['quantity_micros'] as int;
  final outstandingMicros = quantityMicros -
      returns.fold<int>(0, (sum, row) => sum + (row['quantity_micros'] as int));
  final mappedReturns = [
    for (final row in returns)
      {
        ...row,
        'quantity': quantityValue(row['quantity_micros'] as int),
      },
  ];
  return {
    ...loan,
    'quantity': quantityValue(quantityMicros),
    'outstanding': quantityValue(outstandingMicros),
    'unit_price': moneyText(loan['unit_price_cents'] as int),
    'amount': moneyText(loan['amount_cents'] as int),
    'borrowed_on': loan['borrowed_at'],
    'returns': mappedReturns,
    'status': _status(outstandingMicros, loan['due_date'] as String, today,
        returns.isNotEmpty),
  };
}

String _status(int outstanding, String dueDate, String today, bool hasReturns) {
  if (outstanding == 0) return 'RETURNED';
  if (dueDate.isNotEmpty && dueDate.compareTo(today) < 0) return 'OVERDUE';
  return hasReturns ? 'PARTIALLY_RETURNED' : 'OUT';
}

Row _item(Row item) {
  final totalMicros = item['total_micros'] as int;
  return {
    ...item,
    'total': quantityValue(totalMicros),
    'available': quantityValue(item['available_micros'] as int),
    'unit_price': moneyText(item['unit_price_cents'] as int),
    'total_value': moneyText(_amountCents(
      totalMicros,
      item['unit_price_cents'] as int,
    )),
  };
}

int _quantityMicros(Object? quantity) {
  final raw = quantity?.toString().trim() ?? '';
  if (raw.length > 40 || !_quantityPattern.hasMatch(raw)) {
    throw const LocalDataException('Enter a valid quantity.');
  }
  final scaled = Decimal.parse(raw).shift(6);
  if (!scaled.isInteger) {
    throw const LocalDataException(
        'Use at most 6 decimal places for quantity.');
  }
  final units = scaled.toBigInt();
  if (units < BigInt.one ||
      units > BigInt.from(_maxLendingQuantityMicros)) {
    throw const LocalDataException('Enter a positive quantity.');
  }
  return units.toInt();
}

int _amountCents(int quantityMicros, int priceCents) {
  final amount = (BigInt.from(quantityMicros) * BigInt.from(priceCents) +
          BigInt.from(_quantityScale ~/ 2)) ~/
      BigInt.from(_quantityScale);
  if (amount > BigInt.from(maxStoredUnits)) {
    throw const LocalDataException('The lending item value is too large.');
  }
  return amount.toInt();
}

Future<Row> _find(
    DatabaseExecutor db, String table, int id, String label) async {
  final rows = await db.query(table, where: 'id = ?', whereArgs: [id]);
  if (rows.isEmpty) throw LocalDataException('$label not found.');
  return rows.single;
}
