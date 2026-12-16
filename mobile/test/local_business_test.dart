import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lipatrack_mobile/core/local_data_exception.dart';
import 'package:lipatrack_mobile/core/storage/business_store.dart';
import 'package:lipatrack_mobile/core/storage/storage_values.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late DatabaseFactory factory;
  late BusinessStore store;
  late DateTime now;
  final rejected = throwsA(isA<LocalDataException>());
  const sugar = <String, Object?>{
    'name': 'Sugar',
    'category': 'Food',
    'price': '145.01',
    'cost': '100.00',
    'threshold': '4',
  };

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('lipa-business-');
    factory = createDatabaseFactoryFfi();
    await factory.setDatabasesPath(directory.path);
    now = DateTime.utc(2026, 12, 15, 20, 30);
    store = await BusinessStore.open(factory, 1, now: () => now);
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  Future<List<Row>> products() async =>
      (await store.inventory.read())['products'] as List<Row>;
  Future<int> unitId(String name) async {
    final units = (await store.inventory.read())['units'] as List<Row>;
    return units.singleWhere((row) => row['name'] == name)['id'] as int;
  }

  test(
      'credit sale, receipt, repayments and reports survive restart and stay in their profile',
      () async {
    final customer = await store.ledger.saveCustomer(name: 'Local customer');
    final product = await store.inventory
        .createProduct(details: sugar, unit: 'kg', quantity: '5');
    final grams = await unitId('g');
    final line = {
      'product_id': product,
      'unit_id': grams,
      'quantity': '1500',
      'expected_price': '145.01'
    };
    final receipt = await store.ledger.checkout(
      saleType: 'CREDIT',
      customerId: customer['id'],
      items: [line],
      discount: '0.02',
      requestKey: 'sale-1',
    );
    expect(receipt['subtotal'],
        '217.52'); // 1.5 × 145.01 = 217.515, rounded half-up.
    expect(receipt['total'], '217.50');
    final sales = await store.ledger.listSales(customerId: customer['id']);
    expect(sales, hasLength(1));
    expect((await products()).single['quantity'], '3.5');
    final debt = (await store.ledger.listDebts()).single;
    expect(debt['balance'], '217.50');

    await store.ledger
        .saveCustomer(id: customer['id'], name: 'Updated customer');
    await store.inventory.updateProduct(
        product, {...sugar, 'name': 'Sugar renamed', 'price': '180'});
    final replay = await store.ledger.checkout(
      saleType: 'CREDIT',
      customerId: customer['id'],
      items: [
        {...line, 'quantity': '1500.00'}
      ],
      discount: '0.020',
      requestKey: 'sale-1',
    );
    expect(replay, receipt);
    await expectLater(
        store.ledger.checkout(
          saleType: 'CREDIT',
          customerId: customer['id'],
          items: [line],
          discount: '0.01',
          requestKey: 'sale-1',
        ),
        rejected);

    final paid = await store.ledger.repay(
      debtId: debt['id'],
      amount: '67.50',
      method: 'MPESA',
      reference: 'LOCAL-67',
      requestKey: 'pay-1',
    );
    expect(paid['status'], 'PARTIALLY_PAID');
    expect(paid['balance'], '150.00');
    final payment = (paid['payments'] as List<Row>).single;
    expect(payment['verification'], 'MANUAL');
    expect(payment['reference'], 'LOCAL-67');
    expect(
        await store.ledger.repay(
          debtId: debt['id'],
          amount: '67.5',
          method: 'MPESA',
          reference: 'LOCAL-67',
          requestKey: 'pay-1',
        ),
        paid);
    await expectLater(
        store.ledger.repay(
          debtId: debt['id'],
          amount: '70.00',
          method: 'MPESA',
          requestKey: 'pay-1',
        ),
        rejected);
    await expectLater(
        store.ledger.repay(
          debtId: debt['id'],
          amount: '150.01',
          method: 'CASH',
          requestKey: 'pay-2',
        ),
        rejected);

    final alerts = await store.insights.notifications();
    expect((alerts['notifications'] as List<Row>).map((row) => row['kind']),
        unorderedEquals(['LOW_STOCK', 'NEW_REPAYMENT', 'DAILY_SUMMARY']));
    expect(await store.insights.markAllRead(), 3);
    await store.close();
    store = await BusinessStore.open(factory, 1, now: () => now);

    expect(await store.ledger.getSale(receipt['id']), receipt);
    expect((await store.ledger.getDebt(debt['id']))['customer_name'],
        'Updated customer');
    expect((await store.ledger.getDebt(debt['id']))['balance'], '150.00');
    expect((await products()).single['quantity'], '3.5');
    final dashboard =
        await store.insights.dashboard(business: 'Local shop', role: 'Owner');
    expect((dashboard['sales_today'] as Row)['credit'], '217.50');
    expect((dashboard['outstanding_debts'] as Row)['total'], '150.00');
    expect((await store.insights.notifications())['unread_count'], 0);
    expect((await store.reports.sales())['totals'],
        isA<Row>().having((row) => row['total'], 'total', '217.50'));

    final other = await BusinessStore.open(factory, 2, now: () => now);
    try {
      expect(await other.ledger.listCustomers(), isEmpty);
      expect(await other.ledger.listSales(), isEmpty);
      expect(await other.ledger.listDebts(), isEmpty);
      expect((await other.inventory.read())['products'], isEmpty);
      expect((await other.insights.notifications())['unread_count'], 0);
    } finally {
      await other.close();
    }
  });

  test('checkout rolls back stock and the sale when a later line fails',
      () async {
    final first = await store.inventory
        .createProduct(details: sugar, unit: 'kg', quantity: '5');
    final second = await store.inventory.createProduct(
        details: {...sugar, 'name': 'Flour'}, unit: 'kg', quantity: '1');
    final kg = await unitId('kg');
    await expectLater(
        store.ledger.checkout(
            saleType: 'CASH',
            items: [
              {'product_id': first, 'unit_id': kg, 'quantity': '1'},
              {'product_id': second, 'unit_id': kg, 'quantity': '2'},
            ],
            requestKey: 'sale-stock'),
        rejected);
    await expectLater(
        store.ledger.checkout(
            saleType: 'CASH',
            items: [
              {'product_id': first, 'unit_id': kg, 'quantity': '1'},
              {
                'product_id': second,
                'unit_id': kg,
                'quantity': '1',
                'expected_price': '1'
              },
            ],
            requestKey: 'sale-price'),
        rejected);
    expect(await store.ledger.listSales(), isEmpty);
    expect(await store.ledger.listDebts(), isEmpty);
    expect(
        (await products()).singleWhere((row) => row['id'] == first)['quantity'],
        '5');
    expect(
        (await products())
            .singleWhere((row) => row['id'] == second)['quantity'],
        '1');
  });

  test(
      'stock changes respect exact unit compatibility and never set negative stock',
      () async {
    final id = await store.inventory
        .createProduct(details: sugar, unit: 'kg', quantity: '1.5');
    await store.inventory
        .createUnit(name: 'sack', base: 'kg', factor: '25', decimals: false);
    await store.inventory
        .changeStock(productId: id, quantity: '1', unit: 'sack', receipt: true);
    await store.inventory.changeStock(
        productId: id,
        quantity: '-500',
        unit: 'g',
        reason: 'Damaged',
        receipt: false);
    await expectLater(
        store.inventory.changeStock(
            productId: id, quantity: '1', unit: 'piece', receipt: true),
        rejected);
    await expectLater(
        store.inventory.changeStock(
            productId: id, quantity: '.5', unit: 'sack', receipt: true),
        rejected);
    await expectLater(
        store.inventory.changeStock(
            productId: id, quantity: '-27', reason: 'Count', receipt: false),
        rejected);
    await expectLater(
        store.inventory
            .changeStock(productId: id, quantity: '-1', receipt: false),
        rejected);
    expect((await products()).single['quantity'], '26');
  });

  test(
      'loan reminders and partial returns persist; only good returns restore availability',
      () async {
    final customer = await store.ledger.saveCustomer(name: 'Borrower');
    final item = await store.lending.saveItem(name: 'Chair', total: 5);
    final loan = await store.lending.borrow(
        itemId: item['id'],
        customerId: customer['id'],
        quantity: 4,
        dueDate: DateTime(2026, 12, 15));
    expect((await store.lending.listItems()).single['available'], 1);
    expect((await store.lending.listBorrowings()).single['status'], 'OUT');
    now = DateTime.utc(2026, 12, 15, 21, 0); // Nairobi midnight.
    expect((await store.lending.listBorrowings()).single['status'], 'OVERDUE');
    final reminders =
        (await store.insights.notifications())['notifications'] as List<Row>;
    expect(reminders.single['kind'], 'OVERDUE_BORROWING');
    await store.lending
        .recordReturn(borrowingId: loan, quantity: 1, condition: 'GOOD');
    await store.lending
        .recordReturn(borrowingId: loan, quantity: 1, condition: 'DAMAGED');
    await expectLater(
        store.lending
            .recordReturn(borrowingId: loan, quantity: 3, condition: 'GOOD'),
        rejected);
    expect((await store.lending.listBorrowings()).single['outstanding'], 2);
    await store.lending
        .recordReturn(borrowingId: loan, quantity: 2, condition: 'MISSING');
    await store.close();
    store = await BusinessStore.open(factory, 1, now: () => now);
    expect(
        (await store.lending.listBorrowings(customerId: customer['id']))
            .single['status'],
        'RETURNED');
    expect((await store.lending.listItems()).single['available'], 2);
    expect((await store.reports.borrowings())['borrowings'], isEmpty);
  });

  test("fractional lending uses the item's unit and preserves value snapshots",
      () async {
    final customer = await store.ledger.saveCustomer(name: 'Borrower');
    final item = await store.lending.saveItem(
      name: 'Rice',
      total: '12.75',
      unit: 'kg',
      unitPrice: '125.50',
    );
    expect(item['total'], 12.75);
    expect(item['unit'], 'kg');
    expect(item['unit_price'], '125.50');
    expect(item['total_value'], '1600.13');

    final loan = await store.lending.borrow(
      itemId: item['id'],
      customerId: customer['id'],
      quantity: '1.25',
      dueDate: DateTime(2026, 12, 16),
    );
    expect((await store.lending.listItems()).single['available'], 11.5);
    var borrowing = (await store.lending.listBorrowings()).single;
    expect(borrowing['quantity'], 1.25);
    expect(borrowing['outstanding'], 1.25);
    expect(borrowing['unit'], 'kg');
    expect(borrowing['unit_price'], '125.50');
    expect(borrowing['amount'], '156.88');

    await store.lending.recordReturn(
      borrowingId: loan,
      quantity: '0.5',
      condition: 'GOOD',
    );
    borrowing = (await store.lending.listBorrowings()).single;
    expect(borrowing['outstanding'], 0.75);
    expect((await store.lending.listItems()).single['available'], 12);
    await expectLater(
      store.lending.recordReturn(
        borrowingId: loan,
        quantity: '0.7500001',
        condition: 'GOOD',
      ),
      rejected,
    );
  });
}
