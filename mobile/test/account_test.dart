import 'package:flutter_test/flutter_test.dart';
import 'package:lipatrack_mobile/features/auth/account.dart';

void main() {
  test('parses the businesses response into an account', () {
    final account = Account.fromJson({
      'user': 'Njeri',
      'role': 'Owner',
      'current': {
        'name': "Mama Njeri's Shop",
        'location': 'Nakuru',
        'category': 'Retail',
      },
    });
    expect(account.userName, 'Njeri');
    expect(account.role, 'Owner');
    expect(account.businessName, "Mama Njeri's Shop");
    expect(account.isManager, isTrue);
  });

  test('handles missing fields defensively', () {
    final account = Account.fromJson({'role': 'Cashier'});
    expect(account.userName, 'Account');
    expect(account.businessName, '');
    expect(account.isManager, isFalse);
  });
}
