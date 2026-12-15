import 'package:flutter_test/flutter_test.dart';
import 'package:lipatrack_mobile/features/auth/account.dart';
import 'package:lipatrack_mobile/features/shell/add_transaction_screen.dart';
import 'package:material_ui/material_ui.dart';

Account accountFor(String role) => Account(
      userName: 'Test',
      role: role,
      businessName: 'Test Shop',
      location: 'Nairobi',
      category: 'Retail',
    );

Future<void> pumpAdd(WidgetTester tester, String role) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(400, 1200);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
      MaterialApp(home: AddTransactionScreen(account: accountFor(role))));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('owner sees lending, pay-later sales, and stock actions',
      (tester) async {
    await pumpAdd(tester, 'Owner');
    for (final label in [
      'Add a customer',
      'Lend money',
      'Lend an item',
      'Record a payment',
      'Record a return',
      'Sell and get paid now',
      'Sell with payment later',
      'Add stock',
      'Correct stock',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Credit sale'), findsNothing);
  });

  testWidgets('cashier cannot change stock', (tester) async {
    await pumpAdd(tester, 'Cashier');
    expect(find.text('Sell and get paid now'), findsOneWidget);
    expect(find.text('Record a payment'), findsOneWidget);
    expect(find.text('Add stock'), findsNothing);
    expect(find.text('Correct stock'), findsNothing);
  });

  testWidgets('storekeeper only sees stock actions', (tester) async {
    await pumpAdd(tester, 'Storekeeper');
    expect(find.text('Add stock'), findsOneWidget);
    expect(find.text('Correct stock'), findsOneWidget);
    expect(find.text('Sell and get paid now'), findsNothing);
    expect(find.text('Record a payment'), findsNothing);
  });
}
