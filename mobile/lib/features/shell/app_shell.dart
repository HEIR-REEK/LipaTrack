import 'package:material_ui/material_ui.dart';

import '../auth/account.dart';
import '../customers/customers_screen.dart';
import '../dashboard/dashboard_screen.dart';
import 'add_transaction_screen.dart';
import 'more_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({required this.account, super.key});

  final Account account;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      DashboardScreen(account: widget.account),
      CustomersScreen(canView: widget.account.canSell),
      AddTransactionScreen(account: widget.account),
      MoreScreen(account: widget.account),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (index) => setState(() => _index = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'Customers',
          ),
          NavigationDestination(
            icon: Icon(Icons.add_circle_outline),
            selectedIcon: Icon(Icons.add_circle),
            label: 'Add',
          ),
          NavigationDestination(
            icon: Icon(Icons.more_horiz),
            label: 'More',
          ),
        ],
      ),
    );
  }
}
