import 'package:flutter_test/flutter_test.dart';
import 'package:lipatrack_mobile/core/local_data_exception.dart';
import 'package:lipatrack_mobile/core/storage/inventory_store.dart';
import 'package:lipatrack_mobile/core/storage/ledger_store.dart';
import 'package:lipatrack_mobile/core/storage/lending_store.dart';
import 'package:lipatrack_mobile/core/storage/report_store.dart';
import 'package:lipatrack_mobile/features/reports/reports_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  const today = '2026-11-02';
  const todayStart = '2026-11-01T21:00:00.000Z';
  const todayEnd = '2026-11-02T20:59:59.999Z';
  late Database db;
  late ReportStore store;
  late int customer;
  var key = 0;

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          final batch = db.batch();
          for (final sql in [
            ...inventorySchema,
            ...ledgerSchema,
            ...lendingSchema
          ]) {
            batch.execute(sql);
          }
          await batch.commit(noResult: true);
        },
      ),
    );
    store = ReportStore(db, () => DateTime.parse(todayStart));
    customer = await db.insert('customers', {
      'name': 'Amina',
      'created_at': '2026-10-01T00:00:00.000Z',
    });
  });
  tearDown(() => db.close());

  Future<int> sale(String at, int total,
          {bool credit = false, int discount = 0}) =>
      db.insert('sales', {
        'customer_id': credit ? customer : null,
        'customer_name': credit ? 'Amina' : 'Walk-in',
        'sale_type': credit ? 'CREDIT' : 'CASH',
        'subtotal_cents': total + discount,
        'discount_cents': discount,
        'total_cents': total,
        'created_at': at,
        'request_key': 'sale-${key++}',
        'fingerprint': '',
      });

  test('sales buckets use inclusive Nairobi days, Monday weeks and months',
      () async {
    await sale('2026-10-30T20:59:59.999Z', 90000);
    await sale('2026-10-30T21:00:00.000Z', 12550, discount: 50);
    await sale('2026-10-31T21:00:00.000Z', 6000, credit: true);
    await sale('2026-11-01T20:59:59.999Z', 2250);
    await sale(todayStart, 500, credit: true);
    await sale('2026-11-02T21:00:00.000Z', 9900);

    final daily = SalesReport.fromJson(
      await store.sales(start: '2026-10-31', end: '2026-11-01'),
    );
    expect(daily.buckets.map((b) => b.period), ['2026-10-31', '2026-11-01']);
    expect(daily.buckets.map((b) => b.total), ['125.50', '82.50']);
    expect(daily.totals.count, 3);
    expect(daily.totals.total, '208.00');
    expect(daily.totals.cash, '148.00');
    expect(daily.totals.credit, '60.00');
    expect(daily.totals.discount, '0.50');

    final weekly = SalesReport.fromJson(
      await store.sales(period: 'weekly', start: '2026-10-31', end: today),
    );
    expect(weekly.buckets.map((b) => b.period), ['2026-10-26', today]);
    expect(weekly.buckets.map((b) => b.total), ['208.00', '5.00']);

    final monthly = SalesReport.fromJson(
      await store.sales(period: 'monthly', start: '2026-10-31', end: today),
    );
    expect(monthly.buckets.map((b) => b.period), ['2026-10', '2026-11']);
    expect(monthly.buckets.map((b) => b.total), ['125.50', '87.50']);
    final defaultRange = SalesReport.fromJson(await store.sales());
    expect(defaultRange.start, '2026-10-04');
    expect(defaultRange.end, today);
  });

  test('sales totals remain exact beyond SQLite signed integer range',
      () async {
    await db.execute('''
      WITH RECURSIVE seq(n) AS (VALUES(1) UNION ALL SELECT n + 1 FROM seq WHERE n < 10000)
      INSERT INTO sales (customer_name, sale_type, subtotal_cents, discount_cents,
                         total_cents, created_at, request_key, fingerprint)
      SELECT 'Walk-in', 'CASH', 999999999999999, 0, 999999999999999,
             ?, 'sale-bulk-' || n, '' FROM seq
    ''', [todayStart]);

    final report =
        SalesReport.fromJson(await store.sales(start: today, end: today));
    expect(report.totals.count, 10000);
    expect(report.totals.total, '99999999999999900.00');
    expect(report.buckets.single.cash, report.totals.total);
  });

  test('reports reject invalid or reversed calendar ranges', () async {
    final invalid = throwsA(isA<LocalDataException>());
    await expectLater(store.sales(start: '2026-02-30'), invalid);
    await expectLater(
        store.repayments(start: today, end: '2026-11-01'), invalid);
  });

  test('debts use Nairobi age and repayments stay manual', () async {
    Future<int> debt(String at, int original, int paid) async {
      final saleId = await sale(at, original, credit: true);
      return db.insert('debts', {
        'sale_id': saleId,
        'customer_id': customer,
        'original_cents': original,
        'paid_cents': paid,
        'created_at': at,
      });
    }

    Future<void> payment(int debt, String at, int cents, String method,
        {String? reference}) async {
      await db.insert('payments', {
        'debt_id': debt,
        'paid_at': at,
        'amount_cents': cents,
        'method': method,
        'reference': reference,
        'request_key': 'payment-${key++}',
      });
    }

    final unpaid = await debt('2026-10-02T21:00:00.000Z', 10000, 0);
    final partial = await debt('2026-10-02T20:59:59.999Z', 50000, 15000);
    final paid = await debt('2026-10-01T20:00:00.000Z', 2000, 2000);
    await payment(paid, '2026-11-01T20:59:59.999Z', 2000, 'CASH');
    await payment(partial, todayStart, 12000, 'CASH');
    await payment(partial, todayEnd, 3000, 'MPESA', reference: 'QWERTY');

    final debts = DebtsReport.fromJson(await store.debts());
    expect(debts.count, 3);
    expect(debts.outstanding, '450.00');
    expect(debts.amountPaid, '170.00');
    expect(debts.overdueCount, 1);
    expect(debts.overdueAmount, '350.00');
    expect(debts.byStatus['PAID'], (count: 1, outstanding: '0.00'));
    final atCutoff = debts.debts.singleWhere((d) => d.id == '$unpaid');
    expect(atCutoff.ageDays, 30);
    expect(atCutoff.overdue, isFalse);

    final filtered = DebtsReport.fromJson(
      await store.debts(status: 'PARTIALLY_PAID', overdueOnly: true),
    );
    expect(filtered.count, 3); // Filters affect the list, not the totals.
    expect(filtered.debts.single.id, '$partial');
    expect(filtered.debts.single.ageDays, 31);

    final repayments = RepaymentsReport.fromJson(
      await store.repayments(start: today, end: today, customerId: '$customer'),
    );
    expect(repayments.count, 2);
    expect(repayments.cash, '120.00');
    expect(repayments.mpesa, '30.00');
    expect(repayments.total, '150.00');
    expect(
        repayments.repayments.map((p) => p.verification), ['MANUAL', 'MANUAL']);
    expect(repayments.repayments.first.reference, 'QWERTY');
    expect(repayments.repayments.first.createdAt, todayEnd);
  });

  test('valuation rounds each product in cents before summing', () async {
    final unit = (await db.query('units', where: 'name = ?', whereArgs: ['kg']))
        .single['id'] as int;
    Future<void> product(String name, int quantity, int cost, int price) async {
      await db.insert('products', {
        'name': name,
        'category': 'Food',
        'unit_id': unit,
        'stock_micros': quantity,
        'threshold_micros': 500000,
        'cost_cents': cost,
        'price_cents': price,
      });
    }

    await product('Bulk', 500000000000000, 100000000000000, 200000000000000);
    await product('Sugar', 500000, 1, 3);
    await product('Salt', 500000, 1, 3);
    final inventory =
        InventoryReport.fromJson(await store.inventory(lowStockOnly: true));
    expect(inventory.productCount, 3);
    expect(inventory.lowStockCount, 2);
    expect(inventory.costValue, '500000000000000000000.02');
    expect(inventory.retailValue, '1000000000000000000000.04');
    expect(inventory.products.map((p) => p.name), ['Salt', 'Sugar']);
    expect(inventory.products.first.quantity, '0.5');
    expect(inventory.products.first.unit, 'kg');
    expect(inventory.products.first.costValue, '0.01');
    expect(inventory.products.first.retailValue, '0.02');
  });

  test('borrowing balances count every return condition and only active loans',
      () async {
    final item = await db.insert('lending_items', {
      'name': 'Crates',
      'total_micros': 20000000,
      'available_micros': 8000000,
    });
    Future<int> loan(String due, int quantity) => db.insert('borrowings', {
          'item_id': item,
          'customer_id': customer,
          'quantity_micros': quantity * 1000000,
          'due_date': due,
          'borrowed_at': '2026-10-25T10:30:00.000Z',
        });
    Future<void> returned(int id, int quantity, String condition) async {
      await db.insert('item_returns', {
        'borrowing_id': id,
        'quantity_micros': quantity * 1000000,
        'condition': condition,
        'returned_at': '2026-10-26T09:00:00.000Z',
      });
    }

    final overdue = await loan('2026-10-31', 8);
    await returned(overdue, 2, 'GOOD');
    await returned(overdue, 1, 'DAMAGED');
    await returned(overdue, 1, 'MISSING');
    final partial = await loan(today, 3);
    await returned(partial, 1, 'GOOD');
    await loan('2026-11-05', 1);
    final closed = await loan('2026-10-29', 2);
    await returned(closed, 2, 'MISSING');

    final report = BorrowingsReport.fromJson(await store.borrowings());
    expect(report.activeLoans, 3);
    expect(report.overdueLoans, 1);
    expect(report.totalOutstandingUnits, 7);
    expect(report.overdueUnits, 4);
    expect(report.borrowings.map((b) => b.status),
        ['OVERDUE', 'PARTIALLY_RETURNED', 'OUT']);
    expect(report.borrowings.first.daysOverdue, 2);
    expect(report.borrowings.first.returnedGood, 2);
    expect(report.borrowings.first.returnedDamaged, 1);
    expect(report.borrowings.first.returnedMissing, 1);
    expect(report.borrowings[1].overdue, isFalse);
  });
}
