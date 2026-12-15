import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/formatting.dart';
import '../../core/request_key.dart';
import '../../core/storage/storage_values.dart';
import '../../core/ui.dart';
import '../../theme.dart';
import '../customers/customer.dart';
import '../customers/customer_picker.dart';
import '../dashboard/dashboard_repository.dart';
import '../notifications/notification.dart';
import '../reports/reports_repository.dart';
import 'debt.dart';
import 'debt_detail_screen.dart';

class LendMoneyScreen extends ConsumerStatefulWidget {
  const LendMoneyScreen({this.customer, super.key});

  final Customer? customer;

  @override
  ConsumerState<LendMoneyScreen> createState() => _LendMoneyScreenState();
}

class _LendMoneyScreenState extends ConsumerState<LendMoneyScreen> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  late Customer? _customer = widget.customer;
  DateTime? _due;
  String _requestKey = newRequestKey();
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _edited() => _requestKey = newRequestKey();

  Future<void> _chooseCustomer() async {
    final customer = await pickCustomer(context, selectedId: _customer?.id);
    if (!mounted || customer == null) return;
    setState(() => _customer = customer);
    _edited();
  }

  Future<void> _chooseDate() async {
    final day = businessDate(DateTime.now());
    final today = DateTime(day.year, day.month, day.day);
    final date = await showDatePicker(
      context: context,
      initialDate: _due != null && !_due!.isBefore(today) ? _due! : today,
      firstDate: today,
      lastDate: DateTime(today.year + 5, 12, 31),
      helpText: 'When should they pay you back?',
    );
    if (!mounted || date == null) return;
    setState(() => _due = date);
    _edited();
  }

  Future<void> _save() async {
    if (_saving) return;
    final customer = _customer;
    if (customer == null) {
      showMessageSnack(context, 'Choose the customer who got the money.');
      return;
    }
    if (_form.currentState?.validate() != true) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final loan = await recordMoneyLent(
        ref,
        customerId: customer.id,
        amount: tryParseDecimal(_amount.text)!.toString(),
        dueDate: _due == null ? null : apiDate(_due!),
        note: _note.text,
        requestKey: _requestKey,
      );
      if (!mounted) return;
      ref.invalidate(debtsProvider);
      ref.invalidate(customerDebtsProvider(customer.id));
      ref.invalidate(notificationsProvider);
      ref.invalidate(dashboardProvider);
      ref.invalidate(debtsReportProvider);
      showMessageSnack(context, 'Money lent saved for ${customer.name}.');
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => DebtDetailScreen(debtId: loan.id)),
      );
    } catch (error) {
      if (mounted) showErrorSnack(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final customer = _customer;
    return Scaffold(
      appBar: AppBar(title: const Text('Lend money')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            const Text(
                'Write down money you gave someone. This does not send money.',
                style: TextStyle(color: muted, height: 1.4)),
            const SizedBox(height: 16),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionTitle('1. Who got the money?'),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.person_outline),
                    onPressed: _saving ? null : _chooseCustomer,
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(54)),
                    label: Text(customer?.name ?? 'Choose or add a customer'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionTitle('2. How much did you lend?'),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _amount,
                    enabled: !_saving,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [DecimalTextInputFormatter()],
                    onChanged: (_) => _edited(),
                    decoration: const InputDecoration(
                        labelText: 'Amount', prefixText: 'KSh '),
                    validator: (value) {
                      final amount = tryParseDecimal(value);
                      return amount == null || amount <= Decimal.zero
                          ? 'Enter an amount above KSh 0.'
                          : null;
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionTitle('3. Add details (optional)'),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.calendar_today_outlined),
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52)),
                    onPressed: _saving ? null : _chooseDate,
                    label: Text(_due == null
                        ? 'Choose pay-back date'
                        : 'Due ${formatDay(apiDate(_due!))}'),
                  ),
                  if (_due != null)
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () {
                              setState(() => _due = null);
                              _edited();
                            },
                      child: const Text('Remove date'),
                    ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _note,
                    enabled: !_saving,
                    onChanged: (_) => _edited(),
                    maxLength: 300,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                        labelText: 'Note',
                        hintText: 'e.g. Cash for transport',
                        counterText: ''),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.check),
              label: Text(_saving ? 'Saving…' : 'Save money lent'),
            ),
          ],
        ),
      ),
    );
  }
}
