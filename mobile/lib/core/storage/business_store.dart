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
          version: 3,
          onUpgrade: _upgradeBusinessDatabase,
        ),
        now ?? DateTime.now,
      );

  Future<void> close() => _db.close();
}

Future<void> _upgradeBusinessDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 1 || newVersion > 3) {
    throw StateError(
        'Cannot upgrade business database from v$oldVersion to v$newVersion.');
  }

  if (oldVersion < 2) await _upgradeBusinessDatabaseV1To2(db);
  if (oldVersion < 3 && newVersion >= 3) {
    await _upgradeBusinessDatabaseV2To3(db);
  }
}

Future<void> _upgradeBusinessDatabaseV1To2(Database db) async {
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

Future<void> _upgradeBusinessDatabaseV2To3(Database db) async {
  const scale = 1000000;
  const maxQuantityMicros = 2147483647000000;
  await db.execute(
    'ALTER TABLE lending_items ADD COLUMN total_micros INTEGER NOT NULL '
    'DEFAULT $scale CHECK(total_micros BETWEEN 1 AND $maxQuantityMicros)',
  );
  await db.execute(
    'ALTER TABLE lending_items ADD COLUMN available_micros INTEGER NOT NULL '
    'DEFAULT 0 CHECK(available_micros BETWEEN 0 AND $maxQuantityMicros)',
  );
  await db.execute(
    "ALTER TABLE lending_items ADD COLUMN unit TEXT NOT NULL DEFAULT 'item'",
  );
  await db.execute(
    'ALTER TABLE lending_items ADD COLUMN unit_price_cents INTEGER NOT NULL '
    'DEFAULT 0 CHECK(unit_price_cents BETWEEN 0 AND 999999999999999)',
  );
  await db.execute(
    'UPDATE lending_items SET total_micros = total * $scale, '
    'available_micros = available * $scale',
  );

  await db.execute(
    'ALTER TABLE borrowings ADD COLUMN quantity_micros INTEGER NOT NULL '
    'DEFAULT $scale CHECK(quantity_micros BETWEEN 1 AND $maxQuantityMicros)',
  );
  await db.execute(
    "ALTER TABLE borrowings ADD COLUMN unit TEXT NOT NULL DEFAULT 'item'",
  );
  await db.execute(
    'ALTER TABLE borrowings ADD COLUMN unit_price_cents INTEGER NOT NULL '
    'DEFAULT 0 CHECK(unit_price_cents BETWEEN 0 AND 999999999999999)',
  );
  await db.execute(
    'ALTER TABLE borrowings ADD COLUMN amount_cents INTEGER NOT NULL '
    'DEFAULT 0 CHECK(amount_cents BETWEEN 0 AND 999999999999999)',
  );
  await db.execute(
    'UPDATE borrowings SET quantity_micros = quantity * $scale',
  );

  await db.execute(
    'ALTER TABLE item_returns ADD COLUMN quantity_micros INTEGER NOT NULL '
    'DEFAULT $scale CHECK(quantity_micros BETWEEN 1 AND $maxQuantityMicros)',
  );
  await db.execute(
    'UPDATE item_returns SET quantity_micros = quantity * $scale',
  );
}
