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
    final summary = data.valueOrNull;

    void reload() {
      ref.invalidate(notificationsProvider);
      ref.invalidate(dashboardProvider);
    }

    Widget? heroCard;
    if (account.canSell) {
      heroCard = summary != null
          ? _BalanceCard(
              amount: summary.moneyOwed,
              onTap: () => _open(context, const DebtsScreen()),
            )
          : data.isLoading
              ? const _BalanceSkeleton()
              : null;
    }

    return Scaffold(
      body: RefreshIndicator(
        edgeOffset: MediaQuery.paddingOf(context).top,
        onRefresh: () async {
          reload();
          await ref.read(dashboardProvider.future);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          children: [
            _Hero(
              account: account,
              unread: unread,
              onBell: () => _open(context, const NotificationsScreen()),
              balance: heroCard,
            ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 20, 18, 36),
                  child: data.when(
                    loading: () => const _HomeSkeleton(),
                    error: (error, _) => AppErrorView(
                      message: readableError(error),
                      onRetry: reload,
                    ),
                    data: (summary) => _body(context, summary),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, DashboardData summary) {
    var step = 0;
    int next() => step++;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (account.canSell) ...[
          FadeSlideIn(
            index: next(),
            child: _SalesPulseCard(
              total: summary.salesTotal,
              cash: summary.salesCash,
              credit: summary.salesCredit,
              onTap: () => _open(context, const SalesHistoryScreen()),
            ),
          ),
          const SizedBox(height: 14),
          FadeSlideIn(
            index: next(),
            child: Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    icon: Icons.inventory_2_rounded,
                    label: 'Items out',
                    value: formatQuantity(summary.itemsOut.toString()),
                    color: const Color(0xFFE7F3ED),
                    iconColor: brandGreen,
                    onTap: () => _open(
                      context,
                      LendingScreen(
                        accountRole: account.role,
                        initialFilter: ItemLoanFilter.out,
                      ),
                    ),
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
                    onTap: () => _open(
                      context,
                      const DebtsScreen(initialFilter: DebtFilter.overdue),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          FadeSlideIn(
            index: next(),
            child: const _SectionHeading(
              eyebrow: 'MOVE YOUR BUSINESS',
              title: 'What do you need to do?',
            ),
          ),
          const SizedBox(height: 12),
          FadeSlideIn(index: next(), child: SellerActions(account: account)),
          const SizedBox(height: 28),
        ],
        FadeSlideIn(
          index: next(),
          child: const _SectionHeading(
            eyebrow: 'BUSINESS PULSE',
            title: 'Today at your shop',
          ),
        ),
        const SizedBox(height: 12),
        FadeSlideIn(
          index: next(),
          child: _PulseCard(
            icon: Icons.point_of_sale_rounded,
            title: 'Sales today',
            value: formatKsh(summary.salesTotal),
            detail: 'View sales and receipts',
            onTap: () => _open(context, const SalesHistoryScreen()),
          ),
        ),
        const SizedBox(height: 10),
        FadeSlideIn(
          index: next(),
          child: _PulseCard(
            icon: Icons.storefront_rounded,
            title: 'Stock and products',
            value: summary.lowStockCount == 0
                ? 'Looking good'
                : '${summary.lowStockCount} low',
            detail: summary.lowStockCount == 0
                ? 'Review your product list'
                : 'Products to check today',
            warning: summary.lowStockCount > 0,
            onTap: () => _open(context, InventoryScreen(accountRole: account.role)),
          ),
        ),
        if (account.canSell &&
            (summary.overduePayments > 0 || summary.overdueReturns > 0)) ...[
          const SizedBox(height: 28),
          FadeSlideIn(
            index: next(),
            child: const _SectionHeading(
              eyebrow: 'A LITTLE NUDGE',
              title: 'Follow-ups',
            ),
          ),
          const SizedBox(height: 12),
          if (summary.overduePayments > 0)
            FadeSlideIn(
              index: next(),
              child: _PulseCard(
                icon: Icons.payments_rounded,
                title:
                    '${summary.overduePayments} overdue ${summary.overduePayments == 1 ? 'payment' : 'payments'}',
                value: 'Review',
                detail: 'See customers who need a reminder',
                warning: true,
                onTap: () => _open(
                  context,
                  const DebtsScreen(initialFilter: DebtFilter.overdue),
                ),
              ),
            ),
          if (summary.overduePayments > 0 && summary.overdueReturns > 0)
            const SizedBox(height: 10),
          if (summary.overdueReturns > 0)
            FadeSlideIn(
              index: next(),
              child: _PulseCard(
                icon: Icons.assignment_return_rounded,
                title:
                    '${summary.overdueReturns} late ${summary.overdueReturns == 1 ? 'return' : 'returns'}',
                value: 'Review',
                detail: 'See items that should be back',
                warning: true,
                onTap: () => _open(
                  context,
                  LendingScreen(
                    accountRole: account.role,
                    initialFilter: ItemLoanFilter.overdue,
                  ),
                ),
              ),
            ),
        ],
        const SizedBox(height: 26),
        const Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_rounded, size: 14, color: brandGreen),
              SizedBox(width: 6),
              Text(
                'Your records are saved securely on this phone',
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String _greeting(String name) {
  final hour = DateTime.now().hour;
  final part = hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening';
  final firstName = name.trim().split(RegExp(r'\s+')).firstOrNull ?? '';
  return firstName.isEmpty ? '$part 👋' : '$part, $firstName 👋';
}

/// Deep-green header with greeting, notifications and (for sellers) the
/// "money owed" balance card.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.account,
    required this.unread,
    required this.onBell,
    this.balance,
  });

  final Account account;
  final int unread;
  final VoidCallback onBell;
  final Widget? balance;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        gradient: brandGradient,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(34)),
      ),
      child: Stack(
        children: [
          const Positioned(right: -58, top: -52, child: _OrbitMark()),
          Padding(
            padding: EdgeInsets.fromLTRB(20, top + 14, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: const BrandMark(size: 38),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _greeting(account.userName),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.white.withValues(alpha: .72),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            account.businessName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton.filledTonal(
                      tooltip: unread == 0
                          ? 'Notifications'
                          : '$unread unread notifications',
                      onPressed: onBell,
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: .14),
                        foregroundColor: Colors.white,
                      ),
                      icon: Badge(
                        isLabelVisible: unread > 0,
                        label: Text(unread > 99 ? '99+' : '$unread'),
                        child: const Icon(Icons.notifications_none_rounded),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Text(
                  account.canSell
                      ? 'Your business,\nat a glance.'
                      : 'Your shop,\nin good shape.',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 30,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                  ),
                ),
                if (balance != null) ...[
                  const SizedBox(height: 22),
                  balance!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BalanceSkeleton extends StatelessWidget {
  const _BalanceSkeleton();

  @override
  Widget build(BuildContext context) => Container(
        height: 152,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(26),
        ),
      );
}

class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) => const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SkeletonBox(height: 104, radius: 20),
          SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: SkeletonBox(height: 104, radius: 22)),
              SizedBox(width: 12),
              Expanded(child: SkeletonBox(height: 104, radius: 22)),
            ],
          ),
          SizedBox(height: 28),
          SkeletonBox(height: 18, width: 180),
          SizedBox(height: 14),
          SkeletonBox(height: 139, radius: 21),
        ],
      );
}

/// White tappable surface with a soft shadow and ripple.
class _TapSurface extends StatelessWidget {
  const _TapSurface({
    required this.child,
    required this.onTap,
    this.color = Colors.white,
    this.radius = 20,
    this.shadow = true,
  });

  final Widget child;
  final VoidCallback onTap;
  final Color color;
  final double radius;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: shape,
        boxShadow: shadow ? softShadow : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: child),
      ),
    );
  }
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

    return _TapSurface(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Sales today', style: TextStyle(fontSize: 13, color: muted, fontWeight: FontWeight.w700)),
                ),
                Text(formatKsh(total), style: const TextStyle(fontSize: 21, color: ink, fontWeight: FontWeight.w900, letterSpacing: -.5)),
                const SizedBox(width: 6),
                Container(
                  width: 26,
                  height: 26,
                  decoration: const BoxDecoration(color: brandTint, shape: BoxShape.circle),
                  child: const Icon(Icons.arrow_outward_rounded, size: 14, color: brandGreen),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: cashShare),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => LinearProgressIndicator(
                  value: value,
                  minHeight: 8,
                  backgroundColor: const Color(0xFFE6E0F5),
                  color: brandGreen,
                ),
              ),
            ),
            const SizedBox(height: 12),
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
      Container(width: 8, height: 8, decoration: BoxDecoration(color: tint, shape: BoxShape.circle)),
      const SizedBox(width: 7),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(formatKsh(amount), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: ink, fontWeight: FontWeight.w800)),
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
    color: Colors.white,
    elevation: 10,
    shadowColor: const Color(0x66021A14),
    borderRadius: BorderRadius.circular(26),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: widget.onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 10, 0),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: brandTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.account_balance_wallet_rounded, color: brandGreen, size: 19),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'MONEY OWED TO YOU',
                    style: TextStyle(color: muted, fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: _obscured ? 'Show balance' : 'Hide balance',
                  onPressed: () => setState(() => _obscured = !_obscured),
                  icon: Icon(
                    _obscured ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                    color: muted,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(begin: const Offset(0, .15), end: Offset.zero).animate(animation),
                  child: child,
                ),
              ),
              child: Align(
                key: ValueKey(_obscured),
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _obscured ? 'KSh  ••••••' : formatKsh(widget.amount),
                    maxLines: 1,
                    style: const TextStyle(color: ink, fontSize: 38, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -1.3),
                  ),
                ),
              ),
            ),
          ),
          Container(
            color: brandTint,
            padding: const EdgeInsets.fromLTRB(20, 11, 14, 11),
            child: Row(
              children: [
                const Expanded(
                  child: Text('Open your credit book', style: TextStyle(color: brandDark, fontSize: 13, fontWeight: FontWeight.w700)),
                ),
                Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(color: brandDark, shape: BoxShape.circle),
                  child: const Icon(Icons.arrow_forward_rounded, color: accentLime, size: 17),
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
    width: 210,
    height: 210,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: .06), width: 26),
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: accentLime.withValues(alpha: .16), width: 2),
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
  Widget build(BuildContext context) => _TapSurface(
    color: color,
    radius: 22,
    shadow: false,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .75),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(height: 14),
          Text(value, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: ink, letterSpacing: -.6)),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w600)),
        ],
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
    final foreground = warning ? const Color(0xFFC46A42) : brandGreen;
    return _TapSurface(
      color: warning ? const Color(0xFFFFF3EC) : Colors.white,
      shadow: !warning,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: foreground.withValues(alpha: .11),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Icon(icon, color: foreground, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                  const SizedBox(height: 2),
                  Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: muted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(value, style: TextStyle(fontSize: 12.5, color: foreground, fontWeight: FontWeight.w800)),
            const SizedBox(width: 2),
            Icon(Icons.chevron_right_rounded, color: foreground, size: 20),
          ],
        ),
      ),
    );
  }
}

void _open(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
