import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../local_data_exception.dart';
import 'inventory_store.dart';
import 'storage_values.dart';

const ledgerSchema = <String>[
  '''CREATE TABLE customers (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL,
    phone TEXT NOT NULL DEFAULT '',
    location TEXT NOT NULL DEFAULT '',
    notes TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL
  )''',
  'CREATE INDEX customers_name ON customers(name COLLATE NOCASE, id)',
  '''CREATE TABLE sales (
    id INTEGER PRIMARY KEY,
    customer_id INTEGER REFERENCES customers(id),
    customer_name TEXT NOT NULL,
    sale_type TEXT NOT NULL CHECK(sale_type IN ('CASH', 'CREDIT')),
    subtotal_cents INTEGER NOT NULL CHECK(subtotal_cents BETWEEN 1 AND $maxStoredUnits),
    discount_cents INTEGER NOT NULL CHECK(discount_cents >= 0 AND discount_cents < subtotal_cents),
    total_cents INTEGER NOT NULL CHECK(total_cents = subtotal_cents - discount_cents),
    created_at TEXT NOT NULL,
    request_key TEXT NOT NULL UNIQUE,
    fingerprint TEXT NOT NULL,
    CHECK(sale_type <> 'CREDIT' OR customer_id IS NOT NULL)
  )''',
  'CREATE INDEX sales_history ON sales(created_at DESC, id DESC)',
  'CREATE INDEX sales_customer_history ON sales(customer_id, created_at DESC, id DESC)',
  '''CREATE TABLE sale_lines (
    id INTEGER PRIMARY KEY,
    sale_id INTEGER NOT NULL REFERENCES sales(id),
    position INTEGER NOT NULL,
    product_id INTEGER NOT NULL,
    name TEXT NOT NULL,
    unit TEXT NOT NULL,
    quantity_micros INTEGER NOT NULL CHECK(quantity_micros BETWEEN 1 AND $maxStoredUnits),
    stock_unit TEXT NOT NULL,
    stock_quantity_micros INTEGER NOT NULL CHECK(stock_quantity_micros BETWEEN 1 AND $maxStoredUnits),
    unit_price_cents INTEGER NOT NULL CHECK(unit_price_cents BETWEEN 1 AND $maxStoredUnits),
    line_total_cents INTEGER NOT NULL CHECK(line_total_cents BETWEEN 1 AND $maxStoredUnits),
    UNIQUE(sale_id, position)
  )''',
  ...debtLedgerSchema,
];

/// Reused when rebuilding the debt ledger of a v1 business database.
const debtLedgerSchema = <String>[
  '''CREATE TABLE debts (
    id INTEGER PRIMARY KEY,
    sale_id INTEGER UNIQUE REFERENCES sales(id),
    customer_id INTEGER NOT NULL REFERENCES customers(id),
    original_cents INTEGER NOT NULL CHECK(original_cents BETWEEN 1 AND $maxStoredUnits),
    paid_cents INTEGER NOT NULL DEFAULT 0 CHECK(paid_cents BETWEEN 0 AND original_cents),
    created_at TEXT NOT NULL,
    due_date TEXT CHECK(due_date IS NULL OR (
      due_date BETWEEN '0001-01-01' AND '9999-12-31' AND date(due_date, '+0 days') IS due_date
    )),
    note TEXT NOT NULL DEFAULT '',
    loan_request_key TEXT UNIQUE
  )''',
  'CREATE INDEX debts_history ON debts(created_at DESC, id DESC)',
  'CREATE INDEX debts_customer_history ON debts(customer_id, created_at DESC, id DESC)',
  '''CREATE TABLE payments (
    id INTEGER PRIMARY KEY,
    debt_id INTEGER NOT NULL REFERENCES debts(id),
    amount_cents INTEGER NOT NULL CHECK(amount_cents BETWEEN 1 AND $maxStoredUnits),
    method TEXT NOT NULL CHECK(method IN ('CASH', 'MPESA')),
    reference TEXT,
    verification TEXT NOT NULL DEFAULT 'MANUAL' CHECK(verification = 'MANUAL'),
    paid_at TEXT NOT NULL,
    request_key TEXT NOT NULL UNIQUE
  )''',
  'CREATE INDEX payments_debt_history ON payments(debt_id, paid_at, id)',
  'CREATE INDEX payments_history ON payments(paid_at, id)',
];

class LedgerStore {
  LedgerStore(this._db, this._inventory, this._now);

  final Database _db;
  final InventoryStore _inventory;
  final DateTime Function() _now;

  Future<List<Row>> listCustomers() =>
      _db.query('customers', orderBy: 'name COLLATE NOCASE, id');

  Future<Row> getCustomer(Object? id) =>
      _record(_db, 'customers', localId(id, 'Customer'), 'Customer');

  Future<Row> saveCustomer({
    Object? id,
    required String name,
    String phone = '',
    String location = '',
    String notes = '',
  }) async {
    final customerId = id == null ? null : localId(id, 'Customer');
    final fields = <String, Object?>{
      'name': cleanText(name, field: 'Customer name', maxLength: 160),
      'phone':
          cleanText(phone, field: 'Phone', maxLength: 40, requiredValue: false),
      'location': cleanText(location,
          field: 'Location', maxLength: 160, requiredValue: false),
      'notes': cleanText(notes,
          field: 'Notes', maxLength: 1000, requiredValue: false),
    };
    return _db.transaction((txn) async {
      if (customerId == null) {
        final newId = await txn.insert('customers', {
          ...fields,
          'created_at': timestamp(_now()),
        });
        return _record(txn, 'customers', newId, 'Customer');
      }
      await txn.update('customers', fields,
          where: 'id = ?', whereArgs: [customerId]);
      return _record(txn, 'customers', customerId, 'Customer');
    });
  }

  Future<List<Row>> listSales({Object? customerId}) async {
    final id = customerId == null ? null : localId(customerId, 'Customer');
    final rows = await _db.query(
      'sales',
      where: id == null ? null : 'customer_id = ?',
      whereArgs: id == null ? null : [id],
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(_saleSummary).toList();
  }

  Future<Row> getSale(Object? id) async {
    final saleId = localId(id, 'Sale');
    return _db.transaction((txn) async {
      final sale = await _record(txn, 'sales', saleId, 'Sale');
      return _receipt(txn, sale);
    });
  }

  /// Writes the receipt, stock changes and any credit debt as one transaction.
  Future<Row> checkout({
    required String saleType,
    Object? customerId,
    required List<Row> items,
    Object? discount = '0',
    required String requestKey,
    bool canDiscount = true,
  }) async {
    _validateKey(requestKey);
    if (saleType != 'CASH' && saleType != 'CREDIT') {
      throw const LocalDataException('Choose cash or credit for the sale.');
    }
    final id = customerId == null ? null : localId(customerId, 'Customer');
    if (saleType == 'CREDIT' && id == null) {
      throw const LocalDataException('Choose a customer for a credit sale.');
    }
    if (items.isEmpty || items.length > 100) {
      throw const LocalDataException('A sale needs between 1 and 100 items.');
    }
    final discountCents = minorUnits(discount, field: 'Discount');
    if (discountCents < 0) {
      throw const LocalDataException('Discount cannot be negative.');
    }
    if (discountCents > 0 && !canDiscount) {
      throw const LocalDataException('Discounts require an owner or manager.');
    }
    final lines = items.map(_saleLineInput).toList();
    // Compare normalized values so e.g. 1 and 1.00 replay the same request.
    final fingerprint = jsonEncode([
      saleType,
      id,
      discountCents,
      for (final line in lines)
        [line.productId, line.unitId, line.quantityMicros, line.expectedCents],
    ]);
    return _db.transaction((txn) async {
      final prior = await txn.query('sales',
          where: 'request_key = ?', whereArgs: [requestKey], limit: 1);
      if (prior.isNotEmpty) {
        if (prior.single['fingerprint'] != fingerprint) {
          throw const LocalDataException(
              'This request key was used for a different sale.');
        }
        return _receipt(txn, prior.single);
      }

      final customer =
          id == null ? null : await _record(txn, 'customers', id, 'Customer');
      final createdAt = timestamp(_now());
      final snapshots = <Row>[];
      var subtotal = 0;
      for (final line in lines) {
        final expectedCents = line.expectedCents;
        final item = await _inventory.takeForSale(
          txn,
          productId: line.productId,
          unitId: line.unitId,
          quantity: qtyText(line.quantityMicros),
          expectedPrice:
              expectedCents == null ? null : moneyText(expectedCents),
        );
        final lineTotal = item['line_total_cents'] as int;
        if (lineTotal <= 0) {
          throw const LocalDataException(
              'A line total must be at least KSh 0.01.');
        }
        if (lineTotal > maxStoredUnits - subtotal) {
          throw const LocalDataException('Sale subtotal is too large.');
        }
        subtotal += lineTotal;
        snapshots.add({
          'product_id': item['product_id'],
          'name': item['name'],
          'unit': item['unit'],
          'quantity_micros': line.quantityMicros,
          'stock_unit': item['stock_unit'],
          'stock_quantity_micros':
              microUnits(item['stock_quantity'], field: 'Stock quantity'),
          'unit_price_cents':
              minorUnits(item['unit_price'], field: 'Unit price'),
          'line_total_cents': lineTotal,
        });
      }
      if (discountCents >= subtotal) {
        throw const LocalDataException(
            'Discount must be smaller than the subtotal.');
      }
      final total = subtotal - discountCents;
      final sale = <String, Object?>{
        'customer_id': id,
        'customer_name': customer?['name'] ?? 'Walk-in',
        'sale_type': saleType,
        'subtotal_cents': subtotal,
        'discount_cents': discountCents,
        'total_cents': total,
        'created_at': createdAt,
        'request_key': requestKey,
        'fingerprint': fingerprint,
      };
      final saleId = await txn.insert('sales', sale);
      for (var i = 0; i < snapshots.length; i++) {
        await txn.insert(
            'sale_lines', {'sale_id': saleId, 'position': i, ...snapshots[i]});
      }
      if (saleType == 'CREDIT') {
        await txn.insert('debts', {
          'sale_id': saleId,
          'customer_id': id,
          'original_cents': total,
          'created_at': createdAt,
        });
      }
      return _receipt(txn, {...sale, 'id': saleId});
    });
  }

  /// Records principal owed without making a sale or touching stock.
  Future<Row> lendMoney({
    required Object? customerId,
    required Object? amount,
    String? dueDate,
    String note = '',
    required String requestKey,
  }) async {
    _validateKey(requestKey);
    final id = localId(customerId, 'customer');
    final cents = minorUnits(amount, field: 'loan amount');
    if (cents <= 0) {
      throw const LocalDataException('Enter a loan amount greater than zero.');
    }
    if (dueDate != null) _validateLoanDueDate(dueDate);
    final text =
        cleanText(note, field: 'note', maxLength: 1000, requiredValue: false);

    return _db.transaction((txn) async {
      final prior = await txn.query('debts',
          where: 'loan_request_key = ?', whereArgs: [requestKey], limit: 1);
      if (prior.isNotEmpty) {
        final debt = prior.single;
        if (debt['sale_id'] != null ||
            debt['customer_id'] != id ||
            debt['original_cents'] != cents ||
            debt['due_date'] != dueDate ||
            debt['note'] != text) {
          throw const LocalDataException(
              'This request key was used for a different loan.');
        }
        return _debtDetail(txn, debt['id'] as int);
      }

      // Check today's date only for a new loan, not a retry after its due date.
      final now = _now();
      if (dueDate != null && dueDate.compareTo(businessDay(now)) < 0) {
        throw const LocalDataException('The due date cannot be in the past.');
      }
      await _record(txn, 'customers', id, 'Customer');
      final debtId = await txn.insert('debts', {
        'customer_id': id,
        'original_cents': cents,
        'created_at': timestamp(now),
        'due_date': dueDate,
        'note': text,
        'loan_request_key': requestKey,
      });
      return _debtDetail(txn, debtId);
    });
  }

  Future<List<Row>> listDebts({
    Object? customerId,
    String? status,
    bool includePayments = false,
    bool outstandingOnly = false,
    bool overdueOnly = false,
  }) async {
    final id = customerId == null ? null : localId(customerId, 'Customer');
    final overdueAsOf = overdueOnly ? _now() : null;
    Future<List<Row>> query(DatabaseExecutor db) => _debts(
          db,
          customerId: id,
          status: status,
          includePayments: includePayments,
          outstandingOnly: outstandingOnly,
          overdueAsOf: overdueAsOf,
        );
    return includePayments ? _db.transaction(query) : query(_db);
  }

  Future<Row> getDebt(Object? id) async {
    final debtId = localId(id, 'Debt');
    return _db.transaction((txn) => _debtDetail(txn, debtId));
  }

  /// Records a cash or externally received M-Pesa repayment, never verifies it.
  Future<Row> repay({
    required Object? debtId,
    required Object? amount,
    required String method,
    String? reference,
    required String requestKey,
  }) async {
    _validateKey(requestKey);
    final id = localId(debtId, 'Debt');
    final cents = minorUnits(amount, field: 'Payment amount');
    if (cents <= 0) {
      throw const LocalDataException(
          'Enter a payment amount greater than zero.');
    }
    if (method != 'CASH' && method != 'MPESA') {
      throw const LocalDataException('Choose cash or manual M-Pesa.');
    }
    final text = cleanText(reference ?? '',
        field: 'Payment reference', maxLength: 100, requiredValue: false);
    final paymentReference = text.isEmpty ? null : text;
    return _db.transaction((txn) async {
      final prior = await txn.query('payments',
          where: 'request_key = ?', whereArgs: [requestKey], limit: 1);
      if (prior.isNotEmpty) {
        final payment = prior.single;
        if (payment['debt_id'] != id ||
            payment['amount_cents'] != cents ||
            payment['method'] != method ||
            payment['reference'] != paymentReference) {
          throw const LocalDataException(
              'This request key was used for a different repayment.');
        }
        return _debtDetail(txn, id);
      }
      final debt = await _record(txn, 'debts', id, 'Debt');
      final paid = debt['paid_cents'] as int;
      if (cents > (debt['original_cents'] as int) - paid) {
        throw const LocalDataException(
            'Payment exceeds the outstanding balance.');
      }
      await txn.insert('payments', {
        'debt_id': id,
        'amount_cents': cents,
        'method': method,
        'reference': paymentReference,
        'paid_at': timestamp(_now()),
        'request_key': requestKey,
      });
      await txn.update('debts', {'paid_cents': paid + cents},
          where: 'id = ?', whereArgs: [id]);
      return _debtDetail(txn, id);
    });
  }
}

Future<Row> _record(
    DatabaseExecutor db, String table, int id, String label) async {
  final rows =
      await db.query(table, where: 'id = ?', whereArgs: [id], limit: 1);
  if (rows.isEmpty) throw LocalDataException('$label not found.');
  return rows.single;
}

void _validateKey(String key) {
  if (key.isEmpty || key.length > 128 || RegExp(r'\s').hasMatch(key)) {
    throw const LocalDataException('Invalid request key.');
  }
}

final _loanDatePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

void _validateLoanDueDate(String date) {
  final parsed = _loanDatePattern.hasMatch(date)
      ? DateTime.tryParse('${date}T00:00:00Z')
      : null;
  // DateTime.tryParse normalizes invalid dates such as February 30.
  if (parsed == null || parsed.year < 1 || businessDay(parsed) != date) {
    throw const LocalDataException('Enter a valid due date (YYYY-MM-DD).');
  }
}

typedef _SaleLineInput = ({
  int productId,
  int unitId,
  int quantityMicros,
  int? expectedCents
});

_SaleLineInput _saleLineInput(Row item) {
  final quantity = microUnits(item['quantity'], field: 'Quantity');
  if (quantity <= 0) {
    throw const LocalDataException('Sale quantity must be greater than zero.');
  }
  final expected = item['expected_price'];
  final price =
      expected == null ? null : minorUnits(expected, field: 'Expected price');
  if (price != null && price < 0) {
    throw const LocalDataException('Expected price cannot be negative.');
  }
  return (
    productId: localId(item['product_id'], 'Product'),
    unitId: localId(item['unit_id'], 'Unit'),
    quantityMicros: quantity,
    expectedCents: price,
  );
}

Row _saleSummary(Row sale) => {
      'id': sale['id'],
      'customer_id': sale['customer_id'],
      'customer_name': sale['customer_name'],
      'sale_type': sale['sale_type'],
      'subtotal': moneyText(sale['subtotal_cents'] as int),
      'discount': moneyText(sale['discount_cents'] as int),
      'total': moneyText(sale['total_cents'] as int),
      'created_at': sale['created_at'],
    };

Future<Row> _receipt(DatabaseExecutor db, Row sale) async {
  final lines = await db.query('sale_lines',
      where: 'sale_id = ?', whereArgs: [sale['id']], orderBy: 'position');
  return {
    ..._saleSummary(sale),
    'items': [
      for (final line in lines)
        {
          'product_id': line['product_id'],
          'name': line['name'],
          'unit': line['unit'],
          'quantity': qtyText(line['quantity_micros'] as int),
          'stock_unit': line['stock_unit'],
          'stock_quantity': qtyText(line['stock_quantity_micros'] as int),
          'unit_price': moneyText(line['unit_price_cents'] as int),
          'line_total': moneyText(line['line_total_cents'] as int),
        },
    ],
  };
}

Future<List<Row>> _debts(
  DatabaseExecutor db, {
  int? id,
  int? customerId,
  String? status,
  bool includePayments = false,
  bool outstandingOnly = false,
  DateTime? overdueAsOf,
}) async {
  final statusCondition = switch (status) {
    null => null,
    'UNPAID' => 'd.paid_cents = 0',
    'PARTIALLY_PAID' => 'd.paid_cents > 0 AND d.paid_cents < d.original_cents',
    'PAID' => 'd.paid_cents = d.original_cents',
    _ => throw const LocalDataException('Invalid debt status.'),
  };
  final conditions = [
    if (id != null) 'd.id = ?',
    if (customerId != null) 'd.customer_id = ?',
    if (statusCondition != null) statusCondition,
    if (outstandingOnly || overdueAsOf != null)
      'd.paid_cents < d.original_cents',
    if (overdueAsOf != null)
      '(d.due_date < ? OR (d.due_date IS NULL AND d.created_at < ?))',
  ];
  final where = conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}';
  final args = [
    if (id != null) id,
    if (customerId != null) customerId,
    if (overdueAsOf != null) ...[
      businessDay(overdueAsOf),
      paymentCutoff(overdueAsOf),
    ],
  ];
  final rows = await db.rawQuery('''
    SELECT d.*, c.name AS customer_name FROM debts d
    JOIN customers c ON c.id = d.customer_id
    $where ORDER BY d.created_at DESC, d.id DESC
  ''', args);
  final history = <int, List<Row>>{};
  if (includePayments && rows.isNotEmpty) {
    final payments = await db.rawQuery('''
      SELECT p.* FROM payments p JOIN debts d ON d.id = p.debt_id
      $where ORDER BY p.paid_at, p.id
    ''', args);
    for (final payment in payments) {
      history.putIfAbsent(payment['debt_id'] as int, () => []).add({
        'id': payment['id'],
        'amount': moneyText(payment['amount_cents'] as int),
        'method': payment['method'],
        'reference': payment['reference'],
        'verification': payment['verification'],
        'created_at': payment['paid_at'],
      });
    }
  }
  return [
    for (final row in rows) _debtSummary(row, history[row['id']] ?? const []),
  ];
}

Row _debtSummary(Row debt, List<Row> payments) {
  final paid = debt['paid_cents'] as int;
  final original = debt['original_cents'] as int;
  return {
    'id': debt['id'],
    'sale_id': debt['sale_id'],
    'customer_id': debt['customer_id'],
    'customer_name': debt['customer_name'],
    'created_at': debt['created_at'],
    'due_date': debt['due_date'],
    'note': debt['note'],
    'original_amount': moneyText(original),
    'amount_paid': moneyText(paid),
    'balance': moneyText(original - paid),
    'status': paid == original
        ? 'PAID'
        : paid == 0
            ? 'UNPAID'
            : 'PARTIALLY_PAID',
    'payments': payments,
  };
}

Future<Row> _debtDetail(DatabaseExecutor db, int id) async {
  final rows = await _debts(db, id: id, includePayments: true);
  if (rows.isEmpty) throw const LocalDataException('Debt not found.');
  return rows.single;
}
