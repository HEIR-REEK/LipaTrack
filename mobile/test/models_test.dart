import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lipatrack_mobile/features/debts/debt.dart';
import 'package:lipatrack_mobile/features/inventory/inventory_models.dart';
import 'package:lipatrack_mobile/features/lending/lending_models.dart';
import 'package:lipatrack_mobile/features/notifications/notification.dart';
import 'package:lipatrack_mobile/features/reports/reports_repository.dart';

void main() {
  group('inventory', () {
    final data = InventoryData.fromJson({
      'role': 'Owner',
      'business': 'Mama Njeri Shop',
      'units': [
        {'name': 'kg', 'base': 'kg', 'factor': '1', 'decimals': true},
        {'name': 'g', 'base': 'kg', 'factor': '0.001', 'decimals': true},
        {'name': 'piece', 'base': 'piece', 'factor': '1', 'decimals': false},
        {'name': 'packet', 'base': 'packet', 'factor': '1', 'decimals': false},
      ],
      'products': [
        {
          'id': 'p1',
          'name': 'Sugar',
          'category': 'Groceries',
          'code': null,
          'description': '',
          'price': '180.00',
          'cost': '150.00',
          'threshold': '5.000000',
          'quantity': '50.000000',
          'unit': 'kg',
          'low': false,
        },
      ],
    });

    test('parses products and units', () {
      expect(data.products.single.name, 'Sugar');
      expect(data.products.single.unit, 'kg');
      expect(data.units, hasLength(4));
      expect(data.unitNamed('kg')!.decimals, isTrue);
      expect(data.unitNamed('piece')!.decimals, isFalse);
      expect(data.compatibleUnits(data.unitNamed('kg')).map((u) => u.name),
          containsAll(['kg', 'g']));
    });

    test('1.5 kg of sugar at KSh 180 is KSh 270', () {
      final kg = data.unitNamed('kg')!;
      final total = estimatedLineTotal(Decimal.parse('1.5'), kg, kg,
          Decimal.parse('180'));
      expect(total, Decimal.parse('270'));
    });

    test('converts grams into the product base unit', () {
      final gram = data.unitNamed('g')!;
      final kg = data.unitNamed('kg')!;
      final used = stockUsed(Decimal.parse('500'), gram, kg);
      expect(used, Decimal.parse('0.5'));
      final total = estimatedLineTotal(
        Decimal.parse('500'),
        gram,
        kg,
        Decimal.parse('180'),
      );
      expect(total, Decimal.parse('90'));
    });

    test('selling 1.5 kg leaves 48.5 kg from 50 kg', () {
      final stock = Decimal.parse('50');
      final kg = data.unitNamed('kg')!;
      final used = stockUsed(Decimal.parse('1.5'), kg, kg);
      expect(stock - used, Decimal.parse('48.5'));
    });
  });

  test('parses a debt with payment history', () {
    final debt = DebtSummary.fromJson({
      'id': 'd1',
      'sale_id': 's1',
      'customer_id': 'c1',
      'customer_name': 'Wanjiku',
      'created_at': '2026-12-01T10:00:00Z',
      'original_amount': '5000.00',
      'amount_paid': '1500.00',
      'balance': '3500.00',
      'status': 'PARTIALLY_PAID',
      'payments': [
        {
          'id': 'pay1',
          'amount': '1500.00',
          'method': 'CASH',
          'reference': null,
          'verification': 'MANUAL',
          'created_at': '2026-12-02T10:00:00Z',
        },
      ],
    });
    expect(debt.status, 'PARTIALLY_PAID');
    expect(debt.balance, '3500.00');
    expect(debt.payments.single.amount, '1500.00');
    expect(debt.payments.single.providerVerified, isFalse);
  });

  test('parses lending items and borrowings with partial returns', () {
    final item = LendingItem.fromJson({
      'id': 'i1',
      'name': 'Gas cylinder',
      'total': 10,
      'available': 5,
    });
    expect(item.available, 5);
    expect(item.allBorrowed, isFalse);

    final loan = Borrowing.fromJson({
      'id': 'b1',
      'item_id': 'i1',
      'item': 'Gas cylinder',
      'customer_id': 'c1',
      'customer': 'Otieno',
      'quantity': 5,
      'condition': 'Good',
      'borrowed_on': '2026-12-01',
      'due_date': '2026-12-08',
      'outstanding': 3,
      'status': 'PARTIALLY_RETURNED',
      'returns': [
        {
          'quantity': 2,
          'condition': 'GOOD',
          'created_at': '2026-12-05T09:00:00Z',
        },
      ],
    });
    expect(loan.outstanding, 3);
    expect(loan.returns.single.quantity, 2);
    expect(loan.isOverdue, isFalse);
  });

  test('parses notifications and unread counts', () {
    final page = NotificationsPage.fromJson({
      'unread_count': 1,
      'notifications': [
        {
          'id': 'n1',
          'kind': 'LOW_STOCK',
          'title': 'Low stock: Sugar',
          'body': '2 kg left',
          'entity_id': 'p1',
          'read_at': null,
          'created_at': '2026-12-10T08:00:00Z',
        },
      ],
    });
    expect(page.unreadCount, 1);
    expect(page.notifications.single.unread, isTrue);
    expect(page.notifications.single.kind, 'LOW_STOCK');
  });

  test('parses report totals', () {
    final report = SalesReport.fromJson({
      'start': '2026-11-01',
      'end': '2026-11-30',
      'totals': {
        'sales_count': 3,
        'total': '1095.00',
        'cash': '1095.00',
        'credit': '0.00',
        'discount': '0.00',
      },
      'buckets': [
        {
          'period': '2026-11-30',
          'sales_count': 3,
          'total': '1095.00',
          'cash': '1095.00',
          'credit': '0.00',
          'discount': '0.00',
        },
      ],
    });
    expect(report.totals.count, 3);
    expect(report.totals.total, '1095.00');
    expect(report.buckets.single.period, '2026-11-30');
  });
}
