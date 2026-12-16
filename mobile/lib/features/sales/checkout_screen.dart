import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/request_key.dart';
import '../../core/ui.dart';
import '../customers/customer.dart';
import '../customers/customer_picker.dart';
import '../dashboard/dashboard_repository.dart';
import '../debts/debt.dart';
import '../inventory/inventory_models.dart';
import '../inventory/product_picker_screen.dart';
import '../notifications/notification.dart';
import '../reports/reports_repository.dart';
import 'receipt_screen.dart';
import 'sale.dart';

class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({
    this.saleType = 'CASH',
    this.initialCustomer,
    this.initialProduct,
    this.canDiscount = false,
    super.key,
  });

  final String saleType;
  final Customer? initialCustomer;
  final Product? initialProduct;
  final bool canDiscount;

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CartLine {
  _CartLine({
    required this.product,
    required this.unit,
    required this.stockUnit,
    required this.quantity,
  });

  final Product product;
  final UnitOption unit;
  final UnitOption stockUnit;
  final Decimal quantity;

  Decimal get converted => stockUsed(quantity, unit, stockUnit);

  Decimal get lineTotal => estimatedLineTotal(quantity, unit, stockUnit,
      Decimal.tryParse(product.price) ?? Decimal.zero);

  bool get exceedsStock =>
      converted > (Decimal.tryParse(product.quantity) ?? Decimal.zero);
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  late String _saleType;
  Customer? _customer;
  final List<_CartLine> _lines = [];
  final _discount = TextEditingController();
  String _requestKey = newRequestKey();
  bool _busy = false;
  bool _initialAdded = false;

  @override
  void initState() {
    super.initState();
    _saleType = widget.saleType;
    _customer = widget.initialCustomer;
  }

  @override
  void dispose() {
    _discount.dispose();
    super.dispose();
  }

  void _touch() {
    _requestKey = newRequestKey();
    setState(() {});
  }

  /// Refreshes the cart after a stale price or stock check at checkout.
  void _syncWithInventory(InventoryData data) {
    var changed = false;
    for (var i = 0; i < _lines.length; i++) {
      Product? fresh;
      for (final product in data.products) {
        if (product.id == _lines[i].product.id) {
          fresh = product;
          break;
        }
      }
      final stockUnit = fresh == null ? null : data.unitNamed(fresh.unit);
      if (fresh == null || stockUnit == null) continue;
      final line = _lines[i];
      final refreshedUnit = data.unitNamed(line.unit.name);
      final unit = refreshedUnit != null && refreshedUnit.base == stockUnit.base
          ? refreshedUnit
          : stockUnit;
      if (line.product.name != fresh.name ||
          line.product.price != fresh.price ||
          line.product.quantity != fresh.quantity ||
          line.stockUnit.id != stockUnit.id ||
          line.unit.id != unit.id) {
        _lines[i] = _CartLine(
          product: fresh,
          unit: unit,
          stockUnit: stockUnit,
          quantity: line.quantity,
        );
        changed = true;
      }
    }
    if (changed) _requestKey = newRequestKey();
  }

  UnitOption? _stockUnit(InventoryData data, Product product) =>
      data.unitNamed(product.unit);

  void _addProduct(InventoryData data, Product product) {
    final stockUnit = _stockUnit(data, product);
    if (stockUnit == null) {
      showMessageSnack(context, 'This product has an unknown unit.');
      return;
    }
    final existing = _lines.indexWhere((line) => line.product.id == product.id);
    if (existing >= 0) {
      _editLine(data, existing);
      return;
    }
    final line = _CartLine(
      product: product,
      unit: stockUnit,
      stockUnit: stockUnit,
      quantity: Decimal.one,
    );
    _lines.add(line);
    _touch();
    _editLine(data, _lines.length - 1);
  }

  Future<void> _pickProduct(InventoryData data) async {
    final product = await Navigator.of(context).push<Product>(
      MaterialPageRoute(
        builder: (_) => const ProductPickerScreen(
          title: 'Add products',
          hint: 'Search products to add',
        ),
      ),
    );
    if (product != null && mounted) _addProduct(data, product);
  }

  Future<void> _editLine(InventoryData data, int index) async {
    final line = _lines[index];
    final quantity =
        TextEditingController(text: formatQuantity(line.quantity.toString()));
    UnitOption unit = line.unit;
    final units = data.compatibleUnits(line.stockUnit);
    final result = await showAppSheet<_LineEditResult>(
      context,
      child: StatefulBuilder(
        builder: (context, setSheetState) {
          final parsed = tryParseDecimal(quantity.text);
          final total = parsed == null
              ? null
              : estimatedLineTotal(
                  parsed,
                  unit,
                  line.stockUnit,
                  Decimal.tryParse(line.product.price) ?? Decimal.zero,
                );
          final used =
              parsed == null ? null : stockUsed(parsed, unit, line.stockUnit);
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              18,
              20,
              MediaQuery.of(context).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.product.name,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${formatKsh(line.product.price)} per ${line.product.unit} · '
                  '${formatQuantity(line.product.quantity)} ${line.product.unit} in stock',
                  style: const TextStyle(color: Color(0xFF637184)),
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: quantity,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          DecimalTextInputFormatter(decimalPlaces: 6),
                        ],
                        onChanged: (_) => setSheetState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Quantity',
                        ),
                      ),
                    ),
                    if (units.length > 1) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: unit.name,
                          decoration: const InputDecoration(labelText: 'Unit'),
                          items: [
                            for (final option in units)
                              DropdownMenuItem(
                                value: option.name,
                                child: Text(option.name),
                              ),
                          ],
                          onChanged: (value) {
                            UnitOption? next;
                            for (final option in units) {
                              if (option.name == value) {
                                next = option;
                                break;
                              }
                            }
                            if (next != null) {
                              setSheetState(() => unit = next!);
                            }
                          },
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                if (total != null)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Line total: ${formatKsh(total.toString())}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (used != null)
                        Text(
                          'Stock: ${formatQuantity(used.toString())} '
                          '${line.product.unit}',
                          style: TextStyle(
                            fontSize: 12,
                            color: used >
                                    (Decimal.tryParse(line.product.quantity) ??
                                        Decimal.zero)
                                ? const Color(0xFFA33228)
                                : const Color(0xFF637184),
                          ),
                        ),
                    ],
                  ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: () => Navigator.of(context).pop(
                        const _LineEditResult.remove(),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFA33228),
                      ),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Remove'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () {
                        if (parsed == null || parsed <= Decimal.zero) return;
                        if (!unit.decimals && !parsed.isInteger) return;
                        Navigator.of(context).pop(
                          _LineEditResult.save(parsed, unit),
                        );
                      },
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
    quantity.dispose();
    if (result == null || !mounted) return;
    if (result.remove) {
      _lines.removeAt(index);
    } else {
      _lines[index] = _CartLine(
        product: line.product,
        unit: result.unit!,
        stockUnit: line.stockUnit,
        quantity: result.quantity!,
      );
    }
    _touch();
  }

  Future<void> _pickCustomer() async {
    final customer = await pickCustomer(
      context,
      selectedId: _customer?.id,
    );
    if (customer != null && mounted) {
      setState(() => _customer = customer);
      _touch();
    }
  }

  Decimal get _subtotal => _lines.fold(
        Decimal.zero,
        (sum, line) => sum + line.lineTotal,
      );

  Decimal get _discountValue {
    final parsed = tryParseDecimal(_discount.text);
    if (parsed == null || parsed < Decimal.zero) return Decimal.zero;
    return parsed;
  }

  Decimal get _total {
    final value = _subtotal - _discountValue;
    return value < Decimal.zero ? Decimal.zero : value;
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_lines.isEmpty) {
      showMessageSnack(context, 'Add at least one product.');
      return;
    }
    if (_saleType == 'CREDIT' && _customer == null) {
      showMessageSnack(context, 'Choose the customer who will pay you later.');
      return;
    }
    final discountText = _discount.text.trim();
    final discount =
        discountText.isEmpty ? Decimal.zero : tryParseDecimal(discountText);
    if (discount == null || discount < Decimal.zero) {
      showMessageSnack(context, 'Enter a valid discount or leave it blank.');
      return;
    }
    if (discount >= _subtotal && _subtotal > Decimal.zero) {
      showMessageSnack(context, 'Discount must be smaller than the subtotal.');
      return;
    }
    setState(() => _busy = true);
    try {
      final receipt = await submitSale(
        ref,
        saleType: _saleType,
        customerId: _customer?.id,
        discount: discount.toString(),
        requestKey: _requestKey,
        items: [
          for (final line in _lines)
            {
              'product_id': line.product.id,
              'quantity': line.quantity.toString(),
              'unit_id': line.unit.id,
              'expected_price': line.product.price,
            },
        ],
      );
      if (!mounted) return;
      ref.invalidate(inventoryProvider);
      ref.invalidate(salesProvider);
      ref.invalidate(dashboardProvider);
      ref.invalidate(notificationsProvider);
      ref.invalidate(salesReportProvider);
      ref.invalidate(inventoryReportProvider);
      final customerId = receipt.sale.customerId;
      if (customerId != null) ref.invalidate(customerSalesProvider(customerId));
      if (receipt.sale.isCredit) {
        ref.invalidate(debtsProvider);
        ref.invalidate(debtsReportProvider);
        if (customerId != null) {
          ref.invalidate(customerDebtsProvider(customerId));
        }
      }
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ReceiptScreen(
            saleId: receipt.sale.id,
            receipt: receipt,
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      showErrorSnack(context, error);
      ref.invalidate(inventoryProvider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<InventoryData>>(inventoryProvider, (previous, next) {
      final data = next.valueOrNull;
      if (data == null) return;
      final before = _requestKey;
      _syncWithInventory(data);
      if (_requestKey != before) setState(() {});
    });
    final async = ref.watch(inventoryProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(_saleType == 'CREDIT'
            ? 'Sell with payment later'
            : 'Sell and get paid now'),
      ),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(inventoryProvider),
        builder: (data) {
          if (!_initialAdded && widget.initialProduct != null) {
            _initialAdded = true;
            Product? product;
            for (final candidate in data.products) {
              if (candidate.id == widget.initialProduct!.id) {
                product = candidate;
                break;
              }
            }
            if (product != null) {
              final chosen = product;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _addProduct(data, chosen);
              });
            }
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 140),
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'CASH',
                    icon: Icon(Icons.payments_outlined),
                    label: Text('Cash'),
                  ),
                  ButtonSegment(
                    value: 'CREDIT',
                    icon: Icon(Icons.schedule),
                    label: Text('Pay later'),
                  ),
                ],
                selected: {_saleType},
                onSelectionChanged: _busy
                    ? null
                    : (selection) {
                        _saleType = selection.first;
                        _touch();
                      },
              ),
              const SizedBox(height: 14),
              SectionCard(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _busy ? null : _pickCustomer,
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: const Color(0xFFDEF7ED),
                        foregroundColor: const Color(0xFF00684E),
                        child: Icon(
                          _customer == null
                              ? Icons.person_outline
                              : Icons.person,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _customer?.name ??
                                  (_saleType == 'CREDIT'
                                      ? 'Choose a customer'
                                      : 'Walk-in customer'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _saleType == 'CREDIT'
                                  ? _customer == null
                                      ? 'Choose who will pay later'
                                      : _customer!.phone.isEmpty
                                          ? 'No phone saved'
                                          : _customer!.phone
                                  : 'Tap to attach a customer (optional)',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF637184),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_customer != null)
                        IconButton(
                          tooltip: 'Use walk-in',
                          onPressed: _busy
                              ? null
                              : () {
                                  _customer = null;
                                  _touch();
                                },
                          icon: const Icon(Icons.close, size: 20),
                        )
                      else
                        const Icon(Icons.chevron_right),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              SectionTitle(
                'Products',
                trailing: TextButton.icon(
                  onPressed: _busy ? null : () => _pickProduct(data),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add'),
                ),
              ),
              const SizedBox(height: 6),
              if (_lines.isEmpty)
                SectionCard(
                  child: Column(
                    children: [
                      const Icon(
                        Icons.shopping_basket_outlined,
                        size: 38,
                        color: Color(0xFF637184),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Your cart is empty',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      const Text(
                        'Add products to start a sale.',
                        style: TextStyle(color: Color(0xFF637184)),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        onPressed: _busy ? null : () => _pickProduct(data),
                        icon: const Icon(Icons.add),
                        label: const Text('Add products'),
                      ),
                    ],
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
                      for (var i = 0; i < _lines.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          onTap: _busy ? null : () => _editLine(data, i),
                          title: Text(
                            _lines[i].product.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${formatQuantity(_lines[i].quantity.toString())} '
                            '${_lines[i].unit.name} · '
                            '${formatKsh(_lines[i].product.price)} per ${_lines[i].stockUnit.name}',
                            style: TextStyle(
                              color: _lines[i].exceedsStock
                                  ? const Color(0xFFA33228)
                                  : const Color(0xFF637184),
                            ),
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                formatKsh(_lines[i].lineTotal.toString()),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (_lines[i].exceedsStock)
                                const Text(
                                  'Not enough stock',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFFA33228),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              if (widget.canDiscount) ...[
                const SizedBox(height: 16),
                SectionCard(
                  child: TextField(
                    controller: _discount,
                    enabled: !_busy,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      DecimalTextInputFormatter(decimalPlaces: 2),
                    ],
                    onChanged: (_) {
                      _touch();
                    },
                    decoration: const InputDecoration(
                      labelText: 'Discount (optional)',
                      prefixText: 'KSh ',
                      helperText: 'Deducted from the sale subtotal',
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              const Text(
                'Prices and stock are checked on this device when you confirm.',
                style: TextStyle(fontSize: 12, color: Color(0xFF637184)),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: Container(
        color: Colors.white,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Total',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF637184),
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          formatKsh(_total.toString()),
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 180,
                  child: FilledButton(
                    onPressed: _busy || _lines.isEmpty ? null : _submit,
                    child: _busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            _saleType == 'CREDIT'
                                ? 'Save pay-later sale'
                                : 'Save sale',
                            textAlign: TextAlign.center,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LineEditResult {
  const _LineEditResult.save(this.quantity, this.unit) : remove = false;
  const _LineEditResult.remove()
      : quantity = null,
        unit = null,
        remove = true;

  final Decimal? quantity;
  final UnitOption? unit;
  final bool remove;
}
