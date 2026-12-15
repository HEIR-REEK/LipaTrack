import 'package:material_ui/material_ui.dart';

import '../../core/formatting.dart';
import 'sale.dart';

class SaleTile extends StatelessWidget {
  const SaleTile({
    required this.sale,
    this.onTap,
    this.showCustomer = true,
    super.key,
  });

  final SaleSummary sale;
  final VoidCallback? onTap;
  final bool showCustomer;

  @override
  Widget build(BuildContext context) {
    final credit = sale.isCredit;
    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor:
            credit ? const Color(0xFFFFE8E6) : const Color(0xFFDEF7ED),
        foregroundColor:
            credit ? const Color(0xFFA33228) : const Color(0xFF00684E),
        child: Icon(
          credit ? Icons.schedule : Icons.payments_outlined,
          size: 19,
        ),
      ),
      title: Text(
        showCustomer ? sale.customerName : _saleTitle(sale),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        showCustomer
            ? '${formatDate(sale.createdAt)} · ${sale.saleType}'
            : formatDate(sale.createdAt),
      ),
      trailing: Text(
        formatKsh(sale.total),
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
    );
  }

  static String _saleTitle(SaleSummary sale) =>
      sale.isCredit ? 'Pay later' : 'Paid in full';
}
