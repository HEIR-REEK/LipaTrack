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
    final unread = ref.watch(notificationsProvider).valueOrNull?.unreadCount ?? 0;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 70,
        titleSpacing: 20,
        title: Row(
          children: [
            const BrandMark(size: 38),
            const SizedBox(width: 11),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('LipaTrack', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
                Text(account.businessName, style: const TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w600)),
              ],
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton.filledTonal(
              tooltip: unread == 0 ? 'Notifications' : '$unread unread notifications',
              onPressed: () => _open(context, const NotificationsScreen()),
              style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: brandDark,
                side: const BorderSide(color: cardBorder),
              ),
              icon: Badge(
                isLabelVisible: unread > 0,
                label: Text(unread > 99 ? '99+' : '$unread'),
                child: const Icon(Icons.notifications_none_rounded),
              ),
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
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 36),
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_greeting(account.userName), style: const TextStyle(fontSize: 14, color: muted, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(account.canSell ? 'Your business, at a glance.' : 'Your shop, in good shape.',
                    style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 18),
                  data.when(
                    loading: () => const SizedBox(height: 210, child: Center(child: CircularProgressIndicator())),
                    error: (error, _) => AppErrorView(
                      message: readableError(error),
                      onRetry: () {
                        ref.invalidate(notificationsProvider);
                        ref.invalidate(dashboardProvider);
                      },
                    ),
                    data: (summary) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (account.canSell) ...[
                          _BalanceCard(
                            amount: summary.moneyOwed,
                            onTap: () => _open(context, const DebtsScreen()),
                          ),
                          const SizedBox(height: 12),
                          _SalesPulseCard(
                            total: summary.salesTotal,
                            cash: summary.salesCash,
                            credit: summary.salesCredit,
                            onTap: () => _open(context, const SalesHistoryScreen()),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: _MetricCard(
                                  icon: Icons.inventory_2_rounded,
                                  label: 'Items out',
                                  value: formatQuantity(summary.itemsOut.toString()),
                                  color: const Color(0xFFE7F3ED),
                                  iconColor: brandGreen,
                                  onTap: () => _open(context, LendingScreen(
                                    accountRole: account.role,
                                    initialFilter: ItemLoanFilter.out,
                                  )),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _MetricCard(
                                  icon: Icons.schedule_rounded,
                                  label: 'Needs follow-up',
                                  value: '${summary.overduePayments + summary.overdueReturns}',
                                  color: const Color(0xFFFFEEE6),
                                  iconColor: const Color(0xFFC46A42),
                                  onTap: () => _open(context, const DebtsScreen(initialFilter: DebtFilter.overdue)),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 26),
                          const _SectionHeading(eyebrow: 'MOVE YOUR BUSINESS', title: 'What do you need to do?'),
                          const SizedBox(height: 12),
                          SellerActions(account: account),
                          const SizedBox(height: 26),
                        ],
                        const _SectionHeading(eyebrow: 'BUSINESS PULSE', title: 'Today at your shop'),
                        const SizedBox(height: 12),
                        _PulseCard(
                          icon: Icons.point_of_sale_rounded,
                          title: 'Sales today',
                          value: formatKsh(summary.salesTotal),
                          detail: 'View sales and receipts',
                          onTap: () => _open(context, const SalesHistoryScreen()),
                        ),
                        const SizedBox(height: 10),
                        _PulseCard(
                          icon: Icons.storefront_rounded,
                          title: 'Stock and products',
                          value: summary.lowStockCount == 0 ? 'Looking good' : '${summary.lowStockCount} low',
                          detail: summary.lowStockCount == 0 ? 'Review your product list' : 'Products to check today',
                          warning: summary.lowStockCount > 0,
                          onTap: () => _open(context, InventoryScreen(accountRole: account.role)),
                        ),
                        if (account.canSell && (summary.overduePayments > 0 || summary.overdueReturns > 0)) ...[
                          const SizedBox(height: 26),
                          const _SectionHeading(eyebrow: 'A LITTLE NUDGE', title: 'Follow-ups'),
                          const SizedBox(height: 12),
                          if (summary.overduePayments > 0)
                            _PulseCard(
                              icon: Icons.payments_rounded,
                              title: '${summary.overduePayments} overdue ${summary.overduePayments == 1 ? 'payment' : 'payments'}',
                              value: 'Review',
                              detail: 'See customers who need a reminder',
                              warning: true,
                              onTap: () => _open(context, const DebtsScreen(initialFilter: DebtFilter.overdue)),
                            ),
                          if (summary.overduePayments > 0 && summary.overdueReturns > 0)
                            const SizedBox(height: 10),
                          if (summary.overdueReturns > 0)
                            _PulseCard(
                              icon: Icons.assignment_return_rounded,
                              title: '${summary.overdueReturns} late ${summary.overdueReturns == 1 ? 'return' : 'returns'}',
                              value: 'Review',
                              detail: 'See items that should be back',
                              warning: true,
                              onTap: () => _open(context, LendingScreen(accountRole: account.role, initialFilter: ItemLoanFilter.overdue)),
                            ),
                        ],
                        const SizedBox(height: 24),
                        const Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.offline_bolt_rounded, size: 15, color: brandGreen),
                              SizedBox(width: 6),
                              Text('Your records are saved securely on this phone', style: TextStyle(fontSize: 12, color: muted)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _greeting(String name) {
  final hour = DateTime.now().hour;
  final part = hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening';
  final firstName = name.trim().split(RegExp(r'\s+')).firstOrNull ?? '';
  return firstName.isEmpty ? '$part 👋' : '$part, $firstName 👋';
}

class _SalesPulseCard extends StatelessWidget {
  const _SalesPulseCard({
    required this.total,
    required this.cash,
    required this.credit,
    required this.onTap,
  });

  final String total;
  final String cash;
  final String credit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final totalValue = double.tryParse(total) ?? 0;
    final cashValue = double.tryParse(cash) ?? 0;
    final cashShare = totalValue <= 0 ? 0.0 : (cashValue / totalValue).clamp(0.0, 1.0);

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(17, 15, 17, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('Sales today', style: TextStyle(fontSize: 13, color: muted, fontWeight: FontWeight.w700)),
                  ),
                  Text(formatKsh(total), style: const TextStyle(fontSize: 20, color: ink, fontWeight: FontWeight.w900, letterSpacing: -.5)),
                  const SizedBox(width: 5),
                  const Icon(Icons.arrow_outward_rounded, size: 16, color: brandGreen),
                ],
              ),
              const SizedBox(height: 13),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: cashShare,
                  minHeight: 7,
                  backgroundColor: const Color(0xFFEDE9F7),
                  color: brandGreen,
                ),
              ),
              const SizedBox(height: 11),
              Row(
                children: [
                  Expanded(child: _SalesBreakdown(label: 'Cash received', amount: cash, tint: brandGreen)),
                  const SizedBox(width: 12),
                  Expanded(child: _SalesBreakdown(label: 'Credit sales', amount: credit, tint: const Color(0xFF8370B8))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SalesBreakdown extends StatelessWidget {
  const _SalesBreakdown({required this.label, required this.amount, required this.tint});

  final String label;
  final String amount;
  final Color tint;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(width: 7, height: 7, decoration: BoxDecoration(color: tint, shape: BoxShape.circle)),
      const SizedBox(width: 6),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: muted, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(formatKsh(amount), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: ink, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    ],
  );
}

class _BalanceCard extends StatefulWidget {
  const _BalanceCard({required this.amount, required this.onTap});

  final String amount;
  final VoidCallback onTap;

  @override
  State<_BalanceCard> createState() => _BalanceCardState();
}

class _BalanceCardState extends State<_BalanceCard> {
  bool _obscured = false;

  @override
  Widget build(BuildContext context) => Material(
    color: brandDark,
    borderRadius: BorderRadius.circular(26),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: widget.onTap,
      child: Stack(
        children: [
          const Positioned(
            right: -28,
            top: -42,
            child: _OrbitMark(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 19),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const Icon(Icons.account_balance_wallet_rounded, color: accentLime, size: 18),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text('MONEY OWED TO YOU', style: TextStyle(color: Color(0xFFC1D9CF), fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w800)),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: _obscured ? 'Show balance' : 'Hide balance',
                      onPressed: () => setState(() => _obscured = !_obscured),
                      icon: Icon(_obscured ? Icons.visibility_off_rounded : Icons.visibility_rounded, color: Colors.white70, size: 19),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(begin: const Offset(0, .15), end: Offset.zero).animate(animation),
                      child: child,
                    ),
                  ),
                  child: Text(
                    _obscured ? 'KSh  ••••••' : formatKsh(widget.amount),
                    key: ValueKey(_obscured),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 35, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -1.1),
                  ),
                ),
                const SizedBox(height: 15),
                Row(
                  children: [
                    const Expanded(child: Text('Open your credit book', style: TextStyle(color: Color(0xFFD6E7DF), fontSize: 13, fontWeight: FontWeight.w600))),
                    Container(
                      width: 34,
                      height: 34,
                      decoration: const BoxDecoration(color: accentLime, shape: BoxShape.circle),
                      child: const Icon(Icons.arrow_outward_rounded, color: brandDark, size: 17),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _OrbitMark extends StatelessWidget {
  const _OrbitMark();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 190,
    height: 190,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: .07), width: 24),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: accentLime.withValues(alpha: .12), width: 2),
          ),
        ),
      ),
    ),
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    required this.iconColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    borderRadius: BorderRadius.circular(22),
    child: InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: iconColor, size: 21),
            const SizedBox(height: 12),
            Text(value, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, color: ink, letterSpacing: -.6)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    ),
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.eyebrow, required this.title});

  final String eyebrow;
  final String title;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(eyebrow, style: const TextStyle(color: brandGreen, fontSize: 10, letterSpacing: 1.25, fontWeight: FontWeight.w900)),
      const SizedBox(height: 3),
      Text(title, style: Theme.of(context).textTheme.titleLarge),
    ],
  );
}

class _PulseCard extends StatelessWidget {
  const _PulseCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.detail,
    required this.onTap,
    this.warning = false,
  });

  final IconData icon;
  final String title;
  final String value;
  final String detail;
  final VoidCallback onTap;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final tint = warning ? const Color(0xFFFFEEE6) : Colors.white;
    final foreground = warning ? const Color(0xFFC46A42) : brandGreen;
    return Material(
      color: tint,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: foreground.withValues(alpha: .1), borderRadius: BorderRadius.circular(15)),
                child: Icon(icon, color: foreground, size: 21),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                    const SizedBox(height: 2),
                    Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: muted)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(value, style: TextStyle(fontSize: 12, color: foreground, fontWeight: FontWeight.w800)),
              const SizedBox(width: 3),
              Icon(Icons.chevron_right_rounded, color: foreground, size: 19),
            ],
          ),
        ),
      ),
    );
  }
}

void _open(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
