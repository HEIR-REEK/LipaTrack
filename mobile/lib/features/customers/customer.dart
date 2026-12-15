import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../auth/session.dart';
import '../debts/debt.dart';
import '../lending/lending_models.dart';
import '../sales/sale.dart';

class Customer {
  const Customer({
    required this.id,
    required this.name,
    required this.phone,
    required this.location,
    required this.notes,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String phone;
  final String location;
  final String notes;
  final String createdAt;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  factory Customer.fromJson(Map<String, dynamic> json) {
    return Customer(
      id: jsonString(json['id']),
      name: jsonString(json['name'], 'Customer'),
      phone: jsonString(json['phone']),
      location: jsonString(json['location']),
      notes: jsonString(json['notes']),
      createdAt: jsonString(json['created_at']),
    );
  }
}

class CustomerProfile {
  const CustomerProfile({
    required this.customer,
    required this.sales,
    required this.debts,
    required this.borrowings,
  });

  final Customer customer;
  final List<SaleSummary> sales;
  final List<DebtSummary> debts;
  final List<Borrowing> borrowings;
}

final customersProvider =
    FutureProvider.autoDispose<List<Customer>>((ref) async {
  final ledger = ref.watch(localStoreProvider).ledger;
  return (await ledger.listCustomers()).map(Customer.fromJson).toList();
});

final customerProvider =
    FutureProvider.autoDispose.family<Customer, String>((ref, id) async {
  final ledger = ref.watch(localStoreProvider).ledger;
  return Customer.fromJson(await ledger.getCustomer(id));
});

final customerProfileProvider =
    FutureProvider.autoDispose.family<CustomerProfile, String>((ref, id) async {
  final results = await Future.wait<Object>([
    ref.watch(customerProvider(id).future),
    ref.watch(customerSalesProvider(id).future),
    ref.watch(customerDebtsProvider(id).future),
    ref.watch(customerBorrowingsProvider(id).future),
  ]);
  return CustomerProfile(
    customer: results[0] as Customer,
    sales: results[1] as List<SaleSummary>,
    debts: results[2] as List<DebtSummary>,
    borrowings: results[3] as List<Borrowing>,
  );
});

Future<Customer> saveCustomer(
  WidgetRef ref, {
  String? id,
  required String name,
  required String phone,
  required String location,
  required String notes,
}) async {
  final data = await ref.read(localStoreProvider).ledger.saveCustomer(
        id: id,
        name: name,
        phone: phone,
        location: location,
        notes: notes,
      );
  return Customer.fromJson(data);
}
