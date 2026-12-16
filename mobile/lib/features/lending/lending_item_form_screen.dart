import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/ui.dart';
import '../../theme.dart';
import 'lending_models.dart';

class LendingItemFormScreen extends ConsumerStatefulWidget {
  const LendingItemFormScreen({this.item, super.key});

  final LendingItem? item;

  @override
  ConsumerState<LendingItemFormScreen> createState() => _LendingItemFormScreenState();
}

class _LendingItemFormScreenState extends ConsumerState<LendingItemFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _unit;
  late final TextEditingController _unitPrice;
  bool _busy = false;

  bool get _editing => widget.item != null;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.item?.name ?? '');
    _unit = TextEditingController(text: widget.item?.unit ?? 'item');
    _unitPrice = TextEditingController(text: widget.item?.unitPrice ?? '0.00');
  }

  @override
  void dispose() {
    _name.dispose();
    _unit.dispose();
    _unitPrice.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || _formKey.currentState?.validate() != true) return;
    setState(() => _busy = true);
    try {
      final item = await saveLendingItem(
        ref,
        id: widget.item?.id,
        name: _name.text.trim(),
        // Lending catalog entries do not represent counted shop inventory.
        total: widget.item?.total ?? 1,
        unit: _unit.text.trim(),
        unitPrice: _unitPrice.text.trim(),
      );
      if (!mounted) return;
      ref.invalidate(lendingItemsProvider);
      Navigator.of(context).pop(item);
    } catch (error) {
      if (mounted) showErrorSnack(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit item details' : 'Add an item')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [brandDark, brandGreen],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.inventory_2_rounded, color: Colors.white, size: 30),
                  SizedBox(height: 20),
                  Text('Your lending catalogue',
                    style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
                  SizedBox(height: 6),
                  Text('Save a measurement and its price. Choose the amount each time you lend.',
                    style: TextStyle(color: Color(0xFFD9F3E9), height: 1.4)),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionTitle('Item details'),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Item name', hintText: 'e.g. Maize flour'),
                    validator: (value) => (value ?? '').trim().isEmpty ? 'Enter an item name' : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _unit,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Measurement', hintText: 'e.g. kg, litre, crate'),
                    validator: (value) => (value ?? '').trim().isEmpty ? 'Enter a measurement' : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _unitPrice,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Price per ${_unit.text.trim().isEmpty ? 'unit' : _unit.text.trim()}',
                      prefixText: 'KSh ',
                    ),
                    validator: (value) {
                      final parsed = num.tryParse((value ?? '').trim());
                      if (parsed == null || parsed < 0) return 'Enter a valid unit price.';
                      if ((parsed * 100).roundToDouble() != parsed * 100) return 'Use up to 2 decimal places.';
                      return null;
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SectionCard(
              color: brandTint,
              child: Row(
                children: [
                  const Icon(Icons.calculate_outlined, color: brandGreen),
                  const SizedBox(width: 10),
                  Expanded(child: Text(
                    'A loan of 2 ${_unit.text.trim().isEmpty ? 'units' : _unit.text.trim()} will be valued at ${formatKsh(((num.tryParse(_unitPrice.text) ?? 0) * 2).toStringAsFixed(2))}.',
                    style: const TextStyle(color: brandDark, fontWeight: FontWeight.w600),
                  )),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _busy ? null : _save,
              icon: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check_rounded),
              label: Text(_busy ? 'Saving…' : _editing ? 'Save item details' : 'Add to catalogue'),
            ),
          ],
        ),
      ),
    );
  }
}
