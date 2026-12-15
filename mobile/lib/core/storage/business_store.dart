import 'package:sqflite/sqflite.dart';

import 'insights_store.dart';
import 'inventory_store.dart';
import 'ledger_store.dart';
import 'lending_store.dart';
import 'local_database.dart';
import 'report_store.dart';

/// A profile can only read and write its own business file. Feature stores use
/// one connection, so operations such as checkout can update several tables in
/// the same transaction.
class BusinessStore {
  BusinessStore._(this._db, this._now);

  final Database _db;
  final DateTime Function() _now;

  late final inventory = InventoryStore(_db, _now);
  late final ledger = LedgerStore(_db, inventory, _now);
  late final lending = LendingStore(_db, _now);
  late final reports = ReportStore(_db, _now);
  late final insights = InsightsStore(_db, _now);

  static Future<BusinessStore> open(
    DatabaseFactory factory,
    int profileId, {
    DateTime Function()? now,
  }) async =>
      BusinessStore._(
        await openLocalDatabase(
          factory,
          'lipatrack_business_$profileId.sqlite',
          const [
            ...inventorySchema,
            ...ledgerSchema,
            ...lendingSchema,
            ...insightsSchema,
          ],
          version: 2,
          onUpgrade: _upgradeBusinessDatabase,
        ),
        now ?? DateTime.now,
      );

  Future<void> close() => _db.close();
}

Future<void> _upgradeBusinessDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion != 1 || newVersion != 2) {
    throw StateError(
        'Cannot upgrade business database from v$oldVersion to v$newVersion.');
  }

  // sqflite runs onUpgrade and the version change in one transaction. With
  // foreign keys on, SQLite updates the old child tables' references on rename.
  final batch = db.batch();
  batch.execute('ALTER TABLE debts RENAME TO debts_v1');
  batch.execute('ALTER TABLE payments RENAME TO payments_v1');
  batch.execute('ALTER TABLE notifications RENAME TO notifications_v1');

  // Index names are database-wide and renaming a table keeps its indexes.
  for (final index in const [
    'debts_history',
    'debts_customer_history',
    'payments_debt_history',
    'payments_history',
    'notifications_unread',
  ]) {
    batch.execute('DROP INDEX IF EXISTS $index');
  }
  for (final sql in const [...debtLedgerSchema, ...insightsSchema]) {
    batch.execute(sql);
  }
  batch.execute('''
    INSERT INTO debts (id, sale_id, customer_id, original_cents, paid_cents, created_at)
    SELECT id, sale_id, customer_id, original_cents, paid_cents, created_at FROM debts_v1
  ''');
  batch.execute('''
    INSERT INTO payments (id, debt_id, amount_cents, method, reference, verification, paid_at, request_key)
    SELECT id, debt_id, amount_cents, method, reference, verification, paid_at, request_key FROM payments_v1
  ''');
  batch.execute('''
    INSERT INTO notifications (id, kind, title, body, entity_id, payment_id, dedupe_key, created_at, read_at)
    SELECT id, kind, title, body, entity_id, payment_id, dedupe_key, created_at, read_at FROM notifications_v1
  ''');

  // The copied rows are FK-checked in the new tables; drop old children first.
  batch.execute('DROP TABLE notifications_v1');
  batch.execute('DROP TABLE payments_v1');
  batch.execute('DROP TABLE debts_v1');
  await batch.commit(noResult: true);
}
