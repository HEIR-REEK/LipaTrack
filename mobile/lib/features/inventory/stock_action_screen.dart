import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/ui.dart';
import 'inventory_models.dart';

class StockActionScreen extends ConsumerStatefulWidget {
  const StockActionScreen({
    required this.product,
    required this.receipt,
    super.key,
  });

  final Product product;
  final bool receipt;

  @override
  ConsumerState<StockActionScreen> createState() => _StockActionScreenState();
}

class _StockActionScreenState extends ConsumerState<StockActionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _reason = TextEditingController();
  String? _unit;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _unit = widget.product.unit;
  }

  @override
  void dispose() {
    _quantity.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await recordStockChange(
        ref,
        productId: widget.product.id,
        quantity: _quantity.text.trim(),
        unit: _unit,
        reason: _reason.text.trim(),
        receipt: widget.receipt,
      );
      if (!mounted) return;
      ref.invalidate(inventoryProvider);
      showMessageSnack(
        context,
        widget.receipt ? 'Stock receipt recorded' : 'Stock adjusted',
      );
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) showErrorSnack(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(inventoryProvider);
    final title = widget.receipt ? 'Restock' : 'Adjust stock';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(inventoryProvider),
        builder: (data) {
          final stockUnit = data.unitNamed(widget.product.unit);
          final compatible = data.compatibleUnits(stockUnit);
          final selected = data.unitNamed(_unit ?? '') ?? stockUnit;
          final quantity = tryParseDecimal(_quantity.text);
          final current =
              Decimal.tryParse(widget.product.quantity) ?? Decimal.zero;
          Decimal? resulting;
          if (quantity != null && selected != null && stockUnit != null) {
            resulting = current +
                stockUsed(quantity, selected, stockUnit);
          }
          return Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.product.name,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${formatQuantity(widget.product.quantity)} '
                        '${widget.product.unit} currently in stock',
                        style: const TextStyle(color: Color(0xFF637184)),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _quantity,
                        autofocus: true,
                        keyboardType: TextInputType.numberWithOptions(
                          decimal: true,
                          signed: !widget.receipt,
                        ),
                        inputFormatters: [
                          DecimalTextInputFormatter(
                            decimalPlaces: 6,
                            allowNegative: !widget.receipt,
                          ),
                        ],
                        decoration: InputDecoration(
                          labelText: widget.receipt
                              ? 'Quantity received'
                              : 'Adjustment quantity',
                          helperText: widget.receipt
                              ? 'Enter a positive quantity'
                              : 'Use a minus sign to remove stock, e.g. -2',
                        ),
                        onChanged: (_) => setState(() {}),
                        validator: (value) {
                          final parsed = tryParseDecimal(value);
                          if (parsed == null || parsed == Decimal.zero) {
                            return 'Enter a quantity';
                          }
                          if (widget.receipt && parsed < Decimal.zero) {
                            return 'Receipts must be positive';
                          }
                          if (selected != null &&
                              !selected.decimals &&
                              !parsed.isInteger) {
                            return 'Use whole numbers for ${selected.name}';
                          }
                          return null;
                        },
                      ),
                      if (compatible.length > 1) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          initialValue: selected?.name,
                          decoration: const InputDecoration(labelText: 'Unit'),
                          items: [
                            for (final unit in compatible)
                              DropdownMenuItem(
                                value: unit.name,
                                child: Text(unit.name),
                              ),
                          ],
                          onChanged: (value) => setState(() => _unit = value),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _reason,
                        maxLines: 2,
                        decoration: InputDecoration(
                          labelText: widget.receipt
                              ? 'Reason or supplier (optional)'
                              : 'Reason',
                          helperText: widget.receipt
                              ? 'e.g. Purchase from Nairobi wholesaler'
                              : 'Required. e.g. Damaged, stock count correction',
                        ),
                        validator: (value) {
                          if (!widget.receipt &&
                              (value ?? '').trim().isEmpty) {
                            return 'Enter an adjustment reason';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
                if (resulting != null) ...[
                  const SizedBox(height: 14),
                  SectionCard(
                    color: const Color(0xFFF7FAF9),
                    child: Column(
                      children: [
                        KeyValueRow(
                          'Current stock',
                          '${formatQuantity(widget.product.quantity)} '
                          '${widget.product.unit}',
                        ),
                        KeyValueRow(
                          'New stock (estimate)',
                          '${formatQuantity(resulting.toString())} '
                          '${widget.product.unit}',
                          emphasise: true,
                          color: resulting < Decimal.zero
                              ? const Color(0xFFA33228)
                              : null,
                        ),
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text(
                            'The exact stock change is validated and saved on this device.',
                            style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFF637184),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        )
                      : Text(widget.receipt ? 'Record receipt' : 'Save adjustment'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
