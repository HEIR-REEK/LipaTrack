import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ui.dart';
import 'phone_contact_picker.dart';
import '../dashboard/dashboard_repository.dart';
import '../debts/debt.dart';
import '../lending/lending_models.dart';
import '../reports/reports_repository.dart';
import 'customer.dart';

class CustomerFormScreen extends ConsumerStatefulWidget {
  const CustomerFormScreen({this.customer, super.key});

  final Customer? customer;

  @override
  ConsumerState<CustomerFormScreen> createState() => _CustomerFormScreenState();
}

class _CustomerFormScreenState extends ConsumerState<CustomerFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _location;
  late final TextEditingController _notes;
  bool _busy = false;

  bool get _editing => widget.customer != null;

  Future<void> _pickPhoneContact() async {
    try {
      final contact = await PhoneContactPicker.pick();
      if (!mounted || contact == null) return;
      setState(() {
        if (contact.name.isNotEmpty) _name.text = contact.name;
        if (contact.phone.isNotEmpty) _phone.text = contact.phone;
      });
    } catch (error) {
      if (mounted) showErrorSnack(context, error);
    }
  }

  @override
  void initState() {
    super.initState();
    final customer = widget.customer;
    _name = TextEditingController(text: customer?.name ?? '');
    _phone = TextEditingController(text: customer?.phone ?? '');
    _location = TextEditingController(text: customer?.location ?? '');
    _notes = TextEditingController(text: customer?.notes ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _location.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || _formKey.currentState?.validate() != true) return;
    setState(() => _busy = true);
    try {
      final customer = await saveCustomer(
        ref,
        id: widget.customer?.id,
        name: _name.text.trim(),
        phone: _phone.text.trim(),
        location: _location.text.trim(),
        notes: _notes.text.trim(),
      );
      if (!mounted) return;
      ref.invalidate(customersProvider);
      ref.invalidate(dashboardProvider);
      if (_editing) {
        ref.invalidate(customerProvider(customer.id));
        if (customer.name != widget.customer!.name) {
          ref.invalidate(customerDebtsProvider(customer.id));
          ref.invalidate(customerBorrowingsProvider(customer.id));
          ref.invalidate(debtProvider);
          ref.invalidate(debtsProvider);
          ref.invalidate(borrowingsProvider);
          ref.invalidate(debtsReportProvider);
          ref.invalidate(repaymentsReportProvider);
          ref.invalidate(borrowingsReportProvider);
        }
      }
      showMessageSnack(
          context, _editing ? 'Customer updated.' : 'Customer added.');
      Navigator.of(context).pop(customer);
    } catch (error) {
      if (mounted) showErrorSnack(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit customer' : 'Add a customer'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            SectionCard(
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _pickPhoneContact,
                      icon: const Icon(Icons.contacts_outlined),
                      label: const Text('Choose from phone contacts'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Customer name',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                    validator: (value) =>
                        (value ?? '').trim().isEmpty ? 'Enter a name' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Phone (optional)',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _location,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Location (optional)',
                      prefixIcon: Icon(Icons.place_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _notes,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Notes (optional)',
                      alignLabelWithHint: true,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : Text(_editing ? 'Save changes' : 'Add customer'),
            ),
          ],
        ),
      ),
    );
  }
}
