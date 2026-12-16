import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:decimal/decimal.dart';

import '../../core/formatting.dart';
import '../../core/storage/storage_values.dart';
import '../../core/ui.dart';
import '../../theme.dart';
import '../auth/session.dart';
import '../customers/customer.dart';
import '../customers/customer_picker.dart';
import '../dashboard/dashboard_repository.dart';
import 'lending_item_form_screen.dart';
import 'lending_models.dart';

class BorrowItemScreen extends ConsumerStatefulWidget {
  const BorrowItemScreen({this.item, this.customer, super.key});

  final LendingItem? item;
  final Customer? customer;

  @override
  ConsumerState<BorrowItemScreen> createState() => _BorrowItemScreenState();
}

class _BorrowItemScreenState extends ConsumerState<BorrowItemScreen> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController(text: '1');
  final _condition = TextEditingController(text: 'Good');
  late String? _itemId = widget.item?.id;
  late Customer? _customer = widget.customer;
  DateTime? _due;
  bool _saving = false;

  DateTime get _today {
    final day = businessDate(DateTime.now());
    return DateTime(day.year, day.month, day.day);
  }

  @override
  void dispose() {
    _quantity.dispose();
    _condition.dispose();
    super.dispose();
  }

  Future<void> _chooseCustomer() async {
    final customer = await pickCustomer(context, selectedId: _customer?.id);
    if (mounted && customer != null) setState(() => _customer = customer);
  }

  Future<void> _addItem() async {
    final item = await Navigator.of(context).push<LendingItem>(
      MaterialPageRoute(builder: (_) => const LendingItemFormScreen()),
    );
    if (mounted && item != null) setState(() => _itemId = item.id);
  }

  Future<void> _pickDate() async {
    final today = _today;
    final date = await showDatePicker(
      context: context,
      initialDate: (_due ?? today.add(const Duration(days: 7))).isBefore(today) ? today : (_due ?? today.add(const Duration(days: 7))),
      firstDate: today,
      lastDate: DateTime(today.year + 5, 12, 31),
      helpText: 'When should they bring it back?',
    );
    if (mounted && date != null) setState(() => _due = date);
  }

  Future<void> _save(LendingItem? item) async {
    if (_saving) return;
    final customer = _customer;
    if (customer == null) {
      showMessageSnack(context, 'Choose who is taking the item.');
      return;
    }
    if (item == null) {
      showMessageSnack(context, 'Choose or add the item you are lending.');
      return;
    }
    if (_form.currentState?.validate() != true) return;
    final quantity = _quantity.text.trim();
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await borrowItems(
        ref,
        itemId: item.id,
        customerId: customer.id,
        quantity: quantity,
        dueDate: _due,
        condition: _condition.text.trim().isEmpty ? 'Good' : _condition.text,
      );
      if (!mounted) return;
      ref.invalidate(lendingItemsProvider);
      ref.invalidate(dashboardProvider);
      showMessageSnack(context, '${item.name} lent to ${customer.name}.');
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) showErrorSnack(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  ButtonStyle get _fieldButton =>
      OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52));

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(lendingItemsProvider);
    final canAdd =
        ref.watch(signedInAccountProvider)?.canManageLending ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Lend an item')),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(lendingItemsProvider),
        builder: (items) {
          final available = items;
          final selected = available.where((item) => item.id == _itemId).firstOrNull ??
              (available.length == 1 ? available.single : null);
          return Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                const Text(
                    'Save who took the item and when they should bring it back.',
                    style: TextStyle(color: muted, height: 1.4)),
                const SizedBox(height: 16),
                SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionTitle('1. Who is taking it?'),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _saving ? null : _chooseCustomer,
                        style: _fieldButton,
                        icon: const Icon(Icons.person_outline),
                        label:
                            Text(_customer?.name ?? 'Choose or add a customer'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionTitle('2. What are you lending?'),
                      const SizedBox(height: 10),
                      if (available.isNotEmpty) ...[
                        DropdownButtonFormField<String>(
                          key: ValueKey(selected?.id),
                          initialValue: selected?.id,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Item'),
                          items: [
                            for (final item in available)
                              DropdownMenuItem(
                                value: item.id,
                                child: Text(
                                    '${item.name} '
                                    'KSh ${item.unitPrice} / ${item.unit}',
                                    overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: _saving
                              ? null
                              : (id) => setState(() => _itemId = id),
                        ),
                        const SizedBox(height: 10),
                      ] else
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                              items.isEmpty
                                  ? 'No items in your catalogue yet.'
                                  : 'Choose an item from your catalogue.',
                              style: const TextStyle(color: muted)),
                        ),
                      if (canAdd)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.add),
                          style: _fieldButton,
                          onPressed: _saving ? null : _addItem,
                          label: const Text('Add an item to lend'),
                        ),
                      if (selected != null) ...[
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _quantity,
                          enabled: !_saving,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: 'How many ${selected.unit}?',
                          ),
                          validator: (value) {
                            final raw = value?.trim() ?? '';
                            final count = Decimal.tryParse(raw);
                            if (count == null || count <= Decimal.zero) {
                              return 'Enter a quantity greater than zero.';
                            }
                            if (!count.shift(6).isInteger) {
                              return 'Use up to 6 decimal places.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Estimated value at KSh ${selected.unitPrice} per ${selected.unit}: ${formatKsh(selected.valueOf(
                            num.tryParse(_quantity.text.trim()) ?? 0,
                          ))}',
                          style: const TextStyle(
                            color: Color(0xFF637184),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _condition,
                          enabled: !_saving,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                              labelText: 'Condition when lent'),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionTitle('3. Return date (optional)'),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        style: _fieldButton,
                        onPressed: _saving ? null : _pickDate,
                        icon: const Icon(Icons.event_outlined),
                        label: Text(_due == null ? 'Add an expected return date' : 'Return by ${formatDay(apiDate(_due!))}'),
                      ),
                      if (_due != null)
                        Align(alignment: Alignment.centerRight, child: TextButton.icon(
                          onPressed: _saving ? null : () => setState(() => _due = null),
                          icon: const Icon(Icons.close, size: 18), label: const Text('No return date'),
                        )),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _saving ? null : () => _save(selected),
                  icon: _saving
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.check),
                  label: Text(_saving ? 'Saving…' : 'Save borrowed item'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
