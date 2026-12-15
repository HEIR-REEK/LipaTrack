import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

/// Each database has its own schema version. Add explicit onUpgrade migrations
/// when changing an existing schema; never replace a device's database.
Future<Database> openLocalDatabase(
  DatabaseFactory factory,
  String filename,
  List<String> schema, {
  int version = 1,
  OnDatabaseVersionChangeFn? onUpgrade,
}) async {
  return factory.openDatabase(
    path.join(await factory.getDatabasesPath(), filename),
    options: OpenDatabaseOptions(
      version: version,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onUpgrade: onUpgrade,
      onDowngrade: (_, oldVersion, newVersion) => throw StateError(
        'Cannot downgrade local database from v$oldVersion to v$newVersion.',
      ),
      onCreate: (db, version) async {
        final batch = db.batch();
        for (final sql in schema) {
          batch.execute(sql);
        }
        await batch.commit(noResult: true);
      },
    ),
  );
}
