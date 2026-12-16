import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ui.dart';
import '../../theme.dart';
import 'customer.dart';
import 'customer_detail_screen.dart';
import 'customer_form_screen.dart';

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({required this.canView, super.key});

  final bool canView;

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    await Navigator.of(context).push<Customer>(
      MaterialPageRoute(builder: (_) => const CustomerFormScreen()),
    );
  }

  void _open(Customer customer) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CustomerDetailScreen(
          customerId: customer.id,
          initialName: customer.name,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('Customers')),
        body: const EmptyState(
          icon: Icons.lock_outline,
          title: 'Not available for this role',
          message:
              'Customer records are available to Owners, Managers and Cashiers.',
        ),
      );
    }

    final async = ref.watch(customersProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Customers'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => ref.invalidate(customersProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add customer'),
      ),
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
                        customer.phone.toLowerCase().contains(needle) ||
                        customer.location.toLowerCase().contains(needle),
                  )
                  .toList();
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(customersProvider);
              await ref.read(customersProvider.future);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 17, 18, 17),
                  decoration: BoxDecoration(
                    color: brandDark,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: const Icon(Icons.diversity_3_rounded, color: accentLime),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('PEOPLE IN YOUR BOOK', style: TextStyle(color: Color(0xFFC8DFD4), fontSize: 10, letterSpacing: 1.1, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 3),
                            Text('${customers.length} ${customers.length == 1 ? 'customer' : 'customers'}', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: -.4)),
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward_rounded, color: accentLime, size: 19),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SearchField(
                  controller: _search,
                  hint: 'Search name, phone or location',
                  onChanged: (value) => setState(() => _query = value),
                ),
                const SizedBox(height: 14),
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 60),
                    child: EmptyState(
                      icon: Icons.people_outline,
                      title:
                          customers.isEmpty ? 'No customers yet' : 'No matches',
                      message: customers.isEmpty
                          ? 'Add someone to track what they borrow or need to pay.'
                          : 'Try a different name or phone number.',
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
                        for (var i = 0; i < filtered.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          ListTile(
                            onTap: () => _open(filtered[i]),
                            leading: CircleAvatar(
                              backgroundColor: const Color(0xFFDEF7ED),
                              foregroundColor: const Color(0xFF00684E),
                              child: Text(
                                filtered[i].initials,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            title: Text(
                              filtered[i].name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              [
                                if (filtered[i].phone.isNotEmpty)
                                  filtered[i].phone,
                                if (filtered[i].location.isNotEmpty)
                                  filtered[i].location,
                                if (filtered[i].phone.isEmpty &&
                                    filtered[i].location.isEmpty)
                                  'No contact details',
                              ].join(' · '),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
