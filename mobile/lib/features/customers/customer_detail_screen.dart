import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/ui.dart';
import '../debts/debt.dart';
import '../debts/debt_detail_screen.dart';
import '../debts/lend_money_screen.dart';
import '../lending/borrow_item_screen.dart';
import '../lending/borrowing_detail_sheet.dart';
import '../lending/lending_models.dart';
import '../sales/receipt_screen.dart';
import '../sales/sale.dart';
import '../sales/sale_tile.dart';
import 'customer.dart';
import 'customer_form_screen.dart';

class CustomerDetailScreen extends ConsumerWidget {
  const CustomerDetailScreen({
    required this.customerId,
    this.initialName,
    super.key,
  });

  final String customerId;
  final String? initialName;

  void _refresh(WidgetRef ref) {
    ref.invalidate(customerProvider(customerId));
    ref.invalidate(customerSalesProvider(customerId));
    ref.invalidate(customerDebtsProvider(customerId));
    ref.invalidate(customerBorrowingsProvider(customerId));
    ref.invalidate(customerProfileProvider(customerId));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(customerProfileProvider(customerId));
    return Scaffold(
      appBar: AppBar(
        title:
            Text(async.valueOrNull?.customer.name ?? initialName ?? 'Customer'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => _refresh(ref),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: AsyncView(
        value: async,
        onRetry: () => _refresh(ref),
        builder: (profile) => RefreshIndicator(
          onRefresh: () async {
            _refresh(ref);
            await ref.read(customerProfileProvider(customerId).future);
          },
          child: _ProfileBody(
            profile: profile,
            onEdit: () => Navigator.of(context).push(
              MaterialPageRoute(
                  builder: (_) =>
                      CustomerFormScreen(customer: profile.customer)),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileBody extends StatelessWidget {
  const _ProfileBody({required this.profile, required this.onEdit});

  final CustomerProfile profile;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final customer = profile.customer;
    final openDebts =
        profile.debts.where((debt) => !debt.isPaid).toList(growable: false);
    final outstanding = profile.debts.fold<Decimal>(
      Decimal.zero,
      (sum, debt) => sum + (Decimal.tryParse(debt.balance) ?? Decimal.zero),
    );
    final activeBorrowings =
        profile.borrowings.where((loan) => loan.outstanding > 0).toList();
    final salesTotal = profile.sales.fold<Decimal>(
      Decimal.zero,
      (sum, sale) => sum + (Decimal.tryParse(sale.total) ?? Decimal.zero),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        SectionCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: const Color(0xFFDEF7ED),
                    foregroundColor: const Color(0xFF00684E),
                    child: Text(
                      customer.initials,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          customer.name,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          [
                            if (customer.phone.isNotEmpty) customer.phone,
                            if (customer.location.isNotEmpty) customer.location,
                            if (customer.phone.isEmpty &&
                                customer.location.isEmpty)
                              'No contact details',
                          ].join(' · '),
                          style: const TextStyle(color: Color(0xFF637184)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit customer',
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) =>
                                BorrowItemScreen(customer: customer))),
                    icon: const Icon(Icons.inventory_2_outlined),
                    label: const Text('Lend an item'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) =>
                                LendMoneyScreen(customer: customer))),
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('Lend money'),
                  ),
                ],
              ),
              if (customer.notes.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F7F5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    customer.notes,
                    style: const TextStyle(height: 1.4),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _MiniStat(
                      label: 'Still owes you',
                      value: formatKsh(outstanding.toString()),
                      warn: outstanding > Decimal.zero,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _MiniStat(
                      label: 'Sales',
                      value: formatKsh(salesTotal.toString()),
                      detail: '${profile.sales.length} recorded',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SectionTitle(
          'Money owed',
          trailing: openDebts.isEmpty
              ? null
              : StatusPill('${openDebts.length} open', tone: PillTone.amber),
        ),
        const SizedBox(height: 8),
        if (profile.debts.isEmpty)
          const _QuietNote('No money owed records for this customer.')
        else
          Card(
            elevation: 2,
            shadowColor: const Color(0x260D3B2D),
            surfaceTintColor: Colors.transparent,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                for (var i = 0; i < profile.debts.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            DebtDetailScreen(debtId: profile.debts[i].id),
                      ),
                    ),
                    title: Text(
                      '${profile.debts[i].isMoneyLent ? 'Money lent' : 'Pay-later sale'} · ${formatKsh(profile.debts[i].originalAmount)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(formatDate(profile.debts[i].createdAt)),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          formatKsh(profile.debts[i].balance),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 3),
                        StatusPill(
                          labelForDebt(profile.debts[i].status),
                          tone: toneForDebt(profile.debts[i].status),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 20),
        SectionTitle(
          'Items lent',
          trailing: activeBorrowings.isEmpty
              ? null
              : StatusPill('${activeBorrowings.length} out',
                  tone: PillTone.blue),
        ),
        const SizedBox(height: 8),
        if (profile.borrowings.isEmpty)
          const _QuietNote('No borrowed items recorded for this customer.')
        else
          Card(
            elevation: 2,
            shadowColor: const Color(0x260D3B2D),
            surfaceTintColor: Colors.transparent,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                for (var i = 0; i < profile.borrowings.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    onTap: () => showBorrowingDetails(
                      context,
                      borrowing: profile.borrowings[i],
                    ),
                    title: Text(
                      profile.borrowings[i].item,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${formatQuantity(profile.borrowings[i].outstanding.toString())} of '
                      '${formatQuantity(profile.borrowings[i].quantity.toString())} '
                      '${profile.borrowings[i].unit} out · due '
                      '${formatDay(profile.borrowings[i].dueDate)}',
                    ),
                    trailing: StatusPill(
                      labelForBorrowing(profile.borrowings[i].status),
                      tone: toneForBorrowing(profile.borrowings[i].status),
                    ),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 20),
        SectionTitle('Sales history'),
        const SizedBox(height: 8),
        if (profile.sales.isEmpty)
          const _QuietNote('No sales recorded for this customer.')
        else
          Card(
            elevation: 2,
            shadowColor: const Color(0x260D3B2D),
            surfaceTintColor: Colors.transparent,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                for (var i = 0; i < profile.sales.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  SaleTile(
                    sale: profile.sales[i],
                    showCustomer: false,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            ReceiptScreen(saleId: profile.sales[i].id),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    this.detail,
    this.warn = false,
  });

  final String label;
  final String value;
  final String? detail;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: warn ? const Color(0xFFFFF3F1) : const Color(0xFFF3F7F5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: warn ? const Color(0xFFA33228) : null,
              ),
            ),
          ),
          if (detail != null) ...[
            const SizedBox(height: 2),
            Text(
              detail!,
              style: const TextStyle(fontSize: 11, color: Color(0xFF637184)),
            ),
          ],
        ],
      ),
    );
  }
}

class _QuietNote extends StatelessWidget {
  const _QuietNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: Text(
        text,
        style: const TextStyle(color: Color(0xFF637184)),
      ),
    );
  }
}
