import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/ui.dart';
import 'inventory_models.dart';

class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({this.product, super.key});

  final Product? product;

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _category;
  late final TextEditingController _code;
  late final TextEditingController _description;
  late final TextEditingController _price;
  late final TextEditingController _cost;
  late final TextEditingController _threshold;
  late final TextEditingController _quantity;
  String? _unit;
  bool _busy = false;

  bool get _editing => widget.product != null;

  @override
  void initState() {
    super.initState();
    final product = widget.product;
    _name = TextEditingController(text: product?.name ?? '');
    _category = TextEditingController(text: product?.category ?? '');
    _code = TextEditingController(text: product?.code ?? '');
    _description = TextEditingController(text: product?.description ?? '');
    _price = TextEditingController(text: product?.price ?? '');
    _cost = TextEditingController(text: product?.cost ?? '0');
    _threshold = TextEditingController(text: product?.threshold ?? '0');
    _quantity = TextEditingController(text: '0');
    _unit = product?.unit;
  }

  @override
  void dispose() {
    _name.dispose();
    _category.dispose();
    _code.dispose();
    _description.dispose();
    _price.dispose();
    _cost.dispose();
    _threshold.dispose();
    _quantity.dispose();
    super.dispose();
  }

  String? _validateMoney(String? value, {bool positive = false}) {
    final parsed = tryParseDecimal(value);
    if (parsed == null) return 'Enter a valid amount';
    if (parsed < Decimal.zero) return 'Cannot be negative';
    if (positive && parsed <= Decimal.zero) return 'Must be more than zero';
    if (!parsed.isInteger && parsed.scale > 2) {
      return 'Use at most 2 decimal places';
    }
    return null;
  }

  String? _validateQuantity(String? value, UnitOption? unit) {
    final parsed = tryParseDecimal(value);
    if (parsed == null) return 'Enter a valid quantity';
    if (parsed < Decimal.zero) return 'Cannot be negative';
    if (unit != null && !unit.decimals && !parsed.isInteger) {
      return 'Use whole numbers for ${unit.name}';
    }
    return null;
  }

  Future<void> _save(InventoryData data) async {
    if (!_formKey.currentState!.validate()) return;
    final unit = data.unitNamed(_unit ?? '');
    if (!_editing && unit == null) {
      showMessageSnack(context, 'Choose a unit');
      return;
    }
    setState(() => _busy = true);
    try {
      if (_editing) {
        await updateProduct(
          ref,
          id: widget.product!.id,
          name: _name.text.trim(),
          category: _category.text.trim(),
          code: _code.text.trim().isEmpty ? null : _code.text.trim(),
          description: _description.text.trim(),
          price: _price.text.trim(),
          cost: _cost.text.trim(),
          threshold: _threshold.text.trim(),
        );
      } else {
        await createProduct(
          ref,
          name: _name.text.trim(),
          category: _category.text.trim(),
          code: _code.text.trim().isEmpty ? null : _code.text.trim(),
          description: _description.text.trim(),
          price: _price.text.trim(),
          cost: _cost.text.trim(),
          threshold: _threshold.text.trim(),
          unit: unit!.name,
          quantity: _quantity.text.trim().isEmpty ? '0' : _quantity.text.trim(),
        );
      }
      if (!mounted) return;
      ref.invalidate(inventoryProvider);
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) showErrorSnack(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addCustomUnit(InventoryData data) async {
    final bases =
        data.units.where((unit) => unit.base == unit.name).toList();
    final name = TextEditingController();
    final factor = TextEditingController();
    String base = bases.isEmpty ? '' : bases.first.name;
    bool decimals = false;
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('New unit'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(
                    labelText: 'Unit name',
                    hintText: 'e.g. sack',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: base.isEmpty ? null : base,
                  decoration: const InputDecoration(labelText: 'Base unit'),
                  items: [
                    for (final unit in bases)
                      DropdownMenuItem(
                        value: unit.name,
                        child: Text(unit.name),
                      ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => base = value ?? ''),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: factor,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [DecimalTextInputFormatter(decimalPlaces: 6)],
                  decoration: const InputDecoration(
                    labelText: 'How many base units is 1 of this unit?',
                    helperText: 'Example: 1 sack = 50 kg → 50',
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: decimals,
                  onChanged: (value) =>
                      setDialogState(() => decimals = value),
                  title: const Text('Allow decimal quantities'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Add unit'),
            ),
          ],
        ),
      ),
    );
    if (created == true) {
      try {
        await createCustomUnit(
          ref,
          name: name.text.trim(),
          base: base,
          factor: factor.text.trim(),
          decimals: decimals,
        );
        if (!mounted) return;
        ref.invalidate(inventoryProvider);
        setState(() => _unit = name.text.trim());
        showMessageSnack(context, 'Unit added');
      } catch (error) {
        if (mounted) showErrorSnack(context, error);
      }
    }
    name.dispose();
    factor.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(inventoryProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit product' : 'New product'),
      ),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(inventoryProvider),
        builder: (data) {
          final units = data.units;
          final selected =
              data.unitNamed(_unit ?? '') ??
              (units.isEmpty ? null : units.first);
          return Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionTitle('Product details'),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _name,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Product name',
                        ),
                        validator: (value) =>
                            (value ?? '').trim().isEmpty
                                ? 'Enter a product name'
                                : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _category,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Category',
                          helperText: 'e.g. Groceries, Hardware',
                        ),
                        validator: (value) =>
                            (value ?? '').trim().isEmpty
                                ? 'Enter a category'
                                : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _code,
                        decoration: const InputDecoration(
                          labelText: 'Code or barcode (optional)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _description,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Description (optional)',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionTitle('Pricing'),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _price,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          DecimalTextInputFormatter(decimalPlaces: 2),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Selling price (KSh)',
                          prefixText: 'KSh ',
                        ),
                        validator: (value) =>
                            _validateMoney(value, positive: true),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _cost,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          DecimalTextInputFormatter(decimalPlaces: 2),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Purchase price (KSh)',
                          prefixText: 'KSh ',
                        ),
                        validator: _validateMoney,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Price changes are recorded in price history.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF637184),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionTitle('Stock and units'),
                      const SizedBox(height: 12),
                      if (_editing)
                        TextFormField(
                          initialValue: selected?.name ?? widget.product!.unit,
                          enabled: false,
                          decoration: const InputDecoration(
                            labelText: 'Selling unit',
                            helperText:
                                'The unit cannot change after a product is created',
                          ),
                        )
                      else ...[
                        DropdownButtonFormField<String>(
                          initialValue: selected?.name,
                          decoration: const InputDecoration(
                            labelText: 'Selling unit',
                          ),
                          items: [
                            for (final unit in units)
                              DropdownMenuItem(
                                value: unit.name,
                                child: Text(
                                  unit.decimals
                                      ? '${unit.name} (decimals allowed)'
                                      : unit.name,
                                ),
                              ),
                          ],
                          onChanged: (value) =>
                              setState(() => _unit = value),
                        ),
                        const SizedBox(height: 4),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () => _addCustomUnit(data),
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Custom unit'),
                          ),
                        ),
                        const SizedBox(height: 4),
                        TextFormField(
                          controller: _quantity,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            DecimalTextInputFormatter(decimalPlaces: 6),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Opening stock (optional)',
                          ),
                          validator: (value) =>
                              _validateQuantity(value ?? '0', selected),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _threshold,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          DecimalTextInputFormatter(decimalPlaces: 6),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Low-stock threshold',
                          helperText:
                              'Highlight this product at or below this quantity',
                        ),
                        validator: (value) =>
                            _validateQuantity(value ?? '0', selected),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: _busy ? null : () => _save(data),
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        )
                      : Text(_editing ? 'Save changes' : 'Add product'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
