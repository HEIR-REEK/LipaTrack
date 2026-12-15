import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/brand_mark.dart';
import '../../core/formatting.dart';
import '../../core/ui.dart';
import '../../theme.dart';
import '../auth/account.dart';
import '../debts/debt.dart';
import '../debts/debts_screen.dart';
import '../inventory/inventory_screen.dart';
import '../lending/lending_screen.dart';
import '../notifications/notification.dart';
import '../notifications/notifications_screen.dart';
import '../sales/sales_history_screen.dart';
import '../shell/seller_actions.dart';
import 'dashboard_repository.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({required this.account, super.key});

  final Account account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(dashboardProvider);
    final unread =
        ref.watch(notificationsProvider).valueOrNull?.unreadCount ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            BrandMark(size: 35),
            SizedBox(width: 10),
            Flexible(
                child: Text('LipaTrack',
                    style: TextStyle(fontWeight: FontWeight.w800)))
          ],
        ),
        actions: [
          IconButton(
            tooltip: unread == 0 ? 'Alerts' : 'Alerts, $unread unread',
            onPressed: () => _open(context, const NotificationsScreen()),
            icon: Badge(
              isLabelVisible: unread > 0,
              label: Text(unread > 99 ? '99+' : '$unread'),
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(notificationsProvider);
          ref.invalidate(dashboardProvider);
          await ref.read(dashboardProvider.future);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(account.businessName,
                        style: const TextStyle(
                            color: muted,
                            fontWeight: FontWeight.w700,
                            fontSize: 15)),
                    const SizedBox(height: 4),
                    Text(
                        account.canSell
                            ? 'Your lending book'
                            : 'Your stock book',
                        style: const TextStyle(
                            color: ink,
                            fontWeight: FontWeight.w900,
                            fontSize: 30,
                            height: 1.13,
                            letterSpacing: -0.7)),
                    const SizedBox(height: 6),
                    Text(
                        account.canSell
                            ? 'Keep track of what people need to pay or bring back.'
                            : 'See what you have and what is running low.',
                        style: const TextStyle(color: muted)),
                    const SizedBox(height: 18),
                    if (account.canSell) ...[
                      const SectionTitle('Quick actions'),
                      const SizedBox(height: 9),
                      SellerActions(account: account),
                      const SizedBox(height: 22),
                    ],
                    data.when(
                      loading: () => const Padding(
                          padding: EdgeInsets.all(22),
                          child: Center(child: CircularProgressIndicator())),
                      error: (error, _) => AppErrorView(
                          message: readableError(error),
                          onRetry: () {
                            ref.invalidate(notificationsProvider);
                            ref.invalidate(dashboardProvider);
                          }),
                      data: (summary) =>
                          _Summary(account: account, data: summary),
                    ),
                    const SizedBox(height: 16),
                    const Text('Saved on this phone • Works without internet',
                        style: TextStyle(fontSize: 13, color: muted)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.account, required this.data});

  final Account account;
  final DashboardData data;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (account.canSell) ...[
            const SectionTitle('Still to come back'),
            const SizedBox(height: 9),
            Card(
              margin: EdgeInsets.zero,
              color: brandDark,
              elevation: 0,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              child: InkWell(
                onTap: () => _open(context, const DebtsScreen()),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Money people owe you',
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                      const SizedBox(height: 7),
                      Text(formatKsh(data.moneyOwed),
                          style: const TextStyle(
                              fontSize: 48,
                              height: 1.06,
                              fontWeight: FontWeight.w800,
                              color: Colors.white)),
                      const SizedBox(height: 10),
                      const Row(
                        children: [
                          Expanded(
                              child: Text('See who owes you',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700))),
                          Icon(Icons.arrow_forward,
                              color: Colors.white, size: 19)
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 9),
            _HomeLink(
              icon: Icons.inventory_2_outlined,
              title:
                  '${data.itemsOut} ${data.itemsOut == 1 ? 'item' : 'items'} still out',
              detail: 'See who has them',
              onTap: () => _open(
                  context,
                  LendingScreen(
                      accountRole: account.role,
                      initialFilter: ItemLoanFilter.out)),
            ),
            if (data.overduePayments > 0 || data.overdueReturns > 0) ...[
              const SizedBox(height: 20),
              const SectionTitle('Needs attention'),
              const SizedBox(height: 9),
              if (data.overduePayments > 0)
                _HomeLink(
                  icon: Icons.warning_amber_outlined,
                  title:
                      '${data.overduePayments} ${data.overduePayments == 1 ? 'payment' : 'payments'} overdue',
                  detail: 'See who needs to pay',
                  warning: true,
                  onTap: () => _open(context,
                      const DebtsScreen(initialFilter: DebtFilter.overdue)),
                ),
              if (data.overduePayments > 0 && data.overdueReturns > 0)
                const SizedBox(height: 8),
              if (data.overdueReturns > 0)
                _HomeLink(
                  icon: Icons.warning_amber_outlined,
                  title:
                      '${data.overdueReturns} ${data.overdueReturns == 1 ? 'return' : 'returns'} overdue',
                  detail: 'See what needs to come back',
                  warning: true,
                  onTap: () => _open(
                      context,
                      LendingScreen(
                          accountRole: account.role,
                          initialFilter: ItemLoanFilter.overdue)),
                ),
            ],
            const SizedBox(height: 20),
          ],
          const SectionTitle('Shop tools'),
          const SizedBox(height: 9),
          if (account.canSell) ...[
            _HomeLink(
              icon: Icons.receipt_long_outlined,
              title: 'Sales today: ${formatKsh(data.salesTotal)}',
              detail: 'See sales and receipts',
              onTap: () => _open(context, const SalesHistoryScreen()),
            ),
            const SizedBox(height: 8),
          ],
          _HomeLink(
            icon: Icons.storefront_outlined,
            title: 'Stock and products',
            detail: data.lowStockCount == 0
                ? 'Check what you have'
                : '${data.lowStockCount} ${data.lowStockCount == 1 ? 'product' : 'products'} running low',
            onTap: () =>
                _open(context, InventoryScreen(accountRole: account.role)),
          ),
        ],
      );
}

class _HomeLink extends StatelessWidget {
  const _HomeLink(
      {required this.icon,
      required this.title,
      required this.detail,
      required this.onTap,
      this.warning = false});

  final IconData icon;
  final String title;
  final String detail;
  final bool warning;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        color: warning ? const Color(0xFFFFF0EA) : Colors.white,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: cardBorder)),
        clipBehavior: Clip.antiAlias,
        elevation: 0,
        child: ListTile(
          leading:
              Icon(icon, color: warning ? const Color(0xFF8F3027) : brandGreen),
          title: Text(title),
          subtitle: Text(detail),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
      );
}

void _open(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
