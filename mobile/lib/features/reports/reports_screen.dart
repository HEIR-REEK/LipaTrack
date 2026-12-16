import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/ui.dart';
import '../debts/debt_detail_screen.dart';
import 'reports_repository.dart';

class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Reports'),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Sales'),
              Tab(text: 'Money owed'),
              Tab(text: 'Stock'),
              Tab(text: 'Items lent'),
              Tab(text: 'Payments'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _SalesTab(),
            _DebtsTab(),
            _InventoryTab(),
            _BorrowingsTab(),
            _RepaymentsTab(),
          ],
        ),
      ),
    );
  }
}

class _RangeBar extends StatelessWidget {
  const _RangeBar({
    required this.start,
    required this.end,
    required this.onChanged,
  });

  final DateTime start;
  final DateTime end;
  final void Function(DateTime start, DateTime end) onChanged;

  Future<void> _pick(BuildContext context) async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialDateRange: DateTimeRange(start: start, end: end),
      helpText: 'Select report dates',
    );
    if (picked != null) onChanged(picked.start, picked.end);
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _pick(context),
        child: Row(
          children: [
            const Icon(Icons.date_range_outlined, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${formatDay(apiDate(start))} – ${formatDay(apiDate(end))}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            const Icon(Icons.chevron_right, size: 20),
          ],
        ),
      ),
    );
  }
}

class _SalesTab extends ConsumerStatefulWidget {
  const _SalesTab();

  @override
  ConsumerState<_SalesTab> createState() => _SalesTabState();
}

class _SalesTabState extends ConsumerState<_SalesTab> {
  String _period = 'daily';
  late DateTime _start;
  late DateTime _end;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _start = now.subtract(const Duration(days: 29));
    _end = now;
  }

  SalesReportQuery get _query =>
      (period: _period, start: apiDate(_start), end: apiDate(_end));

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(salesReportProvider(_query));
    return AsyncView(
      value: async,
      onRetry: () => ref.invalidate(salesReportProvider(_query)),
      builder: (report) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'daily', label: Text('Daily')),
              ButtonSegment(value: 'weekly', label: Text('Weekly')),
              ButtonSegment(value: 'monthly', label: Text('Monthly')),
            ],
            selected: {_period},
            onSelectionChanged: (value) =>
                setState(() => _period = value.first),
          ),
          const SizedBox(height: 10),
          _RangeBar(
            start: _start,
            end: _end,
            onChanged: (start, end) => setState(() {
              _start = start;
              _end = end;
            }),
          ),
          const SizedBox(height: 14),
          _TotalsCard(
            rows: [
              ('Sales', '${report.totals.count}'),
              ('Total', formatKsh(report.totals.total)),
              ('Cash', formatKsh(report.totals.cash)),
              ('Pay-later sales', formatKsh(report.totals.credit)),
              ('Discounts', formatKsh(report.totals.discount)),
            ],
          ),
          const SizedBox(height: 16),
          const SectionTitle('Breakdown'),
          const SizedBox(height: 8),
          if (report.buckets.isEmpty)
            const SectionCard(
              child: Text(
                'No sales in this period.',
                style: TextStyle(color: Color(0xFF637184)),
              ),
            )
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
                  for (var i = 0; i < report.buckets.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      title: Text(
                        report.buckets[i].period,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${report.buckets[i].count} sales · cash '
                        '${formatKsh(report.buckets[i].cash)} · pay later '
                        '${formatKsh(report.buckets[i].credit)}',
                      ),
                      trailing: Text(
                        formatKsh(report.buckets[i].total),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DebtsTab extends ConsumerStatefulWidget {
  const _DebtsTab();

  @override
  ConsumerState<_DebtsTab> createState() => _DebtsTabState();
}

class _DebtsTabState extends ConsumerState<_DebtsTab> {
  DebtFilterReport _filter = DebtFilterReport.all;
  bool _overdueOnly = false;

  DebtsReportQuery get _query =>
      (status: _filter.status, overdueOnly: _overdueOnly);

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(debtsReportProvider(_query));
    return AsyncView(
      value: async,
      onRetry: () => ref.invalidate(debtsReportProvider(_query)),
      builder: (report) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final filter in DebtFilterReport.values)
                ChoiceChip(
                  label: Text(filter.label),
                  selected: _filter == filter,
                  onSelected: (_) => setState(() => _filter = filter),
                ),
              FilterChip(
                label: const Text('Overdue only'),
                selected: _overdueOnly,
                onSelected: (value) => setState(() => _overdueOnly = value),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _TotalsCard(
            rows: [
              ('Money records', '${report.count}'),
              ('Originally owed', formatKsh(report.originalAmount)),
              ('Payments received', formatKsh(report.amountPaid)),
              ('Still owed', formatKsh(report.outstanding)),
              (
                'Overdue',
                '${report.overdueCount} · ${formatKsh(report.overdueAmount)}'
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final status in const ['UNPAID', 'PARTIALLY_PAID', 'PAID'])
                if (report.byStatus[status] != null)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _MiniStat(
                        label: labelForDebt(status),
                        value: '${report.byStatus[status]!.count}',
                        detail: formatKsh(
                          report.byStatus[status]!.outstanding,
                        ),
                      ),
                    ),
                  ),
            ],
          ),
          const SizedBox(height: 16),
          const SectionTitle('Money owed'),
          const SizedBox(height: 8),
          if (report.debts.isEmpty)
            const SectionCard(
              child: Text(
                'No debts match these filters.',
                style: TextStyle(color: Color(0xFF637184)),
              ),
            )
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
                  for (var i = 0; i < report.debts.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => DebtDetailScreen(
                            debtId: report.debts[i].id,
                          ),
                        ),
                      ),
                      title: Text(
                        report.debts[i].customerName,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${report.debts[i].ageDays} days old · '
                        'paid ${formatKsh(report.debts[i].amountPaid)}',
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            formatKsh(report.debts[i].balance),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          StatusPill(
                            labelForDebt(report.debts[i].status),
                            tone: toneForDebt(report.debts[i].status),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

enum DebtFilterReport { all, unpaid, partial }

extension on DebtFilterReport {
  String? get status => switch (this) {
        DebtFilterReport.all => null,
        DebtFilterReport.unpaid => 'UNPAID',
        DebtFilterReport.partial => 'PARTIALLY_PAID',
      };

  String get label => switch (this) {
        DebtFilterReport.all => 'All',
        DebtFilterReport.unpaid => 'Unpaid',
        DebtFilterReport.partial => 'Partly paid',
      };
}

class _InventoryTab extends ConsumerStatefulWidget {
  const _InventoryTab();

  @override
  ConsumerState<_InventoryTab> createState() => _InventoryTabState();
}

class _InventoryTabState extends ConsumerState<_InventoryTab> {
  bool _lowOnly = false;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(inventoryReportProvider(_lowOnly));
    return AsyncView(
      value: async,
      onRetry: () => ref.invalidate(inventoryReportProvider(_lowOnly)),
      builder: (report) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          FilterChip(
            label: Text('Low stock only (${report.lowStockCount})'),
            selected: _lowOnly,
            onSelected: (value) => setState(() => _lowOnly = value),
          ),
          const SizedBox(height: 14),
          _TotalsCard(
            rows: [
              ('Products', '${report.productCount}'),
              ('Low stock', '${report.lowStockCount}'),
              ('Stock at cost', formatKsh(report.costValue)),
              ('Stock at retail', formatKsh(report.retailValue)),
            ],
          ),
          const SizedBox(height: 16),
          const SectionTitle('Stock balances'),
          const SizedBox(height: 8),
          if (report.products.isEmpty)
            const SectionCard(
              child: Text(
                'No products match this filter.',
                style: TextStyle(color: Color(0xFF637184)),
              ),
            )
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
                  for (var i = 0; i < report.products.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      title: Text(
                        report.products[i].name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${report.products[i].category} · retail value '
                        '${formatKsh(report.products[i].retailValue)}',
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${formatQuantity(report.products[i].quantity)} '
                            '${report.products[i].unit}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (report.products[i].low)
                            const StatusPill('Low', tone: PillTone.red),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _BorrowingsTab extends ConsumerWidget {
  const _BorrowingsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(borrowingsReportProvider);
    return AsyncView(
      value: async,
      onRetry: () => ref.invalidate(borrowingsReportProvider),
      builder: (report) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          _TotalsCard(
            rows: [
              ('Active loans', '${report.activeLoans}'),
              ('Overdue loans', '${report.overdueLoans}'),
              (
                'Quantity still out',
                formatQuantity(report.totalOutstandingUnits.toString()),
              ),
              (
                'Overdue quantity',
                formatQuantity(report.overdueUnits.toString()),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const SectionTitle('Unreturned items'),
          const SizedBox(height: 8),
          if (report.borrowings.isEmpty)
            const SectionCard(
              child: Text(
                'Everything has been returned.',
                style: TextStyle(color: Color(0xFF637184)),
              ),
            )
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
                  for (var i = 0; i < report.borrowings.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      title: Text(
                        '${report.borrowings[i].itemName} · '
                        '${report.borrowings[i].customerName}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${formatQuantity(report.borrowings[i].outstanding.toString())} of '
                        '${formatQuantity(report.borrowings[i].quantity.toString())} '
                        '${report.borrowings[i].unit} out · due '
                        '${formatDay(report.borrowings[i].dueDate)}'
                        '${report.borrowings[i].overdue ? ' · ${report.borrowings[i].daysOverdue} days overdue' : ''}',
                      ),
                      trailing: StatusPill(
                        report.borrowings[i].overdue ? 'Overdue' : 'Out',
                        tone: report.borrowings[i].overdue
                            ? PillTone.red
                            : PillTone.blue,
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _RepaymentsTab extends ConsumerStatefulWidget {
  const _RepaymentsTab();

  @override
  ConsumerState<_RepaymentsTab> createState() => _RepaymentsTabState();
}

class _RepaymentsTabState extends ConsumerState<_RepaymentsTab> {
  late DateTime _start;
  late DateTime _end;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _start = now.subtract(const Duration(days: 29));
    _end = now;
  }

  RepaymentsReportQuery get _query =>
      (start: apiDate(_start), end: apiDate(_end));

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(repaymentsReportProvider(_query));
    return AsyncView(
      value: async,
      onRetry: () => ref.invalidate(repaymentsReportProvider(_query)),
      builder: (report) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          _RangeBar(
            start: _start,
            end: _end,
            onChanged: (start, end) => setState(() {
              _start = start;
              _end = end;
            }),
          ),
          const SizedBox(height: 14),
          _TotalsCard(
            rows: [
              ('Payments received', '${report.count}'),
              ('Total', formatKsh(report.total)),
              ('Cash', formatKsh(report.cash)),
              ('M-Pesa', formatKsh(report.mpesa)),
            ],
          ),
          const SizedBox(height: 16),
          const SectionTitle('Payment history'),
          const SizedBox(height: 8),
          if (report.repayments.isEmpty)
            const SectionCard(
              child: Text(
                'No repayments in this period.',
                style: TextStyle(color: Color(0xFF637184)),
              ),
            )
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
                  for (var i = 0; i < report.repayments.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      title: Text(
                        report.repayments[i].customerName,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${report.repayments[i].method} · '
                        '${report.repayments[i].verification == 'PROVIDER_VERIFIED' ? 'Provider verified' : 'Manual'}'
                        '${report.repayments[i].reference != null ? ' · ${report.repayments[i].reference}' : ''}',
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            formatKsh(report.repayments[i].amount),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            formatDate(report.repayments[i].createdAt),
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF637184),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({required this.rows});

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      child: Column(
        children: [
          for (final row in rows) KeyValueRow(row.$1, row.$2),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.detail,
  });

  final String label;
  final String value;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          Text(
            detail,
            style: const TextStyle(fontSize: 10, color: Color(0xFF637184)),
          ),
        ],
      ),
    );
  }
}
