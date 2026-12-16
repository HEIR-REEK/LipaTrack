import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/local_data_exception.dart';
import '../auth/session.dart';
import '../notifications/notification.dart';

class DashboardData {
  const DashboardData({
    required this.salesTotal,
    this.salesCash = '0.00',
    this.salesCredit = '0.00',
    required this.moneyOwed,
    required this.overduePayments,
    required this.itemsOut,
    required this.overdueReturns,
    required this.lowStockCount,
  });

  final String salesTotal;
  final String salesCash;
  final String salesCredit;
  final String moneyOwed;
  final int overduePayments;
  final num itemsOut;
  final int overdueReturns;
  final int lowStockCount;

  factory DashboardData.fromJson(Map<String, dynamic> json) {
    final sales = jsonMap(json['sales_today']);
    final debts = jsonMap(json['outstanding_debts']);
    return DashboardData(
      salesTotal: jsonString(sales['total'], '0'),
      salesCash: jsonString(sales['cash'], '0'),
      salesCredit: jsonString(sales['credit'], '0'),
      moneyOwed: jsonString(debts['total'], '0'),
      overduePayments: jsonInt(debts['overdue_count']),
      itemsOut: jsonNum(json['items_out_count']),
      overdueReturns: jsonInt(json['overdue_borrowings_count']),
      lowStockCount: jsonInt(json['low_stock_count']),
    );
  }
}

final dashboardProvider =
    FutureProvider.autoDispose<DashboardData>((ref) async {
  final account = ref.watch(signedInAccountProvider);
  if (account == null) {
    throw const LocalDataException('Sign in to see your records.');
  }
  final store = ref.watch(localStoreProvider);
  await ref.watch(notificationsProvider.future);
  return DashboardData.fromJson(await store.insights
      .dashboard(business: account.businessName, role: account.role));
});
