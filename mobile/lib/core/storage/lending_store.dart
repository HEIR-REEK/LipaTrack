import 'package:sqflite/sqflite.dart';

import '../formatting.dart';
import '../local_data_exception.dart';
import 'storage_values.dart';

const _maxItems = 2147483647;
const lendingSchema = <String>[
  '''CREATE TABLE lending_items (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL COLLATE NOCASE UNIQUE,
    description TEXT NOT NULL DEFAULT '',
    total INTEGER NOT NULL CHECK(total BETWEEN 1 AND $_maxItems),
    available INTEGER NOT NULL CHECK(available BETWEEN 0 AND total)
  )''',
  '''CREATE TABLE borrowings (
    id INTEGER PRIMARY KEY,
    item_id INTEGER NOT NULL REFERENCES lending_items(id),
    customer_id INTEGER NOT NULL REFERENCES customers(id),
    quantity INTEGER NOT NULL CHECK(quantity BETWEEN 1 AND $_maxItems),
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
    quantity INTEGER NOT NULL CHECK(quantity BETWEEN 1 AND $_maxItems),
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

  Future<List<Row>> listItems() =>
      _db.query('lending_items', orderBy: 'name COLLATE NOCASE, id');

  Future<Row> saveItem(
      {Object? id, required String name, required int total}) async {
    _validateQuantity(total);
    final label = cleanText(name, field: 'an item name', maxLength: 160);
    try {
      return await _db.transaction((txn) async {
        var available = total;
        final updating = id != null;
        final itemId = updating ? localId(id, 'lending item') : null;
        if (itemId != null) {
          final old = await _find(txn, 'lending_items', itemId, 'Lending item');
          available = total - (old['total'] as int) + (old['available'] as int);
          if (available < 0) {
            throw const LocalDataException(
                'Cannot remove more than the available quantity.');
          }
        }
        final fields = {'name': label, 'total': total, 'available': available};
        if (itemId == null) {
          return {...fields, 'id': await txn.insert('lending_items', fields)};
        }
        await txn.update('lending_items', fields,
            where: 'id = ?', whereArgs: [itemId]);
        return {...fields, 'id': itemId};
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
      required int quantity,
      required DateTime dueDate,
      String condition = 'Good'}) async {
    _validateQuantity(quantity);
    final item = localId(itemId, 'lending item');
    final customer = localId(customerId, 'customer');
    final note =
        cleanText(condition, field: 'the lending condition', maxLength: 160);
    return _db.transaction((txn) async {
      final now = _now();
      final due = apiDate(dueDate);
      if (due.compareTo(businessDay(now)) < 0) {
        throw const LocalDataException(
            'The due date cannot precede the borrowing date.');
      }
      final row = await _find(txn, 'lending_items', item, 'Lending item');
      await _find(txn, 'customers', customer, 'Customer');
      final available = row['available'] as int;
      if (quantity > available) {
        throw const LocalDataException('Not enough items available to lend.');
      }
      await txn.update('lending_items', {'available': available - quantity},
          where: 'id = ?', whereArgs: [item]);
      return txn.insert('borrowings', {
        'item_id': item,
        'customer_id': customer,
        'quantity': quantity,
        'due_date': due,
        'condition': note,
        'borrowed_at': timestamp(now),
      });
    });
  }

  Future<int> recordReturn(
      {required Object? borrowingId,
      required int quantity,
      required String condition}) async {
    _validateQuantity(quantity);
    if (!const {'GOOD', 'DAMAGED', 'MISSING'}.contains(condition)) {
      throw const LocalDataException('Choose a return condition.');
    }
    final loanId = localId(borrowingId, 'borrowing');
    return _db.transaction((txn) async {
      final loan = await _find(txn, 'borrowings', loanId, 'Borrowing');
      final returned = Sqflite.firstIntValue(await txn.rawQuery(
            'SELECT COALESCE(SUM(quantity), 0) FROM item_returns WHERE borrowing_id = ?',
            [loanId],
          )) ??
          0;
      if (quantity > (loan['quantity'] as int) - returned) {
        throw const LocalDataException('Quantity exceeds outstanding items.');
      }
      if (condition == 'GOOD') {
        await txn.rawUpdate(
            'UPDATE lending_items SET available = available + ? WHERE id = ?',
            [quantity, loan['item_id']]);
      }
      return txn.insert('item_returns', {
        'borrowing_id': loanId,
        'quantity': quantity,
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
  final outstanding = (loan['quantity'] as int) -
      returns.fold<int>(0, (sum, row) => sum + (row['quantity'] as int));
  final status = outstanding == 0
      ? 'RETURNED'
      : (loan['due_date'] as String).compareTo(today) < 0
          ? 'OVERDUE'
          : returns.isNotEmpty
              ? 'PARTIALLY_RETURNED'
              : 'OUT';
  return {
    ...loan,
    'borrowed_on': businessDay(DateTime.parse(loan['borrowed_at'] as String)),
    'outstanding': outstanding,
    'status': status,
    'returns': returns,
  };
}

void _validateQuantity(int quantity) {
  if (quantity < 1 || quantity > _maxItems) {
    throw const LocalDataException(
        'Enter a positive whole number of items (up to 2,147,483,647).');
  }
}

Future<Row> _find(
    DatabaseExecutor db, String table, int id, String label) async {
  final rows = await db.query(table, where: 'id = ?', whereArgs: [id]);
  if (rows.isEmpty) throw LocalDataException('$label not found.');
  return rows.single;
}
