import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ui.dart';
import 'customer.dart';
import 'customer_form_screen.dart';

/// Full-screen picker used by checkout, borrowing and repayment flows.
Future<Customer?> pickCustomer(
  BuildContext context, {
  String? selectedId,
  bool allowCreate = true,
}) {
  return Navigator.of(context).push<Customer>(
    MaterialPageRoute(
      builder: (_) => _CustomerPickerScreen(
        selectedId: selectedId,
        allowCreate: allowCreate,
      ),
    ),
  );
}

class _CustomerPickerScreen extends ConsumerStatefulWidget {
  const _CustomerPickerScreen({this.selectedId, required this.allowCreate});

  final String? selectedId;
  final bool allowCreate;

  @override
  ConsumerState<_CustomerPickerScreen> createState() =>
      _CustomerPickerScreenState();
}

class _CustomerPickerScreenState extends ConsumerState<_CustomerPickerScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final customer = await Navigator.of(context).push<Customer>(
      MaterialPageRoute(builder: (_) => const CustomerFormScreen()),
    );
    if (mounted && customer != null) Navigator.of(context).pop(customer);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(customersProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Choose a customer')),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(customersProvider),
        builder: (customers) {
          final needle = _query.trim().toLowerCase();
          final filtered = needle.isEmpty
              ? customers
              : customers
                  .where(
                    (customer) =>
                        customer.name.toLowerCase().contains(needle) ||
                        customer.phone.toLowerCase().contains(needle),
                  )
                  .toList();
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: SearchField(
                  controller: _search,
                  hint: 'Search name or phone',
                  onChanged: (value) => setState(() => _query = value),
                ),
              ),
              if (widget.allowCreate)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _create,
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('Add a customer'),
                      style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52)),
                    ),
                  ),
                ),
              Expanded(
                child: filtered.isEmpty
                    ? EmptyState(
                        icon: Icons.people_outline,
                        title: customers.isEmpty
                            ? 'No customers yet'
                            : 'No matching names',
                        message: customers.isEmpty && widget.allowCreate
                            ? 'Add their name to use it here right away.'
                            : 'Try another name or phone number.',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final customer = filtered[index];
                          final selected = customer.id == widget.selectedId;
                          return Card(
                            elevation: 2,
                            shadowColor: const Color(0x260D3B2D),
                            surfaceTintColor: Colors.transparent,
                            color: selected
                                ? const Color(0xFFDEF7ED)
                                : Colors.white,
                            margin: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: ListTile(
                              onTap: () => Navigator.of(context).pop(customer),
                              leading: CircleAvatar(
                                backgroundColor: const Color(0xFFDEF7ED),
                                foregroundColor: const Color(0xFF00684E),
                                child: Text(
                                  customer.initials,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              title: Text(
                                customer.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                [
                                  if (customer.phone.isNotEmpty) customer.phone,
                                  if (customer.location.isNotEmpty)
                                    customer.location,
                                  if (customer.phone.isEmpty &&
                                      customer.location.isEmpty)
                                    'No contact details',
                                ].join(' · '),
                              ),
                              trailing: selected
                                  ? const Icon(
                                      Icons.check_circle,
                                      color: Color(0xFF008561),
                                    )
                                  : const Icon(Icons.chevron_right),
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
