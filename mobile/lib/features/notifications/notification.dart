import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../auth/session.dart';

class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.entityId,
    required this.readAt,
    required this.createdAt,
  });

  final String id;
  final String kind;
  final String title;
  final String body;
  final String? entityId;
  final String? readAt;
  final String createdAt;

  bool get unread => readAt == null;

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    return AppNotification(
      id: jsonString(json['id']),
      kind: jsonString(json['kind']),
      title: jsonString(json['title']),
      body: jsonString(json['body']),
      entityId: jsonNullableString(json['entity_id']),
      readAt: jsonNullableString(json['read_at']),
      createdAt: jsonString(json['created_at']),
    );
  }
}

class NotificationsPage {
  const NotificationsPage({
    required this.unreadCount,
    required this.notifications,
  });

  final int unreadCount;
  final List<AppNotification> notifications;

  factory NotificationsPage.fromJson(Map<String, dynamic> json) {
    return NotificationsPage(
      unreadCount: jsonInt(json['unread_count']),
      notifications: jsonList(json['notifications'])
          .whereType<Map>()
          .map(
            (item) => AppNotification.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .toList(),
    );
  }
}

final notificationsProvider =
    FutureProvider.autoDispose<NotificationsPage>((ref) async {
  final insights = ref.watch(localStoreProvider).insights;
  return NotificationsPage.fromJson(await insights.notifications());
});

Future<void> markNotificationRead(WidgetRef ref, String id) async {
  await ref.read(localStoreProvider).insights.markRead(id);
  ref.invalidate(notificationsProvider);
}

Future<int> markAllNotificationsRead(WidgetRef ref) async {
  final updated = await ref.read(localStoreProvider).insights.markAllRead();
  ref.invalidate(notificationsProvider);
  return updated;
}

Future<void> refreshNotifications(WidgetRef ref) async {
  ref.invalidate(notificationsProvider);
  await ref.read(notificationsProvider.future);
}
