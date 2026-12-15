import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../auth/session.dart';
import '../notifications/notification.dart';
import '../reports/reports_repository.dart';

class UnitOption {
  const UnitOption({
    required this.name,
    required this.base,
    required this.decimals,
    required this.factor,
    this.id = '',
  });

  final String id;
  final String name;
  final String base;
  final bool decimals;
  final Decimal factor;

  factory UnitOption.fromJson(Map<String, dynamic> json) {
    return UnitOption(
      id: jsonString(json['id']),
      name: jsonString(json['name']),
      base: jsonString(json['base']),
      decimals: jsonBool(json['decimals']),
      factor: Decimal.tryParse(jsonString(json['factor'], '1')) ?? Decimal.one,
    );
  }
}

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.category,
    required this.code,
    required this.description,
    required this.price,
    required this.cost,
    required this.threshold,
    required this.quantity,
    required this.unit,
    required this.low,
  });

  final String id;
  final String name;
  final String category;
  final String? code;
  final String description;
  final String price;
  final String cost;
  final String threshold;
  final String quantity;
  final String unit;
  final bool low;

  factory Product.fromJson(Map<String, dynamic> json) {
    return Product(
      id: jsonString(json['id']),
      name: jsonString(json['name'], 'Product'),
      category: jsonString(json['category']),
      code: jsonNullableString(json['code']),
      description: jsonString(json['description']),
      price: jsonString(json['price'], '0'),
      cost: jsonString(json['cost'], '0'),
      threshold: jsonString(json['threshold'], '0'),
      quantity: jsonString(json['quantity'], '0'),
      unit: jsonString(json['unit']),
      low: jsonBool(json['low']),
    );
  }
}

class InventoryData {
  const InventoryData({
    required this.products,
    required this.units,
    required this.role,
    required this.business,
  });

  final List<Product> products;
  final List<UnitOption> units;
  final String role;
  final String business;

  UnitOption? unitNamed(String name) {
    for (final unit in units) {
      if (unit.name == name) return unit;
    }
    return null;
  }

  /// Units that can measure the same base as [unit] (kg/g, L/ml, ...).
  List<UnitOption> compatibleUnits(UnitOption? unit) {
    if (unit == null) return units;
    return units.where((candidate) => candidate.base == unit.base).toList();
  }

  factory InventoryData.fromJson(Map<String, dynamic> json) {
    return InventoryData(
      products: jsonList(json['products'])
          .whereType<Map>()
          .map((item) => Product.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
      units: jsonList(json['units'])
          .whereType<Map>()
          .map((item) => UnitOption.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
      role: jsonString(json['role']),
      business: jsonString(json['business']),
    );
  }
}

/// Converts a quantity from [source] into [target] without floating point.
Decimal convertQuantity(
  Decimal quantity,
  UnitOption source,
  UnitOption target,
) {
  final rational = quantity.toRational() *
      source.factor.toRational() /
      target.factor.toRational();
  return rational.toDecimal(scaleOnInfinitePrecision: 12);
}

/// Display-only line estimate. SQLite checkout validates and saves exact totals.
Decimal estimatedLineTotal(
  Decimal quantity,
  UnitOption source,
  UnitOption target,
  Decimal price,
) {
  return (convertQuantity(quantity, source, target) * price).round(scale: 2);
}

/// Base-unit stock equivalent used to warn about overselling before submit.
Decimal stockUsed(Decimal quantity, UnitOption source, UnitOption target) {
  return convertQuantity(quantity, source, target);
}

final inventoryProvider =
    FutureProvider.autoDispose<InventoryData>((ref) async {
  final inventory = ref.watch(localStoreProvider).inventory;
  final account = ref.watch(signedInAccountProvider);
  return InventoryData.fromJson({
    ...await inventory.read(),
    'role': account?.role,
    'business': account?.businessName,
  });
});

Future<void> createProduct(
  WidgetRef ref, {
  required String name,
  required String category,
  required String? code,
  required String description,
  required String price,
  required String cost,
  required String threshold,
  required String unit,
  required String quantity,
}) async {
  await ref.read(localStoreProvider).inventory.createProduct(
    details: {
      'name': name,
      'category': category,
      'code': code,
      'description': description,
      'price': price,
      'cost': cost,
      'threshold': threshold,
    },
    unit: unit,
    quantity: quantity,
  );
  _refreshStockInsights(ref);
}

Future<void> updateProduct(
  WidgetRef ref, {
  required String id,
  required String name,
  required String category,
  required String? code,
  required String description,
  required String price,
  required String cost,
  required String threshold,
}) async {
  await ref.read(localStoreProvider).inventory.updateProduct(id, {
    'name': name,
    'category': category,
    'code': code,
    'description': description,
    'price': price,
    'cost': cost,
    'threshold': threshold,
  });
  _refreshStockInsights(ref);
}

Future<void> recordStockChange(
  WidgetRef ref, {
  required String productId,
  required String quantity,
  required String? unit,
  required String reason,
  required bool receipt,
}) async {
  await ref.read(localStoreProvider).inventory.changeStock(
        productId: productId,
        quantity: quantity,
        unit: unit,
        reason: reason,
        receipt: receipt,
      );
  _refreshStockInsights(ref);
}

Future<void> createCustomUnit(
  WidgetRef ref, {
  required String name,
  required String base,
  required String factor,
  required bool decimals,
}) async {
  await ref.read(localStoreProvider).inventory.createUnit(
        name: name,
        base: base,
        factor: factor,
        decimals: decimals,
      );
}

void _refreshStockInsights(WidgetRef ref) {
  if (!ref.context.mounted) return;
  ref.invalidate(notificationsProvider);
  ref.invalidate(inventoryReportProvider);
}
