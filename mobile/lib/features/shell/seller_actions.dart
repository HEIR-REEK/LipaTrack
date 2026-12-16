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
              icon: Icons.person_add_alt_1_rounded,
              title: 'Add customer',
              detail: 'Save someone new',
              highlight: true,
              onTap: () => Navigator.of(context).push<Customer>(
                MaterialPageRoute(builder: (_) => const CustomerFormScreen()),
              ),
            ),
            SellerActionTile(
              icon: Icons.inventory_2_rounded,
              title: 'Lend an item',
              detail: 'Record what they take',
              onTap: () => _open(context, const BorrowItemScreen()),
            ),
            SellerActionTile(
              icon: Icons.payments_rounded,
              title: 'Lend money',
              detail: 'Keep a clear record',
              onTap: () => _open(context, const LendMoneyScreen()),
            ),
            SellerActionTile(
              icon: Icons.price_check_rounded,
              title: 'Record payment',
              detail: 'Update a customer balance',
              onTap: () => _open(context, const DebtsScreen(paymentMode: true)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Material(
          color: const Color(0xFFEDF3E7),
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _open(
              context,
              LendingScreen(accountRole: account.role, returnMode: true),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.assignment_return_rounded, color: brandGreen),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Record an item return', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                        SizedBox(height: 2),
                        Text('Update what has come back', style: TextStyle(color: muted, fontSize: 12)),
                      ],
                    ),
                  ),
                  const Icon(Icons.arrow_forward_rounded, color: brandGreen, size: 19),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

void _open(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

class ActionGrid extends StatelessWidget {
  const ActionGrid({required this.tiles, super.key});

  final List<SellerActionTile> tiles;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, size) {
          final twoColumns = size.maxWidth >= 318 &&
              MediaQuery.textScalerOf(context).scale(18) <= 24;
          final width = twoColumns ? (size.maxWidth - 11) / 2 : size.maxWidth;
          return Wrap(
            spacing: 11,
            runSpacing: 11,
            children: [for (final tile in tiles) SizedBox(width: width, child: tile)],
          );
        },
      );
}

class SellerActionTile extends StatelessWidget {
  const SellerActionTile({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
    this.highlight = false,
    super.key,
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final background = highlight
        ? brandDark
        : icon == Icons.inventory_2_rounded
            ? const Color(0xFFE4F1E9)
            : icon == Icons.payments_rounded
                ? const Color(0xFFF0F4D9)
                : const Color(0xFFFCEDE4);
    final foreground = highlight ? Colors.white : ink;
    final iconColor = highlight ? accentLime : brandGreen;

    return Semantics(
      button: true,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(21),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 139),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(15, 14, 14, 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: highlight
                              ? Colors.white.withValues(alpha: .12)
                              : Colors.white.withValues(alpha: .78),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(icon, color: iconColor, size: 21),
                      ),
                      const Spacer(),
                      Icon(Icons.arrow_outward_rounded, color: highlight ? Colors.white70 : brandGreen, size: 17),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: foreground, fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: -.25),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: highlight ? const Color(0xFFC9DDD3) : muted, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
