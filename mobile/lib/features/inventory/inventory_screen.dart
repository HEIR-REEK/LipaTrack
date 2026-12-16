import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/ui.dart';
import '../sales/checkout_screen.dart';
import 'inventory_models.dart';
import 'product_form_screen.dart';

class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({
    required this.accountRole,
    this.openLowStock = false,
    super.key,
  });

  final String accountRole;
  final bool openLowStock; // Retained for older notification links; there is no stock filter.

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen> {
  final _search = TextEditingController();
  String _query = '';

  bool get _canWrite =>
      widget.accountRole == 'Owner' ||
      widget.accountRole == 'Manager' ||
      widget.accountRole == 'Storekeeper';

  bool get _canSell =>
      widget.accountRole == 'Owner' ||
      widget.accountRole == 'Manager' ||
      widget.accountRole == 'Cashier';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _add(InventoryData data) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const ProductFormScreen()),
    );
    if (saved == true) ref.invalidate(inventoryProvider);
  }

  void _open(Product product) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) => _ProductActions(
        product: product,
        canWrite: _canWrite,
        canSell: _canSell,
        onEdit: () async {
          Navigator.of(context).pop();
          final saved = await Navigator.of(this.context).push<bool>(
            MaterialPageRoute(
              builder: (_) => ProductFormScreen(product: product),
            ),
          );
          if (saved == true) ref.invalidate(inventoryProvider);
        },
        onSell: () {
          Navigator.of(context).pop();
          Navigator.of(this.context).push(
            MaterialPageRoute(
              builder: (_) => CheckoutScreen(
                saleType: 'CASH',
                initialProduct: product,
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(inventoryProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Products'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => ref.invalidate(inventoryProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: _canWrite
          ? FloatingActionButton.extended(
              onPressed: () async {
                final data = ref.read(inventoryProvider).valueOrNull;
                if (data == null) return;
                await _add(data);
              },
              icon: const Icon(Icons.add),
              label: const Text('Add product'),
            )
          : null,
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(inventoryProvider),
        builder: (data) {
          final needle = _query.trim().toLowerCase();
          final filtered = data.products.where((product) {
            if (needle.isEmpty) return true;
            return product.name.toLowerCase().contains(needle) ||
                product.category.toLowerCase().contains(needle) ||
                (product.code ?? '').toLowerCase().contains(needle);
          }).toList();
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(inventoryProvider);
              await ref.read(inventoryProvider.future);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
              children: [
                _InventoryStat(label: 'Products', value: '${data.products.length}'),
                const SizedBox(height: 14),
                SearchField(
                  controller: _search,
                  hint: 'Search product, category or code',
                  onChanged: (value) => setState(() => _query = value),
                ),
                const SizedBox(height: 14),
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 48),
                    child: EmptyState(
                      icon: Icons.inventory_2_outlined,
                      title: data.products.isEmpty
                          ? 'No products yet'
                          : 'No matching products',
                      message: data.products.isEmpty
                          ? _canWrite
                              ? 'Add your first product with its selling measurement and price.'
                              : 'Ask an owner, manager or storekeeper to add products.'
                          : 'Try another product name, category or code.',
                      action: data.products.isEmpty && _canWrite
                          ? FilledButton.tonal(
                              onPressed: () => _add(data),
                              child: const Text('Add product'),
                            )
                          : null,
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
                        for (var i = 0; i < filtered.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          _ProductRow(
                            product: filtered[i],
                            onTap: () => _open(filtered[i]),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 14),
                const Text(
                  'Selling prices are stored on this device by measurement.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF637184)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({required this.product, required this.onTap});

  final Product product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(color: const Color(0xFFDEF7ED), borderRadius: BorderRadius.circular(12)),
        child: const Icon(Icons.inventory_2_outlined, size: 21, color: Color(0xFF00684E)),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              product.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      subtitle: Text(
        [
          if (product.category.isNotEmpty) product.category,
          if (product.code != null && product.code!.isNotEmpty) product.code!,
          '${formatKsh(product.price)} per ${product.unit}',
        ].join(' · '),
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
    );
  }
}

class _ProductActions extends StatelessWidget {
  const _ProductActions({
    required this.product,
    required this.canWrite,
    required this.canSell,
    required this.onEdit,
    required this.onSell,
  });

  final Product product;
  final bool canWrite;
  final bool canSell;
  final VoidCallback onEdit;
  final VoidCallback onSell;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              product.name,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              '${formatKsh(product.price)} per ${product.unit}',
              style: const TextStyle(color: Color(0xFF637184)),
            ),
            const SizedBox(height: 16),
            if (canSell)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.point_of_sale_outlined),
                title: const Text('Sell this product'),
                subtitle: const Text('Start a cash sale with this item'),
                onTap: onSell,
              ),
            if (canWrite) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Edit product'),
                subtitle: const Text('Name, selling price and measurement'),
                onTap: onEdit,
              ),
            ],
            if (!canWrite && !canSell)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Ask an owner, manager or storekeeper to update products.',
                  style: TextStyle(color: Color(0xFF637184)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _InventoryStat extends StatelessWidget {
  const _InventoryStat({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
