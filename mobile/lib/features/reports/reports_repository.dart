import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../auth/session.dart';

class MoneyTotals {
  const MoneyTotals({
    required this.count,
    required this.total,
    required this.cash,
    required this.credit,
    required this.discount,
  });

  final int count;
  final String total;
  final String cash;
  final String credit;
  final String discount;

  factory MoneyTotals.fromJson(Map<String, dynamic> json) {
    return MoneyTotals(
      count: jsonInt(json['sales_count'] ?? json['count']),
      total: jsonString(json['total'], '0'),
      cash: jsonString(json['cash'], '0'),
      credit: jsonString(json['credit'], '0'),
      discount: jsonString(json['discount'], '0'),
    );
  }
}

class SalesBucket {
  const SalesBucket({
    required this.period,
    required this.count,
    required this.total,
    required this.cash,
    required this.credit,
    required this.discount,
  });

  final String period;
  final int count;
  final String total;
  final String cash;
  final String credit;
  final String discount;

  factory SalesBucket.fromJson(Map<String, dynamic> json) {
    return SalesBucket(
      period: jsonString(json['period']),
      count: jsonInt(json['sales_count']),
      total: jsonString(json['total'], '0'),
      cash: jsonString(json['cash'], '0'),
      credit: jsonString(json['credit'], '0'),
      discount: jsonString(json['discount'], '0'),
    );
  }
}

class SalesReport {
  const SalesReport({
    required this.start,
    required this.end,
    required this.totals,
    required this.buckets,
  });

  final String start;
  final String end;
  final MoneyTotals totals;
  final List<SalesBucket> buckets;

  factory SalesReport.fromJson(Map<String, dynamic> json) {
    return SalesReport(
      start: jsonString(json['start']),
      end: jsonString(json['end']),
      totals: MoneyTotals.fromJson(jsonMap(json['totals'])),
      buckets: jsonList(json['buckets'])
          .whereType<Map>()
          .map(
            (item) => SalesBucket.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
    );
  }
}

class ReportDebt {
  const ReportDebt({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.createdAt,
    required this.originalAmount,
    required this.amountPaid,
    required this.balance,
    required this.status,
    required this.ageDays,
    required this.overdue,
  });

  final String id;
  final String customerId;
  final String customerName;
  final String createdAt;
  final String originalAmount;
  final String amountPaid;
  final String balance;
  final String status;
  final int ageDays;
  final bool overdue;

  factory ReportDebt.fromJson(Map<String, dynamic> json) {
    return ReportDebt(
      id: jsonString(json['id']),
      customerId: jsonString(json['customer_id']),
      customerName: jsonString(json['customer_name'], 'Customer'),
      createdAt: jsonString(json['created_at']),
      originalAmount: jsonString(json['original_amount'], '0'),
      amountPaid: jsonString(json['amount_paid'], '0'),
      balance: jsonString(json['balance'], '0'),
      status: jsonString(json['status']),
      ageDays: jsonInt(json['age_days']),
      overdue: jsonBool(json['overdue']),
    );
  }
}

class DebtsReport {
  const DebtsReport({
    required this.overdueDays,
    required this.count,
    required this.originalAmount,
    required this.amountPaid,
    required this.outstanding,
    required this.overdueCount,
    required this.overdueAmount,
    required this.byStatus,
    required this.debts,
  });

  final int overdueDays;
  final int count;
  final String originalAmount;
  final String amountPaid;
  final String outstanding;
  final int overdueCount;
  final String overdueAmount;
  final Map<String, ({int count, String outstanding})> byStatus;
  final List<ReportDebt> debts;

  factory DebtsReport.fromJson(Map<String, dynamic> json) {
    final totals = jsonMap(json['totals']);
    final byStatus = jsonMap(json['by_status']);
    return DebtsReport(
      overdueDays: jsonInt(json['overdue_days']),
      count: jsonInt(totals['count']),
      originalAmount: jsonString(totals['original_amount'], '0'),
      amountPaid: jsonString(totals['amount_paid'], '0'),
      outstanding: jsonString(totals['outstanding'], '0'),
      overdueCount: jsonInt(totals['overdue_count']),
      overdueAmount: jsonString(totals['overdue_amount'], '0'),
      byStatus: {
        for (final entry in byStatus.entries)
          if (entry.value is Map)
            entry.key: (
              count: jsonInt((entry.value as Map)['count']),
              outstanding: jsonString(
                (entry.value as Map)['outstanding'],
                '0',
              ),
            ),
      },
      debts: jsonList(json['debts'])
          .whereType<Map>()
          .map((item) => ReportDebt.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
    );
  }
}

class ReportProduct {
  const ReportProduct({
    required this.id,
    required this.name,
    required this.category,
    required this.unit,
    required this.price,
    required this.quantity,
    required this.threshold,
    required this.costValue,
    required this.retailValue,
    required this.low,
  });

  final String id;
  final String name;
  final String category;
  final String unit;
  final String price;
  final String quantity;
  final String threshold;
  final String costValue;
  final String retailValue;
  final bool low;

  factory ReportProduct.fromJson(Map<String, dynamic> json) {
    return ReportProduct(
      id: jsonString(json['id']),
      name: jsonString(json['name']),
      category: jsonString(json['category']),
      unit: jsonString(json['unit']),
      price: jsonString(json['price'], '0'),
      quantity: jsonString(json['quantity'], '0'),
      threshold: jsonString(json['threshold'], '0'),
      costValue: jsonString(json['cost_value'], '0'),
      retailValue: jsonString(json['retail_value'], '0'),
      low: jsonBool(json['low']),
    );
  }
}

class InventoryReport {
  const InventoryReport({
    required this.productCount,
    required this.lowStockCount,
    required this.costValue,
    required this.retailValue,
    required this.products,
  });

  final int productCount;
  final int lowStockCount;
  final String costValue;
  final String retailValue;
  final List<ReportProduct> products;

  factory InventoryReport.fromJson(Map<String, dynamic> json) {
    final totals = jsonMap(json['totals']);
    return InventoryReport(
      productCount: jsonInt(totals['product_count']),
      lowStockCount: jsonInt(totals['low_stock_count']),
      costValue: jsonString(totals['cost_value'], '0'),
      retailValue: jsonString(totals['retail_value'], '0'),
      products: jsonList(json['products'])
          .whereType<Map>()
          .map(
            (item) => ReportProduct.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
    );
  }
}

class ReportBorrowing {
  const ReportBorrowing({
    required this.id,
    required this.customerName,
    required this.itemName,
    required this.quantity,
    required this.unit,
    required this.outstanding,
    required this.dueDate,
    required this.overdue,
    required this.daysOverdue,
    required this.status,
    this.returnedGood = 0,
    this.returnedDamaged = 0,
    this.returnedMissing = 0,
  });

  final String id;
  final String customerName;
  final String itemName;
  final num quantity;
  final String unit;
  final num outstanding;
  final String dueDate;
  final bool overdue;
  final int daysOverdue;
  final String status;
  final num returnedGood;
  final num returnedDamaged;
  final num returnedMissing;

  factory ReportBorrowing.fromJson(Map<String, dynamic> json) {
    return ReportBorrowing(
      id: jsonString(json['id']),
      customerName: jsonString(json['customer_name'], 'Customer'),
      itemName: jsonString(json['item_name']),
      quantity: jsonNum(json['quantity']),
      unit: jsonString(json['unit'], 'item'),
      outstanding: jsonNum(json['outstanding']),
      dueDate: jsonString(json['due_date']),
      overdue: jsonBool(json['overdue']),
      daysOverdue: jsonInt(json['days_overdue']),
      status: jsonString(json['status']),
      returnedGood: jsonNum(json['returned_good']),
      returnedDamaged: jsonNum(json['returned_damaged']),
      returnedMissing: jsonNum(json['returned_missing']),
    );
  }
}

class BorrowingsReport {
  const BorrowingsReport({
    required this.activeLoans,
    required this.overdueLoans,
    required this.totalOutstandingUnits,
    required this.overdueUnits,
    required this.borrowings,
  });

  final int activeLoans;
  final int overdueLoans;
  final num totalOutstandingUnits;
  final num overdueUnits;
  final List<ReportBorrowing> borrowings;

  factory BorrowingsReport.fromJson(Map<String, dynamic> json) {
    final totals = jsonMap(json['totals']);
    return BorrowingsReport(
      activeLoans: jsonInt(totals['active_loans']),
      overdueLoans: jsonInt(totals['overdue_loans']),
      totalOutstandingUnits: jsonNum(totals['total_outstanding_units']),
      overdueUnits: jsonNum(totals['overdue_units']),
      borrowings: jsonList(json['borrowings'])
          .whereType<Map>()
          .map(
            (item) => ReportBorrowing.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
    );
  }
}

class ReportRepayment {
  const ReportRepayment({
    required this.id,
    required this.customerName,
    required this.amount,
    required this.method,
    required this.reference,
    required this.verification,
    required this.createdAt,
  });

  final String id;
  final String customerName;
  final String amount;
  final String method;
  final String? reference;
  final String verification;
  final String createdAt;

  factory ReportRepayment.fromJson(Map<String, dynamic> json) {
    return ReportRepayment(
      id: jsonString(json['id']),
      customerName: jsonString(json['customer_name'], 'Customer'),
      amount: jsonString(json['amount'], '0'),
      method: jsonString(json['method']),
      reference: jsonNullableString(json['reference']),
      verification: jsonString(json['verification']),
      createdAt: jsonString(json['created_at']),
    );
  }
}

class RepaymentsReport {
  const RepaymentsReport({
    required this.start,
    required this.end,
    required this.count,
    required this.total,
    required this.cash,
    required this.mpesa,
    required this.repayments,
  });

  final String start;
  final String end;
  final int count;
  final String total;
  final String cash;
  final String mpesa;
  final List<ReportRepayment> repayments;

  factory RepaymentsReport.fromJson(Map<String, dynamic> json) {
    final totals = jsonMap(json['totals']);
    return RepaymentsReport(
      start: jsonString(json['start']),
      end: jsonString(json['end']),
      count: jsonInt(totals['count']),
      total: jsonString(totals['total'], '0'),
      cash: jsonString(totals['cash'], '0'),
      mpesa: jsonString(totals['mpesa'], '0'),
      repayments: jsonList(json['repayments'])
          .whereType<Map>()
          .map(
            (item) => ReportRepayment.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
    );
  }
}

typedef SalesReportQuery = ({String period, String? start, String? end});
typedef DebtsReportQuery = ({String? status, bool overdueOnly});
typedef RepaymentsReportQuery = ({String? start, String? end});

final salesReportProvider = FutureProvider.autoDispose
    .family<SalesReport, SalesReportQuery>((ref, query) async {
  final reports = ref.watch(localStoreProvider).reports;
  return SalesReport.fromJson(
    await reports.sales(
        period: query.period, start: query.start, end: query.end),
  );
});

final debtsReportProvider = FutureProvider.autoDispose
    .family<DebtsReport, DebtsReportQuery>((ref, query) async {
  final reports = ref.watch(localStoreProvider).reports;
  return DebtsReport.fromJson(
    await reports.debts(status: query.status, overdueOnly: query.overdueOnly),
  );
});

final inventoryReportProvider = FutureProvider.autoDispose
    .family<InventoryReport, bool>((ref, lowOnly) async {
  final reports = ref.watch(localStoreProvider).reports;
  return InventoryReport.fromJson(
      await reports.inventory(lowStockOnly: lowOnly));
});

final borrowingsReportProvider =
    FutureProvider.autoDispose<BorrowingsReport>((ref) async {
  final reports = ref.watch(localStoreProvider).reports;
  return BorrowingsReport.fromJson(await reports.borrowings());
});

final repaymentsReportProvider = FutureProvider.autoDispose
    .family<RepaymentsReport, RepaymentsReportQuery>((ref, query) async {
  final reports = ref.watch(localStoreProvider).reports;
  return RepaymentsReport.fromJson(
    await reports.repayments(start: query.start, end: query.end),
  );
});
