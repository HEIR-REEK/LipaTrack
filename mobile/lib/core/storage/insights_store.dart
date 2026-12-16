import 'package:decimal/decimal.dart';
import 'package:sqflite/sqflite.dart';

import '../formatting.dart';
import 'storage_values.dart';

const insightsSchema = [
  '''CREATE TABLE notifications (
    id INTEGER PRIMARY KEY,
    kind TEXT NOT NULL,
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    entity_id INTEGER,
    payment_id INTEGER UNIQUE REFERENCES payments(id),
    dedupe_key TEXT NOT NULL UNIQUE,
    created_at TEXT NOT NULL,
    read_at TEXT
  )''',
  'CREATE INDEX notifications_unread ON notifications(read_at)',
];

/// Computes the dashboard and alert feed directly from this business's ledger.
/// Alerts are generated in-app (no push server or background worker).
class InsightsStore {
  InsightsStore(this._db, this._now);

  final Database _db;
  final DateTime Function() _now;

  Future<Row> dashboard({required String business, required String role}) {
    final now = _now();
    final date = businessDate(now);
    final day = _dayText(date);
    return _db.transaction((txn) async {
      final sales = await _salesToday(txn, date);
      final debts = await txn.rawQuery('''
        SELECT original_cents - paid_cents AS balance, created_at, due_date
        FROM debts WHERE original_cents > paid_cents
      ''');
      final borrowings = await _outstandingBorrowings(txn);
      var debtTotal = BigInt.zero;
      var overdueCount = 0;
      for (final debt in debts) {
        debtTotal += BigInt.from(debt['balance'] as int);
        if (paymentPastDue(
            asOf: now,
            createdAt: debt['created_at'] as String,
            dueDate: debt['due_date'] as String?)) {
          overdueCount++;
        }
      }
      return {
        'business': business,
        'role': role,
        'date': day,
        'sales_today': {
          'count': sales.count,
          'cash': _money(sales.cash),
          'credit': _money(sales.credit),
          'total': _money(sales.cash + sales.credit),
        },
        'outstanding_debts': {
          'total': _money(debtTotal),
          'count': debts.length,
          'overdue_count': overdueCount,
        },
        'total_customers': await _count(txn, 'SELECT COUNT(*) FROM customers'),
        'low_stock_count': await _count(txn,
            'SELECT COUNT(*) FROM products WHERE stock_micros <= threshold_micros'),
        'items_out_count': quantityValue(
          borrowings.fold<int>(
            0,
            (total, row) => total + (row['outstanding_micros'] as int),
          ),
        ),
        'overdue_borrowings_count': borrowings
            .where((row) => (row['due_date'] as String).compareTo(day) < 0)
            .length,
        'unread_notifications': await _unread(txn),
      };
    });
  }

  Future<Row> notifications() => _db.transaction((txn) async {
        await _generate(txn);
        return {
          'unread_count': await _unread(txn),
          'notifications': await txn.query('notifications',
              orderBy: 'created_at DESC, id DESC', limit: 100),
        };
      });

  Future<void> markRead(String id) async {
    await _db.update(
      'notifications',
      {'read_at': timestamp(_now())},
      where: 'id = ? AND read_at IS NULL',
      whereArgs: [localId(id, 'notification')],
    );
  }

  Future<int> markAllRead() => _db.update(
        'notifications',
        {'read_at': timestamp(_now())},
        where: 'read_at IS NULL',
      );

  Future<void> _generate(Transaction txn) async {
    final now = _now();
    final date = businessDate(now);
    final day = _dayText(date);
    final batch = txn.batch();

    void addAlert(String kind, String title, String body, String key,
        {int? entityId, int? paymentId, String? createdAt}) {
      batch.insert(
          'notifications',
          {
            'kind': kind,
            'title': title,
            'body': body,
            'entity_id': entityId,
            'payment_id': paymentId,
            'dedupe_key': key,
            'created_at': createdAt ?? timestamp(now),
          },
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    for (final row in await _lowStock(txn)) {
      final id = row['id'] as int;
      final qty = qtyText(row['stock_micros'] as int);
      final threshold = qtyText(row['threshold_micros'] as int);
      final unit = row['unit'];
      addAlert('LOW_STOCK', 'Low stock: ${row['name']}',
          '$qty $unit remaining (threshold $threshold).', 'stock:$id:$day',
          entityId: id);
    }
    final overdueDebts = await txn.rawQuery('''
      SELECT d.id, d.original_cents - d.paid_cents AS balance, d.created_at, d.due_date, c.name
      FROM debts d JOIN customers c ON c.id = d.customer_id
      WHERE d.original_cents > d.paid_cents AND (d.due_date < ? OR (d.due_date IS NULL AND d.created_at < ?))
    ''', [day, paymentCutoff(now)]);
    for (final row in overdueDebts) {
      final id = row['id'] as int;
      final age = date
          .difference(businessDate(DateTime.parse(row['created_at'] as String)))
          .inDays;
      final balance = formatKsh(moneyText(row['balance'] as int));
      final dueDate = row['due_date'] as String?;
      final when = dueDate == null
          ? 'Saved $age days ago.'
          : 'Due ${formatDay(dueDate)}.';
      addAlert('OVERDUE_DEBT', 'Payment overdue: ${row['name']}',
          '$balance still owed. $when', 'debt:$id:$day',
          entityId: id);
    }
    for (final row in await _outstandingBorrowings(txn)) {
      if ((row['due_date'] as String).compareTo(day) >= 0) continue;
      final id = row['id'] as int;
      addAlert(
          'OVERDUE_BORROWING',
          'Overdue item: ${row['item']}',
          '${row['customer']} has ${row['outstanding']} unreturned (due ${row['due_date']}).',
          'loan:$id:$day',
          entityId: id);
    }

    // Payments are append-only. Advance from the latest alerted payment rather
    // than rescanning payment history on each refresh.
    final payments = await txn.rawQuery('''
      SELECT p.id, p.debt_id, p.amount_cents, p.paid_at, c.name
      FROM payments p JOIN debts d ON d.id = p.debt_id
      JOIN customers c ON c.id = d.customer_id
      WHERE p.id > (SELECT COALESCE(MAX(payment_id), 0) FROM notifications)
      ORDER BY p.id
    ''');
    for (final row in payments) {
      final id = row['id'] as int;
      final amount = formatKsh(moneyText(row['amount_cents'] as int));
      addAlert('NEW_REPAYMENT', 'Payment saved', '${row['name']} paid $amount.',
          'payment:$id',
          entityId: row['debt_id'] as int,
          paymentId: id,
          createdAt: row['paid_at'] as String);
    }

    final sales = await _salesToday(txn, date);
    final paid = await txn.query('payments',
        columns: ['amount_cents'],
        where: 'paid_at >= ? AND paid_at < ?',
        whereArgs: _range(date));
    var repayments = BigInt.zero;
    for (final payment in paid) {
      repayments += BigInt.from(payment['amount_cents'] as int);
    }
    if (sales.count > 0 || repayments > BigInt.zero) {
      final cash = formatKsh(_money(sales.cash));
      final credit = formatKsh(_money(sales.credit));
      final key = 'summary:$day';
      final body =
          '${sales.count} sales ($cash cash, $credit to be paid later). '
          'Payments received: ${formatKsh(_money(repayments))}.';
      addAlert('DAILY_SUMMARY', 'Daily sales summary ($day)', body, key);
      // Keep the body current without recreating the alert or resetting it to unread.
      batch.update('notifications', {'body': body},
          where: 'dedupe_key = ? AND body != ?', whereArgs: [key, body]);
    }
    await batch.commit(noResult: true);
  }

  Future<List<Row>> _lowStock(DatabaseExecutor db) => db.rawQuery('''
    SELECT p.id, p.name, p.category, p.stock_micros, p.threshold_micros, u.name AS unit
    FROM products p JOIN units u ON u.id = p.unit_id
    WHERE p.stock_micros <= p.threshold_micros
    ORDER BY p.name COLLATE NOCASE, p.id
  ''');

  Future<List<Row>> _outstandingBorrowings(DatabaseExecutor db) =>
      db.rawQuery('''
    WITH amounts AS (
      SELECT b.id, b.due_date, i.name AS item, c.name AS customer,
        b.quantity_micros - COALESCE((SELECT SUM(r.quantity_micros) FROM item_returns r WHERE r.borrowing_id = b.id), 0) AS outstanding_micros
      FROM borrowings b JOIN lending_items i ON i.id = b.item_id
      JOIN customers c ON c.id = b.customer_id
    )
    SELECT * FROM amounts WHERE outstanding_micros > 0
  ''');

  Future<({int count, BigInt cash, BigInt credit})> _salesToday(
      DatabaseExecutor db, DateTime date) async {
    final rows = await db.query('sales',
        columns: ['total_cents', 'sale_type'],
        where: 'created_at >= ? AND created_at < ?',
        whereArgs: _range(date));
    var cash = BigInt.zero;
    var credit = BigInt.zero;
    for (final row in rows) {
      final amount = BigInt.from(row['total_cents'] as int);
      if (row['sale_type'] == 'CASH') {
        cash += amount;
      } else {
        credit += amount;
      }
    }
    return (count: rows.length, cash: cash, credit: credit);
  }
}

String _money(BigInt cents) =>
    Decimal.fromBigInt(cents).shift(-2).toStringAsFixed(2);
String _dayText(DateTime date) => date.toIso8601String().split('T').first;
String _midnight(DateTime date) =>
    timestamp(date.subtract(const Duration(hours: 3)));
List<String> _range(DateTime date) =>
    [_midnight(date), _midnight(date.add(const Duration(days: 1)))];
Future<int> _unread(DatabaseExecutor db) =>
    _count(db, 'SELECT COUNT(*) FROM notifications WHERE read_at IS NULL');
Future<int> _count(DatabaseExecutor db, String sql) async =>
    Sqflite.firstIntValue(await db.rawQuery(sql)) ?? 0;
