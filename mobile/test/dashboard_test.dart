import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lipatrack_mobile/features/auth/account.dart';
import 'package:lipatrack_mobile/features/auth/session.dart';
import 'package:lipatrack_mobile/features/customers/customer.dart';
import 'package:lipatrack_mobile/features/customers/customer_form_screen.dart';
import 'package:lipatrack_mobile/features/dashboard/dashboard_repository.dart';
import 'package:lipatrack_mobile/features/dashboard/dashboard_screen.dart';
import 'package:lipatrack_mobile/features/debts/debt.dart';
import 'package:lipatrack_mobile/features/debts/lend_money_screen.dart';
import 'package:lipatrack_mobile/features/lending/borrow_item_screen.dart';
import 'package:lipatrack_mobile/features/lending/lending_item_form_screen.dart';
import 'package:lipatrack_mobile/features/lending/lending_models.dart';
import 'package:lipatrack_mobile/features/notifications/notification.dart';
import 'package:lipatrack_mobile/theme.dart';
import 'package:material_ui/material_ui.dart';

const _owner = Account(
    userName: 'Owner',
    role: 'Owner',
    businessName: 'Demo Shop',
    location: '',
    category: '');
const _loan = Borrowing(
  id: '1',
  itemId: '2',
  item: 'Hand drill',
  customerId: '3',
  customer: 'Example customer',
  quantity: 1,
  unit: 'item',
  unitPrice: '0.00',
  amount: '0.00',
  condition: 'Good',
  borrowedOn: '2026-12-10',
  dueDate: '2026-12-12',
  outstanding: 1,
  status: 'OVERDUE',
  returns: [],
);

Future<void> _pumpHome(WidgetTester tester,
    {double scale = 1, double width = 360}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      signedInAccountProvider.overrideWithValue(_owner),
      dashboardProvider.overrideWith((_) async => const DashboardData(
            salesTotal: '0',
            moneyOwed: '1250',
            overduePayments: 2,
            itemsOut: 1,
            overdueReturns: 1,
            lowStockCount: 0,
          )),
      notificationsProvider.overrideWith((_) async =>
          const NotificationsPage(unreadCount: 0, notifications: [])),
      customersProvider.overrideWith((_) async => []),
      lendingItemsProvider.overrideWith((_) async => []),
      borrowingsProvider.overrideWith((_) async => [_loan]),
      debtsProvider.overrideWith((_, __) async => []),
    ],
    child: MaterialApp(
      theme: buildTheme(),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: const DashboardScreen(account: _owner),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('customer and lending actions open their forms from Home',
      (tester) async {
    await _pumpHome(tester);
    expect(find.text('Your lending book'), findsOneWidget);
    await _tap(tester, 'Add a customer');
    expect(find.byType(CustomerFormScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tap(tester, 'Lend an item');
    expect(find.byType(BorrowItemScreen), findsOneWidget);
    await _tap(tester, 'Add an item to lend');
    expect(find.byType(LendingItemFormScreen), findsOneWidget);
  });

  testWidgets('money lending opens its own flow; cash is not treated as a sale',
      (tester) async {
    await _pumpHome(tester);
    await _tap(tester, 'Lend money');
    expect(find.byType(LendMoneyScreen), findsOneWidget);
    expect(find.textContaining('This does not send money.'), findsOneWidget);
    await _tap(tester, 'Choose or add a customer');
    await _tap(tester, 'Add a customer');
    expect(find.byType(CustomerFormScreen), findsOneWidget);
  });

  testWidgets('return and payment shortcuts open focused pickers',
      (tester) async {
    await _pumpHome(tester);
    await _tap(tester, 'Record a payment');
    expect(find.text('Who paid you?'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tap(tester, 'Record a return');
    expect(find.text('Which item came back?'), findsOneWidget);
    await _tap(tester, 'Hand drill');
    expect(find.text('How many item came back?'), findsOneWidget);
  });

  testWidgets('small phones with large text can reach the entire Home screen',
      (tester) async {
    await _pumpHome(tester, width: 320, scale: 2);
    expect(tester.takeException(), isNull);
    final scroll = find.byType(Scrollable).first;
    for (final label in [
      'Lend an item',
      'Lend money',
      'Record a return',
      'Money people owe you',
      '2 payments overdue',
      'Stock and products'
    ]) {
      await tester.scrollUntilVisible(find.text(label), 150,
          scrollable: scroll);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: label);
    }
  });
}
