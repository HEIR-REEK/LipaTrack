import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../auth/session.dart';

class SaleSummary {
  const SaleSummary({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.saleType,
    required this.createdAt,
    required this.total,
    required this.discount,
    this.subtotal,
  });

  final String id;
  final String? customerId;
  final String customerName;
  final String saleType;
  final String createdAt;
  final String total;
  final String discount;
  final String? subtotal;

  bool get isCredit => saleType == 'CREDIT';

  factory SaleSummary.fromJson(Map<String, dynamic> json) {
    return SaleSummary(
      id: jsonString(json['id']),
      customerId: jsonNullableString(json['customer_id']),
      customerName: jsonString(json['customer_name'], 'Walk-in'),
      saleType: jsonString(json['sale_type']),
      createdAt: jsonString(json['created_at']),
      total: jsonString(json['total'], '0'),
      discount: jsonString(json['discount'], '0'),
      subtotal: jsonNullableString(json['subtotal']),
    );
  }
}

class SaleLine {
  const SaleLine({
    required this.productId,
    required this.name,
    required this.unit,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
    this.stockUnit,
    this.stockQuantity,
  });

  final String productId;
  final String name;
  final String unit;
  final String quantity;
  final String unitPrice;
  final String lineTotal;
  final String? stockUnit;
  final String? stockQuantity;

  factory SaleLine.fromJson(Map<String, dynamic> json) {
    return SaleLine(
      productId: jsonString(json['product_id']),
      name: jsonString(json['name']),
      unit: jsonString(json['unit']),
      quantity: jsonString(json['quantity'], '0'),
      unitPrice: jsonString(json['unit_price'], '0'),
      lineTotal: jsonString(json['line_total'], '0'),
      stockUnit: jsonNullableString(json['stock_unit']),
      stockQuantity: jsonNullableString(json['stock_quantity']),
    );
  }
}

class SaleReceipt {
  const SaleReceipt({required this.sale, required this.lines});

  final SaleSummary sale;
  final List<SaleLine> lines;

  factory SaleReceipt.fromJson(Map<String, dynamic> json) {
    return SaleReceipt(
      sale: SaleSummary.fromJson(json),
      lines: jsonList(json['items'])
          .whereType<Map>()
          .map((item) => SaleLine.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
    );
  }
}

final salesProvider =
    FutureProvider.autoDispose<List<SaleSummary>>((ref) async {
  final ledger = ref.watch(localStoreProvider).ledger;
  return (await ledger.listSales()).map(SaleSummary.fromJson).toList();
});

final saleProvider =
    FutureProvider.autoDispose.family<SaleReceipt, String>((ref, id) async {
  final ledger = ref.watch(localStoreProvider).ledger;
  return SaleReceipt.fromJson(await ledger.getSale(id));
});

final customerSalesProvider = FutureProvider.autoDispose
    .family<List<SaleSummary>, String>((ref, id) async {
  final ledger = ref.watch(localStoreProvider).ledger;
  return (await ledger.listSales(customerId: id))
      .map(SaleSummary.fromJson)
      .toList();
});

Future<SaleReceipt> submitSale(
  WidgetRef ref, {
  required String saleType,
  required String? customerId,
  required List<Map<String, Object?>> items,
  required String discount,
  required String requestKey,
}) async {
  final data = await ref.read(localStoreProvider).ledger.checkout(
        saleType: saleType,
        customerId: customerId,
        items: items,
        discount: discount,
        requestKey: requestKey,
        canDiscount: ref.read(signedInAccountProvider)?.isManager == true,
      );
  return SaleReceipt.fromJson(data);
}
