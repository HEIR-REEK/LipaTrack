import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/ui.dart';
import '../../theme.dart';
import 'borrow_item_screen.dart';
import 'borrowing_detail_sheet.dart';
import 'lending_item_form_screen.dart';
import 'lending_models.dart';
import 'return_item_screen.dart';

enum ItemLoanFilter { out, overdue, all }

class LendingScreen extends ConsumerStatefulWidget {
  const LendingScreen({
    required this.accountRole,
    this.initialTab = 1,
    this.initialFilter = ItemLoanFilter.all,
    this.returnMode = false,
    super.key,
  });

  final String accountRole;
  final int initialTab;
  final ItemLoanFilter initialFilter;
  final bool returnMode;

  @override
  ConsumerState<LendingScreen> createState() => _LendingScreenState();
}

class _LendingScreenState extends ConsumerState<LendingScreen> {
  bool get _canManage =>
      widget.accountRole == 'Owner' || widget.accountRole == 'Manager';

  void _refresh() {
    ref.invalidate(lendingItemsProvider);
    ref.invalidate(borrowingsProvider);
  }

  Future<void> _addItem() async {
    await Navigator.of(context).push<LendingItem>(
      MaterialPageRoute(builder: (_) => const LendingItemFormScreen()),
    );
  }

  Future<void> _editItem(LendingItem item) async {
    await Navigator.of(context).push<LendingItem>(
      MaterialPageRoute(
        builder: (_) => LendingItemFormScreen(item: item),
      ),
    );
  }

  Future<void> _borrow([LendingItem? item]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => BorrowItemScreen(item: item)),
    );
    if (mounted && saved == true) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.returnMode) {
      return Scaffold(
        appBar: AppBar(title: const Text('Record a return')),
        body: _BorrowingsTab(
            onBorrow: _borrow,
            initialFilter: ItemLoanFilter.out,
            returnMode: true),
      );
    }
    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab.clamp(0, 1),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Lending book'),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Catalogue'),
              Tab(text: 'Loans'),
            ],
          ),
        ),
        floatingActionButton: _canManage
            ? FloatingActionButton.extended(
                onPressed: _addItem,
                icon: const Icon(Icons.add),
                label: const Text('Add item'),
              )
            : FloatingActionButton.extended(
                onPressed: () => _borrow(),
                icon: const Icon(Icons.outbond_outlined),
                label: const Text('Lend an item'),
              ),
        body: TabBarView(
          children: [
            _ItemsTab(
              canManage: _canManage,
              onBorrow: _borrow,
              onEdit: _editItem,
              onAdd: _addItem,
            ),
            _BorrowingsTab(
                onBorrow: _borrow, initialFilter: widget.initialFilter),
          ],
        ),
      ),
    );
  }
}

class _ItemsTab extends ConsumerWidget {
  const _ItemsTab({
    required this.canManage,
    required this.onBorrow,
    required this.onEdit,
    required this.onAdd,
  });

  final bool canManage;
  final void Function(LendingItem item) onBorrow;
  final void Function(LendingItem item) onEdit;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(lendingItemsProvider);
    return AsyncView(
      value: async,
      onRetry: () => ref.invalidate(lendingItemsProvider),
      builder: (items) {
        if (items.isEmpty) {
          return EmptyState(
            icon: Icons.inventory_2_outlined,
            title: 'No lending items yet',
            message:
                'Add an item with its measurement and unit price. Set the amount each time you record a loan.',
            action: canManage
                ? FilledButton.tonal(
                    onPressed: onAdd,
                    child: const Text('Add lending item'),
                  )
                : null,
          );
        }
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(lendingItemsProvider);
            await ref.read(lendingItemsProvider.future);
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [brandDark, brandGreen],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(23),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(Icons.swap_horiz_rounded, color: accentLime, size: 25),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${items.length} saved ${items.length == 1 ? 'item' : 'items'}',
                            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 3),
                          const Text('Tap an item to record a loan',
                            style: TextStyle(color: Color(0xFFD1E7DC), fontSize: 12)),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_outward_rounded, color: accentLime, size: 20),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Card(
                elevation: 2,
                shadowColor: const Color(0x260D3B2D),
                surfaceTintColor: Colors.transparent,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: const BorderSide(color: cardBorder),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      ListTile(
                        onTap: () => onBorrow(items[i]),
                        leading: CircleAvatar(
                          backgroundColor: const Color(0xFFDEF7ED),
                          foregroundColor: const Color(0xFF00684E),
                          child: const Icon(Icons.inventory_2_rounded, size: 19),
                        ),
                        title: Text(
                          items[i].name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${items[i].unit} · ${formatKsh(items[i].unitPrice)} per ${items[i].unit}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.chevron_right_rounded, color: Color(0xFF637184)),
                            if (canManage)
                              PopupMenuButton<String>(
                                tooltip: 'Manage item',
                                onSelected: (value) {
                                  if (value == 'edit') onEdit(items[i]);
                                },
                                itemBuilder: (context) => const [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Edit item'),
                                  ),
                                ],
                              )
                            else
                              const Icon(Icons.chevron_right),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Items in good condition can be lent again after they come back.',
                style: TextStyle(fontSize: 12, color: Color(0xFF637184)),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BorrowingsTab extends ConsumerStatefulWidget {
  const _BorrowingsTab(
      {required this.onBorrow,
      required this.initialFilter,
      this.returnMode = false});

  final VoidCallback onBorrow;
  final ItemLoanFilter initialFilter;
  final bool returnMode;

  @override
  ConsumerState<_BorrowingsTab> createState() => _BorrowingsTabState();
}

class _BorrowingsTabState extends ConsumerState<_BorrowingsTab> {
  late ItemLoanFilter _filter = widget.initialFilter;

  void _open(Borrowing loan) {
    if (widget.returnMode) {
      Navigator.of(context).push<bool>(
          MaterialPageRoute(builder: (_) => ReturnItemScreen(borrowing: loan)));
    } else {
      showBorrowingDetails(context, borrowing: loan);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(borrowingsProvider);
    return AsyncView(
      value: async,
      onRetry: () => ref.invalidate(borrowingsProvider),
      builder: (loans) {
        final visible = switch (_filter) {
          ItemLoanFilter.out =>
            loans.where((loan) => loan.outstanding > 0).toList(),
          ItemLoanFilter.overdue =>
            loans.where((loan) => loan.isOverdue).toList(),
          ItemLoanFilter.all => loans,
        };
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(borrowingsProvider);
            await ref.read(borrowingsProvider.future);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
            children: [
              if (widget.returnMode)
                const SectionTitle('Which item came back?')
              else
                Wrap(
                  spacing: 8,
                  children: [
                    for (final entry in const {
                      ItemLoanFilter.out: 'Still out',
                      ItemLoanFilter.overdue: 'Overdue',
                      ItemLoanFilter.all: 'All',
                    }.entries)
                      ChoiceChip(
                        label: Text(entry.value),
                        selected: _filter == entry.key,
                        onSelected: (_) => setState(() => _filter = entry.key),
                      ),
                  ],
                ),
              const SizedBox(height: 14),
              if (visible.isEmpty)
                EmptyState(
                  icon: Icons.assignment_return_outlined,
                  title: _filter == ItemLoanFilter.overdue
                      ? 'No overdue items'
                      : 'No items to show',
                  message: _filter == ItemLoanFilter.overdue
                      ? 'No one is late bringing an item back.'
                      : 'Items you lend to customers will show here.',
                  action: widget.returnMode || loans.isNotEmpty
                      ? null
                      : FilledButton.tonal(
                          onPressed: widget.onBorrow,
                          child: const Text('Lend an item'),
                        ),
                )
              else
                Card(
                  elevation: 2,
                  shadowColor: const Color(0x260D3B2D),
                  surfaceTintColor: Colors.transparent,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  child: Column(
                    children: [
                      for (var i = 0; i < visible.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          onTap: () => _open(visible[i]),
                          leading: Icon(visible[i].isOverdue
                              ? Icons.warning_amber_outlined
                              : Icons.inventory_2_outlined),
                          title: Text(visible[i].item),
                          subtitle: Text([
                            visible[i].customer,
                            if (visible[i].isComplete)
                              'Returned'
                            else
                              '${formatQuantity(visible[i].outstanding.toString())} '
                                  '${visible[i].unit} still out',
                            if (visible[i].isOverdue)
                              'Overdue'
                            else if (!visible[i].isComplete)
                              visible[i].dueDate.isEmpty ? 'No return date' : 'Due ${formatDay(visible[i].dueDate)}',
                          ].join(' · ')),
                          trailing: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
