import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/formatting.dart';
import '../../core/ui.dart';
import '../../theme.dart';
import 'debt.dart';
import 'debt_detail_screen.dart';
import 'lend_money_screen.dart';

class DebtsScreen extends ConsumerStatefulWidget {
  const DebtsScreen(
      {this.initialFilter = DebtFilter.owing,
      this.paymentMode = false,
      super.key});

  final DebtFilter initialFilter;
  final bool paymentMode;

  @override
  ConsumerState<DebtsScreen> createState() => _DebtsScreenState();
}

class _DebtsScreenState extends ConsumerState<DebtsScreen> {
  late DebtFilter _filter = widget.initialFilter;
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _lend() => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const LendMoneyScreen()));

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(debtsProvider(_filter));
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.paymentMode ? 'Record a payment' : 'Money owed')),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(debtsProvider(_filter)),
        builder: (debts) {
          final needle = _query.trim().toLowerCase();
          final filtered = debts
              .where((debt) => debt.customerName.toLowerCase().contains(needle))
              .toList();
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(debtsProvider(_filter));
              await ref.read(debtsProvider(_filter).future);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                if (widget.paymentMode) ...[
                  const SectionTitle('Who paid you?'),
                  const SizedBox(height: 8),
                ],
                SearchField(
                  controller: _search,
                  hint: 'Search by name',
                  onChanged: (value) => setState(() => _query = value),
                ),
                const SizedBox(height: 10),
                if (!widget.paymentMode)
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final filter in const [
                        DebtFilter.owing,
                        DebtFilter.overdue,
                        DebtFilter.paid,
                        DebtFilter.all
                      ])
                        ChoiceChip(
                          label: Text(filter.label),
                          selected: _filter == filter,
                          onSelected: (_) => setState(() => _filter = filter),
                        ),
                    ],
                  ),
                const SizedBox(height: 14),
                if (filtered.isEmpty)
                  EmptyState(
                    icon: Icons.payments_outlined,
                    title: needle.isNotEmpty
                        ? 'No matching names'
                        : switch (_filter) {
                            DebtFilter.overdue => 'No overdue payments',
                            DebtFilter.paid => 'No fully paid records',
                            _ => 'No money owed here',
                          },
                    message: needle.isNotEmpty
                        ? 'Try another name.'
                        : 'Money lent and sales to be paid later appear here.',
                    action: !widget.paymentMode &&
                            needle.isEmpty &&
                            _filter == DebtFilter.owing
                        ? FilledButton.tonal(
                            onPressed: _lend, child: const Text('Lend money'))
                        : null,
                  )
                else
                  for (final debt in filtered)
                    Card(
                      elevation: 2,
                      shadowColor: const Color(0x260D3B2D),
                      surfaceTintColor: Colors.transparent,
                      clipBehavior: Clip.antiAlias,
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) =>
                                    DebtDetailScreen(debtId: debt.id))),
                        leading: Icon(
                            debt.isMoneyLent
                                ? Icons.payments_outlined
                                : Icons.shopping_basket_outlined,
                            color: brandGreen),
                        title: Text(debt.customerName),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                debt.isPaid
                                    ? 'Paid in full'
                                    : '${formatKsh(debt.balance)} still owed',
                                style: const TextStyle(
                                    fontSize: 16,
                                    color: ink,
                                    fontWeight: FontWeight.w700)),
                            Text([
                              debt.isMoneyLent
                                  ? 'Money lent'
                                  : 'Pay-later sale',
                              if (debt.dueDate != null && !debt.isPaid)
                                'Due ${formatDay(debt.dueDate)}',
                            ].join(' · ')),
                          ],
                        ),
                        trailing: const Icon(Icons.chevron_right),
                      ),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }
}
