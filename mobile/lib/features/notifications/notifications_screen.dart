import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/ui.dart';
import '../auth/session.dart';
import '../debts/debt_detail_screen.dart';
import '../inventory/inventory_screen.dart';
import '../lending/lending_screen.dart';
import '../sales/sales_history_screen.dart';
import 'notification.dart';

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  IconData _icon(String kind) => switch (kind) {
        'LOW_STOCK' => Icons.inventory_2_outlined,
        'OVERDUE_DEBT' => Icons.schedule,
        'OVERDUE_BORROWING' => Icons.outbond_outlined,
        'NEW_REPAYMENT' => Icons.payments_outlined,
        'DAILY_SUMMARY' => Icons.bar_chart,
        _ => Icons.notifications_outlined,
      };

  Color _tone(String kind) => switch (kind) {
        'LOW_STOCK' ||
        'OVERDUE_DEBT' ||
        'OVERDUE_BORROWING' =>
          const Color(0xFFA33228),
        'NEW_REPAYMENT' => const Color(0xFF00684E),
        _ => const Color(0xFF274E8A),
      };

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    AppNotification notification,
    String role,
  ) async {
    try {
      if (notification.unread) {
        await markNotificationRead(ref, notification.id);
      }
    } catch (_) {
      // Navigation should still work if marking read fails.
    }
    if (!context.mounted) return;
    switch (notification.kind) {
      case 'OVERDUE_DEBT' || 'NEW_REPAYMENT':
        if (notification.entityId != null) {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => DebtDetailScreen(debtId: notification.entityId!),
            ),
          );
        }
      case 'OVERDUE_BORROWING':
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => LendingScreen(accountRole: role, initialTab: 1),
          ),
        );
      case 'LOW_STOCK':
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                InventoryScreen(accountRole: role, openLowStock: true),
          ),
        );
      case 'DAILY_SUMMARY':
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const SalesHistoryScreen()),
        );
    }
    ref.invalidate(notificationsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(notificationsProvider);
    final account = ref.watch(signedInAccountProvider);
    final role = account?.role ?? '';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Alerts'),
        actions: [
          IconButton(
            tooltip: 'Check for new alerts',
            onPressed: () async {
              try {
                await refreshNotifications(ref);
                if (context.mounted) {
                  showMessageSnack(context, 'Alerts refreshed');
                }
              } catch (error) {
                if (context.mounted) showErrorSnack(context, error);
              }
            },
            icon: const Icon(Icons.sync),
          ),
          IconButton(
            tooltip: 'Mark all as read',
            onPressed: async.valueOrNull == null
                ? null
                : () async {
                    try {
                      final updated = await markAllNotificationsRead(ref);
                      if (context.mounted) {
                        showMessageSnack(
                          context,
                          updated == 0
                              ? 'No unread notifications'
                              : '$updated marked as read',
                        );
                      }
                    } catch (error) {
                      if (context.mounted) showErrorSnack(context, error);
                    }
                  },
            icon: const Icon(Icons.done_all),
          ),
        ],
      ),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(notificationsProvider),
        builder: (page) {
          if (page.notifications.isEmpty) {
            return const EmptyState(
              icon: Icons.notifications_none,
              title: 'No alerts yet',
              message:
                  'See when stock is low, payments are late, or items need to come back.',
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(notificationsProvider);
              await ref.read(notificationsProvider.future);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                if (page.unreadCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      '${page.unreadCount} unread',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF637184),
                      ),
                    ),
                  ),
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
                      for (var i = 0; i < page.notifications.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        _NotificationRow(
                          notification: page.notifications[i],
                          icon: _icon(page.notifications[i].kind),
                          color: _tone(page.notifications[i].kind),
                          onTap: () => _open(
                            context,
                            ref,
                            page.notifications[i],
                            role,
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

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({
    required this.notification,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final AppNotification notification;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.12),
            foregroundColor: color,
            child: Icon(icon, size: 19),
          ),
          if (notification.unread)
            Positioned(
              top: -1,
              right: -1,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: const Color(0xFF008561),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
              ),
            ),
        ],
      ),
      title: Text(
        notification.title,
        style: TextStyle(
          fontWeight: notification.unread ? FontWeight.w800 : FontWeight.w600,
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(notification.body),
            const SizedBox(height: 3),
            Text(
              formatDate(notification.createdAt),
              style: const TextStyle(
                fontSize: 11,
                color: Color(0xFF637184),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
