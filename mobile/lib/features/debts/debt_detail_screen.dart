import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/request_key.dart';
import '../../core/ui.dart';
import '../dashboard/dashboard_repository.dart';
import '../notifications/notification.dart';
import '../reports/reports_repository.dart';
import '../sales/receipt_screen.dart';
import 'debt.dart';

class DebtDetailScreen extends ConsumerStatefulWidget {
  const DebtDetailScreen({required this.debtId, super.key});

  final String debtId;

  @override
  ConsumerState<DebtDetailScreen> createState() => _DebtDetailScreenState();
}

class _DebtDetailScreenState extends ConsumerState<DebtDetailScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  String _method = 'CASH';
  String _requestKey = newRequestKey();
  bool _paying = false;

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  void _paymentEdited() => _requestKey = newRequestKey();

  Future<void> _pay(DebtSummary debt) async {
    if (_paying || _formKey.currentState?.validate() != true) return;
    final amount = tryParseDecimal(_amount.text);
    final balance = Decimal.tryParse(debt.balance) ?? Decimal.zero;
    if (amount == null || amount <= Decimal.zero) {
      showMessageSnack(context, 'Enter an amount greater than zero.');
      return;
    }
    if (amount > balance) {
      showMessageSnack(context, 'That is more than they owe.');
      return;
    }
    setState(() => _paying = true);
    try {
      await recordRepayment(
        ref,
        debtId: debt.id,
        amount: amount.toString(),
        method: _method,
        reference: _method == 'MPESA' ? _reference.text.trim() : null,
        requestKey: _requestKey,
      );
      if (!mounted) return;
      ref.invalidate(debtProvider(debt.id));
      ref.invalidate(debtsProvider);
      ref.invalidate(dashboardProvider);
      ref.invalidate(notificationsProvider);
      ref.invalidate(customerDebtsProvider(debt.customerId));
      ref.invalidate(debtsReportProvider);
      ref.invalidate(repaymentsReportProvider);
      _amount.clear();
      _reference.clear();
      _paymentEdited();
      showMessageSnack(context, 'Payment saved.');
    } catch (error) {
      if (mounted) showErrorSnack(context, error);
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(debtProvider(widget.debtId));
    return Scaffold(
      appBar: AppBar(
        title: Text(async.valueOrNull?.isMoneyLent == false
            ? 'Pay-later sale'
            : 'Money lent'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => ref.invalidate(debtProvider(widget.debtId)),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(debtProvider(widget.debtId)),
        builder: (debt) {
          final saleId = debt.saleId;
          final original =
              Decimal.tryParse(debt.originalAmount) ?? Decimal.zero;
          final paid = Decimal.tryParse(debt.amountPaid) ?? Decimal.zero;
          final progress = original <= Decimal.zero
              ? 0.0
              : (paid.toRational() / original.toRational())
                  .toDecimal(scaleOnInfinitePrecision: 4)
                  .toDouble()
                  .clamp(0.0, 1.0);
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(debtProvider(widget.debtId));
              await ref.read(debtProvider(widget.debtId).future);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                SectionCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              debt.customerName,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                              ),
                            ),
                          ),
                          StatusPill(
                            labelForDebt(debt.status),
                            tone: toneForDebt(debt.status),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Saved ${formatDay(debt.createdAt)}',
                        style: const TextStyle(color: Color(0xFF637184)),
                      ),
                      if (debt.dueDate != null)
                        KeyValueRow('Pay-back date', formatDay(debt.dueDate)),
                      if (debt.note.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(debt.note),
                      ],
                      const SizedBox(height: 14),
                      Text(
                        formatKsh(debt.balance),
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                          color: const Color(0xFF123D30),
                        ),
                      ),
                      Text(
                        debt.isPaid ? 'Paid in full' : 'Still owed to you',
                        style: const TextStyle(color: Color(0xFF637184)),
                      ),
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 8,
                          backgroundColor: const Color(0xFFEDF1F3),
                        ),
                      ),
                      const SizedBox(height: 14),
                      KeyValueRow(
                        debt.isMoneyLent ? 'You lent' : 'Sale amount',
                        formatKsh(debt.originalAmount),
                      ),
                      KeyValueRow('They paid', formatKsh(debt.amountPaid)),
                    ],
                  ),
                ),
                if (!debt.isPaid) ...[
                  const SizedBox(height: 18),
                  const SectionTitle('Record a payment'),
                  const SizedBox(height: 8),
                  SectionCard(
                    child: Form(
                      key: _formKey,
                      child: Column(
                        children: [
                          TextFormField(
                            controller: _amount,
                            enabled: !_paying,
                            onChanged: (_) => _paymentEdited(),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              DecimalTextInputFormatter(decimalPlaces: 2),
                            ],
                            decoration: InputDecoration(
                              labelText: 'How much did they pay?',
                              prefixText: 'KSh ',
                              helperText:
                                  'Still owed: ${formatKsh(debt.balance)}',
                            ),
                            validator: (value) {
                              final parsed = tryParseDecimal(value);
                              if (parsed == null || parsed <= Decimal.zero) {
                                return 'Enter an amount';
                              }
                              return null;
                            },
                          ),
                          TextButton(
                            onPressed: _paying
                                ? null
                                : () {
                                    _amount.text = formatQuantity(debt.balance);
                                    _paymentEdited();
                                  },
                            child: const Text('Use the full amount owed'),
                          ),
                          const SizedBox(height: 8),
                          const Text('How did they pay?'),
                          const SizedBox(height: 8),
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(
                                value: 'CASH',
                                icon: Icon(Icons.payments_outlined),
                                label: Text('Cash'),
                              ),
                              ButtonSegment(
                                value: 'MPESA',
                                icon: Icon(Icons.phone_android),
                                label: Text('M-Pesa'),
                              ),
                            ],
                            selected: {_method},
                            onSelectionChanged: _paying
                                ? null
                                : (value) {
                                    setState(() => _method = value.first);
                                    _paymentEdited();
                                  },
                          ),
                          if (_method == 'MPESA') ...[
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _reference,
                              enabled: !_paying,
                              onChanged: (_) => _paymentEdited(),
                              textCapitalization: TextCapitalization.characters,
                              decoration: const InputDecoration(
                                labelText: 'M-Pesa reference (optional)',
                                helperText:
                                    'Record only payments received outside the app. '
                                    'References are not verified.',
                                helperMaxLines: 3,
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          FilledButton(
                            onPressed: _paying ? null : () => _pay(debt),
                            child: _paying
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text('Record payment'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (saleId != null) ...[
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: _paying
                        ? null
                        : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) =>
                                      ReceiptScreen(saleId: saleId)),
                            ),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('See sale receipt'),
                  ),
                ],
                const SizedBox(height: 18),
                const SectionTitle('Payments received'),
                const SizedBox(height: 8),
                if (debt.payments.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'No payments saved yet.',
                      style: TextStyle(color: Color(0xFF637184)),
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
                        for (var i = 0; i < debt.payments.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          ListTile(
                            leading: CircleAvatar(
                              backgroundColor: const Color(0xFFDEF7ED),
                              foregroundColor: const Color(0xFF00684E),
                              child: Icon(
                                debt.payments[i].method == 'MPESA'
                                    ? Icons.phone_android
                                    : Icons.payments_outlined,
                                size: 18,
                              ),
                            ),
                            title: Text(
                              formatKsh(debt.payments[i].amount),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            subtitle: Text(
                              [
                                debt.payments[i].method == 'MPESA'
                                    ? 'M-Pesa (manual, unverified)'
                                    : 'Cash',
                                if (debt.payments[i].reference != null)
                                  debt.payments[i].reference!,
                              ].join(' · '),
                            ),
                            trailing: Text(
                              formatDate(debt.payments[i].createdAt),
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF637184),
                              ),
                            ),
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
