import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lipatrack_mobile/core/local_data_exception.dart';
import 'package:lipatrack_mobile/core/storage/business_store.dart';
import 'package:lipatrack_mobile/core/storage/insights_store.dart';
import 'package:lipatrack_mobile/core/storage/inventory_store.dart';
import 'package:lipatrack_mobile/core/storage/ledger_store.dart';
import 'package:lipatrack_mobile/core/storage/local_database.dart';
import 'package:lipatrack_mobile/core/storage/storage_values.dart';
import 'package:lipatrack_mobile/features/auth/local_accounts.dart';
import 'package:lipatrack_mobile/features/debts/debt.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _filename = 'lipatrack_business_1.sqlite';
const _v1Debts = '''CREATE TABLE debts (
  id INTEGER PRIMARY KEY,
  sale_id INTEGER NOT NULL UNIQUE REFERENCES sales(id),
  customer_id INTEGER NOT NULL REFERENCES customers(id),
  original_cents INTEGER NOT NULL CHECK(original_cents BETWEEN 1 AND $maxStoredUnits),
  paid_cents INTEGER NOT NULL DEFAULT 0 CHECK(paid_cents BETWEEN 0 AND original_cents),
  created_at TEXT NOT NULL
)''';
const _v1LendingSchema = <String>[
  '''CREATE TABLE lending_items (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL COLLATE NOCASE UNIQUE,
    description TEXT NOT NULL DEFAULT '',
    total INTEGER NOT NULL CHECK(total BETWEEN 1 AND 2147483647),
    available INTEGER NOT NULL CHECK(available BETWEEN 0 AND total)
  )''',
  '''CREATE TABLE borrowings (
    id INTEGER PRIMARY KEY,
    item_id INTEGER NOT NULL REFERENCES lending_items(id),
    customer_id INTEGER NOT NULL REFERENCES customers(id),
    quantity INTEGER NOT NULL CHECK(quantity BETWEEN 1 AND 2147483647),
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
    quantity INTEGER NOT NULL CHECK(quantity BETWEEN 1 AND 2147483647),
    condition TEXT NOT NULL CHECK(condition IN ('GOOD', 'DAMAGED', 'MISSING')),
    returned_at TEXT NOT NULL,
    notes TEXT NOT NULL DEFAULT ''
  )''',
  'CREATE INDEX item_returns_borrowing ON item_returns(borrowing_id)',
];

Future<Map<String, List<Row>>> _snapshot(
        Database db, List<String> tables) async =>
    {for (final table in tables) table: await db.query(table, orderBy: 'id')};

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late DatabaseFactory factory;
  late DateTime now;
  BusinessStore? store;
  const today = '2026-12-16';
  final rejected = throwsA(isA<LocalDataException>());

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('lipa-money-loans-');
    factory = createDatabaseFactoryFfi();
    await factory.setDatabasesPath(directory.path);
    now = DateTime.utc(2026, 12, 15, 21); // Nairobi midnight.
    store = null;
  });
  tearDown(() async {
    await store?.close();
    await directory.delete(recursive: true);
  });

  Future<BusinessStore> openBusiness() async =>
      store = await BusinessStore.open(factory, 1, now: () => now);
  // The factory returns the already-open connection for this path.
  Future<Database> businessDb() =>
      factory.openDatabase(path.join(directory.path, _filename));

  test('loans share the debt ledger and repay and replay without a sale',
      () async {
    final business = await openBusiness();
    final db = await businessDb();
    expect(await db.getVersion(), 3);
    final ledger = business.ledger;
    final customer = (await ledger.saveCustomer(name: 'Amina'))['id'];
    final product = await business.inventory.createProduct(
      details: const {
        'name': 'Sugar',
        'category': 'Food',
        'cost': '80',
        'price': '100',
        'threshold': '0',
      },
      unit: 'kg',
      quantity: '5',
    );
    final units = (await business.inventory.read())['units'] as List<Row>;
    final kg = units.singleWhere((unit) => unit['name'] == 'kg')['id'];
    final sale = await ledger.checkout(
      saleType: 'CREDIT',
      customerId: customer,
      items: [
        {'product_id': product, 'unit_id': kg, 'quantity': '1'},
      ],
      requestKey: 'credit-sale',
    );
    const unaffected = [
      'sales',
      'sale_lines',
      'products',
      'stock_movements',
      'price_history',
    ];
    final before = await _snapshot(db, unaffected);

    Future<Row> lend(
            {Object? amount = '125.50', String note = ' For fares '}) =>
        ledger.lendMoney(
          customerId: customer,
          amount: amount,
          dueDate: today,
          note: note,
          requestKey: 'loan-1',
        );
    final loan = DebtSummary.fromJson(await lend());
    expect(loan.saleId, isNull);
    expect(loan.isMoneyLent, isTrue);
    expect(loan.dueDate, today);
    expect(loan.note, 'For fares');
    expect(loan.balance, '125.50');
    expect(loan.status, 'UNPAID');
    expect(loan.payments, isEmpty);
    expect((await lend(amount: 125.5, note: 'For fares'))['id'],
        int.parse(loan.id));
    await expectLater(lend(amount: '125.51'), rejected);
    await expectLater(lend(note: 'Different purpose'), rejected);

    final partial = await ledger.repay(
      debtId: loan.id,
      amount: '25.00',
      method: 'MPESA',
      reference: 'LOCAL-25',
      requestKey: 'loan-partial',
    );
    expect(partial['status'], 'PARTIALLY_PAID');
    expect(partial['balance'], '100.50');
    expect(
      await ledger.repay(
        debtId: loan.id,
        amount: '25',
        method: 'MPESA',
        reference: 'LOCAL-25',
        requestKey: 'loan-partial',
      ),
      partial,
    );
    final paid = await ledger.repay(
      debtId: loan.id,
      amount: '100.50',
      method: 'CASH',
      requestKey: 'loan-final',
    );
    expect(paid['status'], 'PAID');
    expect(paid['balance'], '0.00');
    expect(paid['payments'], hasLength(2));

    // A retry after the due date and a restart returns the current debt.
    await business.close();
    now = now.add(const Duration(days: 1));
    final reopened = await openBusiness();
    expect(
      await reopened.ledger.lendMoney(
        customerId: customer,
        amount: '125.5',
        dueDate: today,
        note: 'For fares',
        requestKey: 'loan-1',
      ),
      paid,
    );
    final debts = (await reopened.ledger.listDebts(
      customerId: customer,
      includePayments: true,
    ))
        .map(DebtSummary.fromJson);
    expect(debts, hasLength(2));
    expect(
        debts.singleWhere((debt) => !debt.isMoneyLent).saleId, '${sale['id']}');
    expect(
        debts.singleWhere((debt) => debt.isMoneyLent).payments, hasLength(2));
    expect(await _snapshot(await businessDb(), unaffected), before);
  });

  test('invalid loans write nothing and today is the Nairobi calendar date',
      () async {
    final ledger = (await openBusiness()).ledger;
    final customer = (await ledger.saveCustomer(name: 'Amina'))['id'];
    Future<Row> lend({Object? amount = '1', String? dueDate}) =>
        ledger.lendMoney(
          customerId: customer,
          amount: amount,
          dueDate: dueDate,
          requestKey: 'validate-loan',
        );

    for (final amount in [null, '0', '-1', '0.001', 'NaN']) {
      await expectLater(lend(amount: amount), rejected);
    }
    for (final dueDate in [
      '2026-12-15',
      '2027-02-29',
      '${today}T00:00:00Z',
      ''
    ]) {
      await expectLater(lend(dueDate: dueDate), rejected);
    }
    await expectLater(
      ledger.lendMoney(
          customerId: 999, amount: '1', requestKey: 'missing-customer'),
      rejected,
    );
    expect(await ledger.listDebts(), isEmpty);
    expect((await lend(dueDate: today))['due_date'], today);
  });

  test('overdue and owing filters respect due dates and the Nairobi age cutoff',
      () async {
    final ledger = (await openBusiness()).ledger;
    final customer = (await ledger.saveCustomer(name: 'Amina'))['id'];
    Future<Row> lend(String key, {String? dueDate}) => ledger.lendMoney(
          customerId: customer,
          amount: '2.50',
          dueDate: dueDate,
          requestKey: key,
        );

    now = DateTime.utc(2026, 11, 15, 20, 59, 59, 999);
    final older = await lend('older');
    final futureDue = await lend('future', dueDate: '2026-12-30');
    now = now.add(const Duration(milliseconds: 1));
    final atCutoff = await lend('cutoff');
    now = DateTime.utc(2026, 12, 15, 21);
    final dueToday = await lend('today', dueDate: today);
    await ledger.repay(
      debtId: older['id'],
      amount: '1',
      method: 'CASH',
      requestKey: 'partial',
    );
    final overdue = await ledger.listDebts(
      customerId: customer,
      overdueOnly: true,
      includePayments: true,
    );
    expect(overdue.single['id'], older['id']);
    expect(overdue.single['status'], 'PARTIALLY_PAID');
    expect(overdue.single['payments'], hasLength(1));
    final business = store!;
    final dashboard =
        await business.insights.dashboard(business: 'Test', role: 'Owner');
    expect((dashboard['outstanding_debts'] as Row)['overdue_count'], 1);
    expect((await business.reports.debts(overdueOnly: true))['debts'],
        hasLength(1));
    final alerts =
        (await business.insights.notifications())['notifications'] as List<Row>;
    expect(
        alerts
            .where((alert) => alert['kind'] == 'OVERDUE_DEBT')
            .single['entity_id'],
        older['id']);

    now = now.add(const Duration(days: 1));
    await ledger.repay(
      debtId: older['id'],
      amount: '1.50',
      method: 'CASH',
      requestKey: 'settle',
    );
    final expectedOverdue = unorderedEquals([atCutoff['id'], dueToday['id']]);
    expect(
        (await ledger.listDebts(overdueOnly: true)).map((debt) => debt['id']),
        expectedOverdue);
    final report = await business.reports.debts(overdueOnly: true);
    expect((report['debts'] as List<Row>).map((row) => row['id']),
        expectedOverdue);
    expect(
      (await ledger.listDebts(outstandingOnly: true)).map((debt) => debt['id']),
      unorderedEquals([atCutoff['id'], dueToday['id'], futureDue['id']]),
    );
  });

  test(
      'upgrading v1 preserves records and converts lending data to fixed units',
      () async {
    final accounts = await LocalAccounts.open(factory);
    addTearDown(accounts.close);
    final legacy = await openLocalDatabase(factory, _filename, [
      ...inventorySchema,
      for (final sql in ledgerSchema)
        sql.startsWith('CREATE TABLE debts (') ? _v1Debts : sql,
      ..._v1LendingSchema,
      ...insightsSchema,
    ]);
    expect(await legacy.getVersion(), 1);
    const at = '2026-12-01T11:30:00.000Z';
    const tables = ['customers', 'sales', 'debts', 'payments', 'notifications'];
    final Map<String, List<Row>> before;
    try {
      await legacy
          .insert('customers', {'id': 7, 'name': 'Amina', 'created_at': at});
      await legacy.insert('lending_items', {
        'id': 19,
        'name': 'Rice',
        'total': 10,
        'available': 4,
      });
      await legacy.insert('borrowings', {
        'id': 20,
        'item_id': 19,
        'customer_id': 7,
        'quantity': 6,
        'condition': 'Good',
        'due_date': today,
        'borrowed_at': at,
      });
      await legacy.insert('item_returns', {
        'id': 21,
        'borrowing_id': 20,
        'quantity': 2,
        'condition': 'GOOD',
        'returned_at': at,
      });
      await legacy.insert('sales', {
        'id': 43,
        'customer_id': 7,
        'customer_name': 'Amina',
        'sale_type': 'CREDIT',
        'subtotal_cents': 10000,
        'discount_cents': 0,
        'total_cents': 10000,
        'created_at': at,
        'request_key': 'old-sale',
        'fingerprint': 'old-fingerprint',
      });
      await legacy.insert('debts', {
        'id': 151,
        'sale_id': 43,
        'customer_id': 7,
        'original_cents': 10000,
        'paid_cents': 4500,
        'created_at': at,
      });
      for (final (id, amount, method, reference) in [
        (301, 2500, 'MPESA', 'LEGACY-25'),
        (305, 2000, 'CASH', null),
      ]) {
        await legacy.insert('payments', {
          'id': id,
          'debt_id': 151,
          'amount_cents': amount,
          'method': method,
          'reference': reference,
          'paid_at': at,
          'request_key': 'old-payment-$id',
        });
        await legacy.insert('notifications', {
          'id': id + 400,
          'kind': 'NEW_REPAYMENT',
          'title': 'Repayment recorded',
          'body': 'Original notification text',
          'entity_id': 151,
          'payment_id': id,
          'dedupe_key': 'payment:$id',
          'created_at': at,
          'read_at': id == 301 ? at : null,
        });
      }
      before = await _snapshot(legacy, tables);
    } finally {
      await legacy.close();
    }

    final business = await openBusiness();
    final db = await businessDb();
    expect(await db.getVersion(), 3);
    final accountDb = await factory
        .openDatabase(path.join(directory.path, 'lipatrack_accounts.sqlite'));
    expect(await accountDb.getVersion(), 2);
    expect(await _snapshot(db, tables), {
      ...before,
      'debts': [
        {
          ...before['debts']!.single,
          'due_date': null,
          'note': '',
          'loan_request_key': null
        },
      ],
    });
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    expect((await db.query('lending_items')).single['total_micros'], 10000000);
    expect(
        (await db.query('lending_items')).single['available_micros'], 4000000);
    expect((await db.query('borrowings')).single['quantity_micros'], 6000000);
    expect((await db.query('item_returns')).single['quantity_micros'], 2000000);
    final oldBorrowing = (await business.lending.listBorrowings()).single;
    expect(oldBorrowing['outstanding'], 4);
    expect(oldBorrowing['unit'], 'item');
    expect(
        (await db.rawQuery('PRAGMA foreign_keys')).single['foreign_keys'], 1);
    await expectLater(db.delete('payments', where: 'id = 301'),
        throwsA(isA<DatabaseException>()));
    await expectLater(db.delete('debts', where: 'id = 151'),
        throwsA(isA<DatabaseException>()));
    final indexes = await db.rawQuery('''
      SELECT name FROM sqlite_master WHERE type = 'index'
      AND tbl_name IN ('debts', 'payments', 'notifications')
    ''');
    expect(
        indexes.map((row) => row['name']),
        containsAll([
          'debts_history',
          'debts_customer_history',
          'payments_debt_history',
          'payments_history',
          'notifications_unread',
        ]));

    final ledger = business.ledger;
    final oldDebt = DebtSummary.fromJson(await ledger.getDebt(151));
    expect(oldDebt.isMoneyLent, isFalse);
    expect(oldDebt.dueDate, isNull);
    expect(oldDebt.note, '');
    expect(oldDebt.balance, '55.00');
    expect(oldDebt.payments.map((payment) => payment.id), ['301', '305']);
    final newDebt = await ledger.lendMoney(
      customerId: 7,
      amount: '5.50',
      requestKey: 'first-loan-on-v2',
    );
    expect(newDebt['sale_id'], isNull);
    expect(newDebt['note'], '');
    expect((await ledger.listSales()).single['id'], 43);
    expect((await ledger.listDebts(customerId: 7)).map((row) => row['balance']),
        ['5.50', '55.00']);
  });
}
