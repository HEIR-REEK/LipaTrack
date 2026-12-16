import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../auth/session.dart';
import '../notifications/notification.dart';
import '../reports/reports_repository.dart';

class LendingItem {
  const LendingItem({
    required this.id,
    required this.name,
    required this.total,
    required this.available,
    required this.unit,
    required this.unitPrice,
    required this.totalValue,
  });

  final String id;
  final String name;
  final num total;
  final num available;
  final String unit;
  final String unitPrice;
  final String totalValue;

  bool get allBorrowed => available == 0;

  factory LendingItem.fromJson(Map<String, dynamic> json) {
    return LendingItem(
      id: jsonString(json['id']),
      name: jsonString(json['name'], 'Item'),
      total: jsonNum(json['total']),
      available: jsonNum(json['available']),
      unit: jsonString(json['unit'], 'item'),
      unitPrice: jsonString(json['unit_price'], '0.00'),
      totalValue: jsonString(json['total_value'], '0.00'),
    );
  }

  String valueOf(num quantity) =>
      (Decimal.parse(quantity.toString()) *
              Decimal.parse(unitPrice.isEmpty ? '0' : unitPrice))
          .round(scale: 2)
          .toStringAsFixed(2);
}

class ItemReturnRecord {
  const ItemReturnRecord({
    required this.quantity,
    required this.condition,
    required this.createdAt,
  });

  final num quantity;
  final String condition;
  final String createdAt;

  factory ItemReturnRecord.fromJson(Map<String, dynamic> json) {
    return ItemReturnRecord(
      quantity: jsonNum(json['quantity']),
      condition: jsonString(json['condition']),
      createdAt: jsonString(json['created_at']),
    );
  }
}

class Borrowing {
  const Borrowing({
    required this.id,
    required this.itemId,
    required this.item,
    required this.customerId,
    required this.customer,
    required this.quantity,
    required this.unit,
    required this.unitPrice,
    required this.amount,
    required this.condition,
    required this.borrowedOn,
    required this.dueDate,
    required this.outstanding,
    required this.status,
    required this.returns,
  });

  final String id;
  final String itemId;
  final String item;
  final String customerId;
  final String customer;
  final num quantity;
  final String unit;
  final String unitPrice;
  final String amount;
  final String condition;
  final String borrowedOn;
  final String dueDate;
  final num outstanding;
  final String status;
  final List<ItemReturnRecord> returns;

  bool get isOverdue => status == 'OVERDUE';
  bool get isComplete => status == 'RETURNED';

  factory Borrowing.fromJson(Map<String, dynamic> json) {
    return Borrowing(
      id: jsonString(json['id']),
      itemId: jsonString(json['item_id']),
      item: jsonString(json['item'], 'Item'),
      customerId: jsonString(json['customer_id']),
      customer: jsonString(json['customer'], 'Customer'),
      quantity: jsonNum(json['quantity']),
      unit: jsonString(json['unit'], 'item'),
      unitPrice: jsonString(json['unit_price'], '0.00'),
      amount: jsonString(json['amount'], '0.00'),
      condition: jsonString(json['condition']),
      borrowedOn: jsonString(json['borrowed_on']),
      dueDate: jsonString(json['due_date']),
      outstanding: jsonNum(json['outstanding']),
      status: jsonString(json['status']),
      returns: jsonList(json['returns'])
          .whereType<Map>()
          .map(
            (item) => ItemReturnRecord.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .toList(),
    );
  }
}

final lendingItemsProvider =
    FutureProvider.autoDispose<List<LendingItem>>((ref) async {
  final items = await ref.watch(localStoreProvider).lending.listItems();
  return items.map(LendingItem.fromJson).toList();
});

final borrowingsProvider =
    FutureProvider.autoDispose<List<Borrowing>>((ref) async {
  final loans = await ref.watch(localStoreProvider).lending.listBorrowings();
  return loans.map(Borrowing.fromJson).toList();
});

final customerBorrowingsProvider = FutureProvider.autoDispose
    .family<List<Borrowing>, String>((ref, customerId) async {
  final loans = await ref
      .watch(localStoreProvider)
      .lending
      .listBorrowings(customerId: customerId);
  return loans.map(Borrowing.fromJson).toList();
});

Future<LendingItem> saveLendingItem(
  WidgetRef ref, {
  String? id,
  required String name,
  required Object? total,
  String unit = 'item',
  Object? unitPrice = '0',
}) async {
  final data = await ref
      .read(localStoreProvider)
      .lending
      .saveItem(id: id, name: name, total: total, unit: unit, unitPrice: unitPrice);
  _refreshLendingInsights(ref);
  return LendingItem.fromJson(data);
}

Future<void> borrowItems(
  WidgetRef ref, {
  required String itemId,
  required String customerId,
  required Object? quantity,
  required DateTime? dueDate,
  required String condition,
}) async {
  await ref.read(localStoreProvider).lending.borrow(
        itemId: itemId,
        customerId: customerId,
        quantity: quantity,
        dueDate: dueDate,
        condition: condition,
      );
  _refreshLendingInsights(ref);
}

Future<void> returnBorrowedItems(
  WidgetRef ref, {
  required String borrowingId,
  required Object? quantity,
  required String condition,
}) async {
  await ref.read(localStoreProvider).lending.recordReturn(
        borrowingId: borrowingId,
        quantity: quantity,
        condition: condition,
      );
  _refreshLendingInsights(ref);
}

void _refreshLendingInsights(WidgetRef ref) {
  if (!ref.context.mounted) return;
  ref.invalidate(borrowingsProvider);
  ref.invalidate(customerBorrowingsProvider);
  ref.invalidate(notificationsProvider);
  ref.invalidate(borrowingsReportProvider);
}
