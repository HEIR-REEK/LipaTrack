import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:decimal/decimal.dart';

import '../../core/formatting.dart';
import '../../core/ui.dart';
import '../dashboard/dashboard_repository.dart';
import 'lending_models.dart';

class ReturnItemScreen extends ConsumerStatefulWidget {
  const ReturnItemScreen({required this.borrowing, super.key});

  final Borrowing borrowing;

  @override
  ConsumerState<ReturnItemScreen> createState() => _ReturnItemScreenState();
}

class _ReturnItemScreenState extends ConsumerState<ReturnItemScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _quantity;
  String _condition = 'GOOD';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _quantity = TextEditingController(
      text: widget.borrowing.outstanding.toString(),
    );
  }

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || _formKey.currentState?.validate() != true) return;
    final quantity = _quantity.text.trim();
    setState(() => _busy = true);
    try {
      await returnBorrowedItems(
        ref,
        borrowingId: widget.borrowing.id,
        quantity: quantity,
        condition: _condition,
      );
      if (!mounted) return;
      ref.invalidate(lendingItemsProvider);
      ref.invalidate(dashboardProvider);
      showMessageSnack(context, 'Return saved.');
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) showErrorSnack(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final borrowing = widget.borrowing;
    return Scaffold(
      appBar: AppBar(title: const Text('Return items')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    borrowing.item,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${borrowing.customer} · '
                    '${formatQuantity(borrowing.outstanding.toString())} of '
                    '${formatQuantity(borrowing.quantity.toString())} '
                    '${borrowing.unit} still out',
                    style: const TextStyle(color: Color(0xFF637184)),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _quantity,
                    enabled: !_busy,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: _condition == 'MISSING'
                          ? 'How many ${borrowing.unit} are missing?'
                          : 'How many ${borrowing.unit} came back?',
                    ),
                    validator: (value) {
                      final parsed = Decimal.tryParse((value ?? '').trim());
                      if (parsed == null || parsed <= Decimal.zero) {
                        return 'Enter a quantity greater than zero';
                      }
                      if (!parsed.shift(6).isInteger) {
                        return 'Use up to 6 decimal places.';
                      }
                      if (parsed >
                          Decimal.parse(borrowing.outstanding.toString())) {
                        return 'Only ${formatQuantity(borrowing.outstanding.toString())} '
                            '${borrowing.unit} still out';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'What happened to them?',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final option in const {
                        'GOOD': 'Good',
                        'DAMAGED': 'Damaged',
                        'MISSING': 'Missing'
                      }.entries)
                        ChoiceChip(
                          label: Text(option.value),
                          selected: _condition == option.key,
                          onSelected: _busy
                              ? null
                              : (_) => setState(() => _condition = option.key),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _condition == 'GOOD'
                        ? 'You can lend good items again.'
                        : 'Damaged or missing items will not be counted as ready to lend.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF637184),
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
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
                  : const Text('Record return'),
            ),
          ],
        ),
      ),
    );
  }
}
