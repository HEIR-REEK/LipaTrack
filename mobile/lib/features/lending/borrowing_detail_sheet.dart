import 'package:material_ui/material_ui.dart';

import '../../core/formatting.dart';
import '../../core/ui.dart';
import 'lending_models.dart';
import 'return_item_screen.dart';

void showBorrowingDetails(
  BuildContext context, {
  required Borrowing borrowing,
  VoidCallback? onChanged,
}) {
  showAppSheet<void>(
    context,
    child: _BorrowingSheet(borrowing: borrowing, onChanged: onChanged),
  );
}

class _BorrowingSheet extends StatelessWidget {
  const _BorrowingSheet({required this.borrowing, this.onChanged});

  final Borrowing borrowing;
  final VoidCallback? onChanged;

  Future<void> _return(BuildContext context) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ReturnItemScreen(borrowing: borrowing),
      ),
    );
    if (saved == true) {
      if (context.mounted) Navigator.of(context).pop();
      onChanged?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final returnedGood = borrowing.returns
        .where((entry) => entry.condition == 'GOOD')
        .fold<num>(0, (sum, entry) => sum + entry.quantity);
    final returnedDamaged = borrowing.returns
        .where((entry) => entry.condition == 'DAMAGED')
        .fold<num>(0, (sum, entry) => sum + entry.quantity);
    final returnedMissing = borrowing.returns
        .where((entry) => entry.condition == 'MISSING')
        .fold<num>(0, (sum, entry) => sum + entry.quantity);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    borrowing.item,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                StatusPill(
                  labelForBorrowing(borrowing.status),
                  tone: toneForBorrowing(borrowing.status),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${borrowing.customer} · borrowed '
              '${formatDate(borrowing.borrowedOn)}',
              style: const TextStyle(color: Color(0xFF637184)),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: borrowing.isOverdue
                    ? const Color(0xFFFFF3F1)
                    : const Color(0xFFF3F7F5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${formatQuantity(borrowing.outstanding.toString())} of '
                    '${formatQuantity(borrowing.quantity.toString())} '
                    '${borrowing.unit} still out',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${formatKsh(borrowing.amount)} total · ${formatKsh(borrowing.unitPrice)} per ${borrowing.unit}',
                    style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF00684E)),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${borrowing.dueDate.isEmpty ? 'No return date set' : 'Due ${formatDay(borrowing.dueDate)}'} · condition when '
                    'borrowed: ${borrowing.condition}',
                    style: TextStyle(
                      fontSize: 12,
                      color: borrowing.isOverdue
                          ? const Color(0xFFA33228)
                          : const Color(0xFF637184),
                    ),
                  ),
                ],
              ),
            ),
            if (borrowing.returns.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Text(
                'Returned so far',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              KeyValueRow(
                'Good returned',
                '${formatQuantity(returnedGood.toString())} ${borrowing.unit}',
              ),
              KeyValueRow(
                'Damaged',
                '${formatQuantity(returnedDamaged.toString())} ${borrowing.unit}',
              ),
              KeyValueRow(
                'Missing',
                '${formatQuantity(returnedMissing.toString())} ${borrowing.unit}',
              ),
              const SizedBox(height: 8),
              for (final entry in borrowing.returns)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${formatQuantity(entry.quantity.toString())} '
                          '${borrowing.unit} × ${entry.condition}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      Text(
                        formatDate(entry.createdAt),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF637184),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 14),
            KeyValueRow(
              'Estimated value when lent',
              formatKsh(borrowing.amount),
            ),
            KeyValueRow(
              'Value per ${borrowing.unit}',
              formatKsh(borrowing.unitPrice),
            ),
            const SizedBox(height: 18),
            if (borrowing.outstanding > 0)
              FilledButton.icon(
                onPressed: () => _return(context),
                icon: const Icon(Icons.assignment_return_outlined),
                label: const Text('Record return'),
              ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                'This is an item to bring back, not money to pay.',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
