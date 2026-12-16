import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/ui.dart';
import 'inventory_models.dart';
import 'product_form_screen.dart';

/// Searchable product picker. Pops with the chosen [Product].
class ProductPickerScreen extends ConsumerStatefulWidget {
  const ProductPickerScreen({
    required this.title,
    this.hint = 'Search products',
    this.allowCreate = false,
    super.key,
  });

  final String title;
  final String hint;
  final bool allowCreate;

  @override
  ConsumerState<ProductPickerScreen> createState() =>
      _ProductPickerScreenState();
}

class _ProductPickerScreenState extends ConsumerState<ProductPickerScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(inventoryProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (widget.allowCreate)
            IconButton(
              tooltip: 'New product',
              onPressed: () async {
                final saved = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => const ProductFormScreen(),
                  ),
                );
                if (saved == true) ref.invalidate(inventoryProvider);
              },
              icon: const Icon(Icons.add),
            ),
        ],
      ),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(inventoryProvider),
        builder: (data) {
          final needle = _query.trim().toLowerCase();
          final filtered = data.products
              .where(
                (product) =>
                    needle.isEmpty ||
                    product.name.toLowerCase().contains(needle) ||
                    product.category.toLowerCase().contains(needle),
              )
              .toList();
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: SearchField(
                  controller: _search,
                  hint: widget.hint,
                  onChanged: (value) => setState(() => _query = value),
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? const EmptyState(
                        icon: Icons.inventory_2_outlined,
                        title: 'No products found',
                        message: 'Add a product first or try another search.',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final product = filtered[index];
                          return Card(
                            elevation: 2,
                            shadowColor: const Color(0x260D3B2D),
                            surfaceTintColor: Colors.transparent,
                            margin: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: ListTile(
                              onTap: () =>
                                  Navigator.of(context).pop(product),
                              title: Text(
                                product.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '${product.category} · ${formatKsh(product.price)} '
                                'per ${product.unit}',
                              ),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    formatQuantity(product.quantity),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    product.unit,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF637184),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
