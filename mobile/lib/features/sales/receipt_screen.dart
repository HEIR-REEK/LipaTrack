import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/ui.dart';
import 'sale.dart';

class ReceiptScreen extends ConsumerWidget {
  const ReceiptScreen({
    required this.saleId,
    this.receipt,
    super.key,
  });

  final String saleId;
  final SaleReceipt? receipt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supplied = receipt;
    final async = supplied == null
        ? ref.watch(saleProvider(saleId))
        : AsyncData(supplied);
    return Scaffold(
      appBar: AppBar(title: const Text('Receipt')),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(saleProvider(saleId)),
        builder: (data) => _ReceiptView(receipt: data),
      ),
    );
  }
}

class _ReceiptView extends StatelessWidget {
  const _ReceiptView({required this.receipt});

  final SaleReceipt receipt;

  @override
  Widget build(BuildContext context) {
    final sale = receipt.sale;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        SectionCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: sale.isCredit
                      ? const Color(0xFFFFE8E6)
                      : const Color(0xFFDEF7ED),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(
                  sale.isCredit ? Icons.schedule : Icons.check_circle_outline,
                  color: sale.isCredit
                      ? const Color(0xFFA33228)
                      : const Color(0xFF00684E),
                  size: 28,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                sale.isCredit ? 'Pay-later sale saved' : 'Sale saved',
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                formatDate(sale.createdAt),
                style: const TextStyle(color: Color(0xFF637184)),
              ),
              const SizedBox(height: 14),
              Text(
                formatKsh(sale.total),
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(height: 4),
              StatusPill(
                sale.isCredit ? 'Customer will pay later' : 'Paid in full',
                tone: sale.isCredit ? PillTone.amber : PillTone.green,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle('Customer'),
              const SizedBox(height: 8),
              KeyValueRow('Name', sale.customerName),
              KeyValueRow('Payment', sale.isCredit ? 'Pay later' : 'Cash'),
              if (sale.discount != '0' && sale.discount != '0.00') ...[
                if (sale.subtotal != null)
                  KeyValueRow('Subtotal', formatKsh(sale.subtotal)),
                KeyValueRow('Discount', formatKsh(sale.discount)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle('Items'),
              const SizedBox(height: 8),
              for (var i = 0; i < receipt.lines.length; i++) ...[
                if (i > 0) const Divider(height: 20),
                _LineRow(line: receipt.lines[i]),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        const SectionCard(
          color: Color(0xFFF7FAF9),
          child: Text(
            'This receipt is saved on this device. Later changes to '
            'products or customers will not alter it.',
            style:
                TextStyle(fontSize: 12, color: Color(0xFF637184), height: 1.4),
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({required this.line});

  final SaleLine line;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                line.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              formatKsh(line.lineTotal),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          '${formatQuantity(line.quantity)} ${line.unit} · '
          '${formatKsh(line.unitPrice)} per ${line.stockUnit ?? line.unit}',
          style: const TextStyle(fontSize: 12, color: Color(0xFF637184)),
        ),
        if (line.stockUnit != null &&
            line.stockUnit != line.unit &&
            line.stockQuantity != null)
          Text(
            'Stock used: ${formatQuantity(line.stockQuantity)} ${line.stockUnit}',
            style: const TextStyle(fontSize: 12, color: Color(0xFF637184)),
          ),
      ],
    );
  }
}
