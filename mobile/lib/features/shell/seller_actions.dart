import 'package:material_ui/material_ui.dart';

import '../../theme.dart';
import '../auth/account.dart';
import '../customers/customer.dart';
import '../customers/customer_form_screen.dart';
import '../debts/debts_screen.dart';
import '../debts/lend_money_screen.dart';
import '../lending/borrow_item_screen.dart';
import '../lending/lending_screen.dart';

class SellerActions extends StatelessWidget {
  const SellerActions({required this.account, super.key});

  final Account account;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ActionGrid(
          tiles: [
            SellerActionTile(
              icon: Icons.person_add_alt_1_outlined,
              title: 'Add a customer',
              detail: 'Save their name',
              highlight: true,
              onTap: () => Navigator.of(context).push<Customer>(
                  MaterialPageRoute(
                      builder: (_) => const CustomerFormScreen())),
            ),
            SellerActionTile(
              icon: Icons.inventory_2_outlined,
              title: 'Lend an item',
              detail: 'Someone takes an item',
              onTap: () => _open(context, const BorrowItemScreen()),
            ),
            SellerActionTile(
              icon: Icons.payments_outlined,
              title: 'Lend money',
              detail: 'Write down money given',
              onTap: () => _open(context, const LendMoneyScreen()),
            ),
            SellerActionTile(
              icon: Icons.price_check_outlined,
              title: 'Record a payment',
              detail: 'Someone paid you',
              onTap: () => _open(context, const DebtsScreen(paymentMode: true)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          margin: EdgeInsets.zero,
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: cardBorder)),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading:
                const Icon(Icons.assignment_return_outlined, color: brandGreen),
            title: const Text('Record a return'),
            subtitle: const Text('Someone brought an item back'),
            trailing: const Icon(Icons.chevron_right, color: brandGreen),
            onTap: () => _open(context,
                LendingScreen(accountRole: account.role, returnMode: true)),
          ),
        ),
      ],
    );
  }
}

void _open(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

/// Cards grow with the text and switch to one column when a larger font or a
/// narrow screen would make the labels hard to read.
class ActionGrid extends StatelessWidget {
  const ActionGrid({required this.tiles, super.key});

  final List<SellerActionTile> tiles;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, size) {
          final twoColumns = size.maxWidth >= 318 &&
              MediaQuery.textScalerOf(context).scale(18) <= 24;
          final width = twoColumns ? (size.maxWidth - 10) / 2 : size.maxWidth;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final tile in tiles) SizedBox(width: width, child: tile)
            ],
          );
        },
      );
}

class SellerActionTile extends StatelessWidget {
  const SellerActionTile(
      {required this.icon,
      required this.title,
      required this.detail,
      required this.onTap,
      this.highlight = false,
      super.key});

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          color: highlight ? brandTint : Colors.white,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: cardBorder)),
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 128),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                              color: highlight ? Colors.white : brandTint,
                              borderRadius: BorderRadius.circular(10)),
                          child: Padding(
                              padding: const EdgeInsets.all(7),
                              child: Icon(icon, size: 22, color: brandGreen)),
                        ),
                        const Icon(Icons.arrow_forward,
                            size: 18, color: brandGreen),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(title,
                        style: const TextStyle(
                            fontSize: 18,
                            height: 1.15,
                            fontWeight: FontWeight.w800,
                            color: ink)),
                    const SizedBox(height: 3),
                    Text(detail,
                        style: const TextStyle(
                            fontSize: 13, height: 1.3, color: muted)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
