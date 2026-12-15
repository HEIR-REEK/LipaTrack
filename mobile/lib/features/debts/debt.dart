import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../auth/session.dart';

enum DebtFilter { all, unpaid, partial, paid, owing, overdue }

extension DebtFilterValues on DebtFilter {
  String? get status => switch (this) {
        DebtFilter.unpaid => 'UNPAID',
        DebtFilter.partial => 'PARTIALLY_PAID',
        DebtFilter.paid => 'PAID',
        DebtFilter.all || DebtFilter.owing || DebtFilter.overdue => null,
      };

  String get label => switch (this) {
        DebtFilter.all => 'All',
        DebtFilter.unpaid => 'Unpaid',
        DebtFilter.partial => 'Partly paid',
        DebtFilter.paid => 'Paid',
        DebtFilter.owing => 'Still owed',
        DebtFilter.overdue => 'Overdue',
      };
}

class Payment {
  const Payment({
    required this.id,
    required this.amount,
    required this.method,
    required this.reference,
    required this.verification,
    required this.createdAt,
  });

  final String id;
  final String amount;
  final String method;
  final String? reference;
  final String verification;
  final String createdAt;

  bool get providerVerified => verification == 'PROVIDER_VERIFIED';

  factory Payment.fromJson(Map<String, dynamic> json) {
    return Payment(
      id: jsonString(json['id']),
      amount: jsonString(json['amount'], '0'),
      method: jsonString(json['method']),
      reference: jsonNullableString(json['reference']),
      verification: jsonString(json['verification']),
      createdAt: jsonString(json['created_at']),
    );
  }
}

class DebtSummary {
  const DebtSummary({
    required this.id,
    required this.saleId,
    required this.customerId,
    required this.customerName,
    required this.createdAt,
    required this.originalAmount,
    required this.amountPaid,
    required this.balance,
    required this.status,
    required this.payments,
    this.dueDate,
    this.note = '',
  });

  final String id;
  final String? saleId;
  final String customerId;
  final String customerName;
  final String createdAt;
  final String originalAmount;
  final String amountPaid;
  final String balance;
  final String status;
  final List<Payment> payments;
  final String? dueDate;
  final String note;

  bool get isPaid => status == 'PAID';
  bool get isMoneyLent => saleId == null;

  factory DebtSummary.fromJson(Map<String, dynamic> json) {
    return DebtSummary(
      id: jsonString(json['id']),
      saleId: jsonNullableString(json['sale_id']),
      customerId: jsonString(json['customer_id']),
      customerName: jsonString(json['customer_name'], 'Customer'),
      createdAt: jsonString(json['created_at']),
      originalAmount: jsonString(json['original_amount'], '0'),
      amountPaid: jsonString(json['amount_paid'], '0'),
      balance: jsonString(json['balance'], '0'),
      status: jsonString(json['status'], 'UNPAID'),
      payments: jsonList(json['payments'])
          .whereType<Map>()
          .map((item) => Payment.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
      dueDate: jsonNullableString(json['due_date']),
      note: jsonString(json['note']),
    );
  }
}

final debtsProvider = FutureProvider.autoDispose
    .family<List<DebtSummary>, DebtFilter>((ref, filter) async {
  final ledger = ref.watch(localStoreProvider).ledger;
  return (await ledger.listDebts(
    status: filter.status,
    outstandingOnly: filter == DebtFilter.owing,
    overdueOnly: filter == DebtFilter.overdue,
  ))
      .map(DebtSummary.fromJson)
      .toList();
});

final debtProvider =
    FutureProvider.autoDispose.family<DebtSummary, String>((ref, id) async {
  final ledger = ref.watch(localStoreProvider).ledger;
  return DebtSummary.fromJson(await ledger.getDebt(id));
});

final customerDebtsProvider = FutureProvider.autoDispose
    .family<List<DebtSummary>, String>((ref, customerId) async {
  final ledger = ref.watch(localStoreProvider).ledger;
  return (await ledger.listDebts(customerId: customerId, includePayments: true))
      .map(DebtSummary.fromJson)
      .toList();
});

Future<DebtSummary> recordMoneyLent(
  WidgetRef ref, {
  required String customerId,
  required String amount,
  String? dueDate,
  String note = '',
  required String requestKey,
}) async {
  final data = await ref.read(localStoreProvider).ledger.lendMoney(
        customerId: customerId,
        amount: amount,
        dueDate: dueDate,
        note: note,
        requestKey: requestKey,
      );
  return DebtSummary.fromJson(data);
}

Future<DebtSummary> recordRepayment(
  WidgetRef ref, {
  required String debtId,
  required String amount,
  required String method,
  required String? reference,
  required String requestKey,
}) async {
  final data = await ref.read(localStoreProvider).ledger.repay(
        debtId: debtId,
        amount: amount,
        method: method,
        reference: reference,
        requestKey: requestKey,
      );
  return DebtSummary.fromJson(data);
}
