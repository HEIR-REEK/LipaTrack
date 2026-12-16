import 'package:material_ui/material_ui.dart';

import '../../core/ui.dart';
import '../../theme.dart';
import '../auth/account.dart';
import '../inventory/inventory_screen.dart';
import '../sales/checkout_screen.dart';
import 'seller_actions.dart';

class AddTransactionScreen extends StatelessWidget {
  const AddTransactionScreen({required this.account, super.key});

  final Account account;

  void _open(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add a record')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          const Text(
            'What happened?',
            style: TextStyle(fontSize: 28, height: 1.2, fontWeight: FontWeight.w800, color: ink),
          ),
          const SizedBox(height: 4),
          const Text('Choose what to write down.', style: TextStyle(color: muted)),
          const SizedBox(height: 20),
          if (account.canSell) ...[
            SellerActions(account: account),
            const SizedBox(height: 24),
            const SectionTitle('Sell something'),
            const SizedBox(height: 10),
            ActionGrid(tiles: [
              SellerActionTile(
                icon: Icons.shopping_basket_outlined,
                title: 'Sell and get paid now',
                detail: 'The customer pays in full',
                onTap: () => _open(context, CheckoutScreen(saleType: 'CASH', canDiscount: account.isManager)),
              ),
              SellerActionTile(
                icon: Icons.schedule_outlined,
                title: 'Sell with payment later',
                detail: 'The customer still owes you',
                onTap: () => _open(context, CheckoutScreen(saleType: 'CREDIT', canDiscount: account.isManager)),
              ),
            ]),
          ],
          if (account.canManageStock) ...[
            if (account.canSell) const SizedBox(height: 24),
            const SectionTitle('Product catalog'),
            const SizedBox(height: 10),
            ActionGrid(tiles: [
              SellerActionTile(
                icon: Icons.sell_outlined,
                title: 'Manage products',
                detail: 'Set selling prices and measurements',
                onTap: () => _open(context, InventoryScreen(accountRole: account.role)),
              ),
            ]),
          ],
          if (!account.canManageStock && !account.canSell)
            const EmptyState(
              icon: Icons.lock_outline,
              title: 'No available actions',
              message: 'Ask an owner to review what you can access.',
            ),
        ],
      ),
    );
  }
}
