import 'dart:convert';
import 'dart:math';

import 'package:cryptography/dart.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/local_data_exception.dart';
import '../../core/storage/local_database.dart';
import '../../core/storage/storage_values.dart';
import 'account.dart';

final _usernamePattern = RegExp(r'^[a-zA-Z0-9_.-]{3,32}$');
final _pinPattern = RegExp(r'^[0-9]{4}$');
final _legacyPinPattern = RegExp(r'^[0-9]{6,12}$');
const _legacyPinVersion = 1;
const _fourDigitPinVersion = 2;
const _badCredentials = 'Incorrect username or PIN.';
const _incorrectCurrentPin = 'Incorrect current PIN.';
const _registrationClosed = 'A local account already exists on this device.';
const _legacySignInRequired =
    'Sign in with your existing PIN before upgrading it.';

const _accountV2Schema = [
  'ALTER TABLE profiles ADD COLUMN pin_version INTEGER NOT NULL '
      'DEFAULT $_legacyPinVersion CHECK (pin_version IN ($_legacyPinVersion, $_fourDigitPinVersion))',
  'ALTER TABLE profiles ADD COLUMN biometrics_enabled INTEGER NOT NULL '
      'DEFAULT 0 CHECK (biometrics_enabled IN (0, 1))',
  // Existing v1 databases may already have several profiles. Prevent future
  // inserts without changing those rows or relying on an in-memory check.
  '''CREATE TRIGGER profiles_single_account BEFORE INSERT ON profiles
    WHEN EXISTS (SELECT 1 FROM profiles)
    BEGIN
      SELECT RAISE(ABORT, '$_registrationClosed');
    END''',
];

String? usernameError(String? value) =>
    _usernamePattern.hasMatch(value?.trim() ?? '')
        ? null
        : 'Use 3–32 letters, numbers, dots, hyphens or underscores.';

String? pinError(String? value) =>
    _pinPattern.hasMatch(value ?? '') ? null : 'Use a four-digit PIN.';

String? signInPinError(String? value) =>
    pinError(value) == null || _legacyPinPattern.hasMatch(value ?? '')
        ? null
        : 'Use a four-digit PIN or your existing 6–12 digit PIN.';

class LocalAccountAccess {
  const LocalAccountAccess({
    required this.accountCount,
    this.username,
    this.businessName,
    this.mayUseLegacyPin = false,
    this.biometricsEnabled = false,
  });

  final int accountCount;
  final String? username;
  final String? businessName;
  final bool mayUseLegacyPin;
  final bool biometricsEnabled;
}

final class LocalProfile {
  const LocalProfile._(
    this.id,
    this.account, {
    required this.needsPinUpgrade,
    required this.biometricsEnabled,
    Object? legacyVerifier,
  }) : _legacyVerifier = legacyVerifier;

  final int id;
  final Account account;
  final bool needsPinUpgrade;
  final bool biometricsEnabled;
  // Only login can attach this proof, and only for a verified legacy row.
  final Object? _legacyVerifier;

  factory LocalProfile._fromRow(Row row, {Object? legacyVerifier}) {
    final legacy = _isLegacy(row);
    return LocalProfile._(
      row['id'] as int,
      Account(
        userName: row['username'] as String,
        role: 'Owner',
        businessName: row['business_name'] as String,
        location: row['location'] as String,
        category: row['category'] as String,
      ),
      needsPinUpgrade: legacy,
      biometricsEnabled: _isBiometricsEnabled(row),
      legacyVerifier: legacy ? legacyVerifier : null,
    );
  }
}

/// Stores device-local profiles. There is no authentication server or saved
/// session; each profile uses its own business database.
class LocalAccounts {
  LocalAccounts._(this._db, this._now);

  final Database _db;
  final DateTime Function() _now;
  final Object _legacyVerifier = Object();

  static Future<LocalAccounts> open(
    DatabaseFactory factory, {
    DateTime Function()? now,
  }) async =>
      LocalAccounts._(
        await openLocalDatabase(
          factory,
          'lipatrack_accounts.sqlite',
          const [
            '''CREATE TABLE profiles (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              username TEXT NOT NULL COLLATE NOCASE UNIQUE,
              business_name TEXT NOT NULL,
              location TEXT NOT NULL,
              category TEXT NOT NULL,
              pin_salt BLOB NOT NULL,
              pin_hash BLOB NOT NULL,
              failed_attempts INTEGER NOT NULL DEFAULT 0,
              locked_until INTEGER NOT NULL DEFAULT 0
            )''',
            ..._accountV2Schema,
          ],
          version: 2,
          onUpgrade: _upgradeAccountDatabase,
        ),
        now ?? DateTime.now,
      );

  Future<bool> hasAccounts() async =>
      (await _db.query('profiles', columns: ['id'], limit: 1)).isNotEmpty;

  Future<LocalAccountAccess> access() async {
    final rows = await _db.query(
      'profiles',
      columns: [
        'username',
        'business_name',
        'pin_version',
        'biometrics_enabled',
      ],
    );
    final sole = rows.length == 1 ? rows.single : null;
    return LocalAccountAccess(
      accountCount: rows.length,
      username: sole?['username'] as String?,
      businessName: sole?['business_name'] as String?,
      mayUseLegacyPin: rows.any(_isLegacy),
      biometricsEnabled: sole != null && _isBiometricsEnabled(sole),
    );
  }

  Future<void> close() => _db.close();

  Future<LocalProfile> register({
    required String username,
    required String pin,
    required String businessName,
    String location = '',
    String category = '',
  }) async {
    final error = usernameError(username) ?? pinError(pin);
    if (error != null) throw LocalDataException(error);
    if (await hasAccounts()) {
      throw const LocalDataException(_registrationClosed);
    }
    final fields = <String, Object?>{
      'username': username.trim(),
      'business_name': cleanText(businessName, field: 'your business name'),
      'location': cleanText(location, field: 'location', requiredValue: false),
      'category': cleanText(category, field: 'category', requiredValue: false),
      ...await _fourDigitPinFields(pin),
    };
    try {
      final id = await _db.insert('profiles', fields);
      return LocalProfile._fromRow({...fields, 'id': id});
    } on DatabaseException catch (error) {
      // The trigger also guards two registrations that both saw an empty DB.
      if (error.toString().contains(_registrationClosed)) {
        throw const LocalDataException(_registrationClosed);
      }
      rethrow;
    }
  }

  Future<LocalProfile> login(String username, String pin) async {
    if (usernameError(username) != null || signInPinError(pin) != null) {
      throw const LocalDataException(_badCredentials);
    }

    final profile = await _db.transaction((txn) async {
      final rows = await txn.query(
        'profiles',
        where: 'username = ?',
        whereArgs: [username.trim()],
        limit: 1,
      );
      if (rows.isEmpty || !await _verify(txn, rows.single, pin)) return null;
      return LocalProfile._fromRow(rows.single,
          legacyVerifier: _legacyVerifier);
    });
    // Throw outside the transaction so a failed attempt is committed.
    if (profile == null) throw const LocalDataException(_badCredentials);
    return profile;
  }

  Future<LocalProfile> loginWithPin(String pin) async {
    final saved = await access();
    if (saved.accountCount != 1 || saved.username == null) {
      throw const LocalDataException(_badCredentials);
    }
    return login(saved.username!, pin);
  }

  Future<LocalProfile> upgradePin(
      LocalProfile verifiedLegacy, String next) async {
    if (!identical(verifiedLegacy._legacyVerifier, _legacyVerifier)) {
      throw const LocalDataException(_legacySignInRequired);
    }
    final error = pinError(next);
    if (error != null) throw LocalDataException(error);
    final fields = await _fourDigitPinFields(next);
    return _db.transaction((txn) async {
      final changed = await txn.update(
        'profiles',
        fields,
        where: 'id = ? AND pin_version = ?',
        whereArgs: [verifiedLegacy.id, _legacyPinVersion],
      );
      if (changed != 1) throw const LocalDataException(_legacySignInRequired);
      return LocalProfile._fromRow(
          (await _profileById(txn, verifiedLegacy.id))!);
    });
  }

  Future<void> verifyCurrentPin(int profileId, String pin) async {
    final error = signInPinError(pin);
    if (error != null) throw LocalDataException(error);
    final verified = await _db.transaction((txn) async {
      final row = await _profileById(txn, profileId);
      return row != null && await _verify(txn, row, pin);
    });
    if (!verified) throw const LocalDataException(_incorrectCurrentPin);
  }

  Future<LocalProfile> changePin(
      int profileId, String current, String next) async {
    final error = signInPinError(current) ?? pinError(next);
    if (error != null) throw LocalDataException(error);
    final profile = await _db.transaction((txn) async {
      final row = await _profileById(txn, profileId);
      if (row == null || !await _verify(txn, row, current)) return null;
      final fields = await _fourDigitPinFields(next);
      await txn
          .update('profiles', fields, where: 'id = ?', whereArgs: [profileId]);
      return LocalProfile._fromRow({...row, ...fields});
    });
    if (profile == null) throw const LocalDataException(_incorrectCurrentPin);
    return profile;
  }

  /// The caller verifies the PIN and system prompt before enabling biometrics.
  Future<LocalProfile> setBiometrics(int profileId, bool enabled) =>
      _db.transaction((txn) async {
        final row = await _profileById(txn, profileId);
        if (row == null) throw const LocalDataException('Account not found.');
        if (enabled &&
            (_isLegacy(row) ||
                (await txn.query('profiles', columns: ['id'], limit: 2))
                        .length !=
                    1)) {
          throw const LocalDataException(
            'Biometrics require one local account with a four-digit PIN.',
          );
        }
        final fields = {'biometrics_enabled': enabled ? 1 : 0};
        await txn.update('profiles', fields,
            where: 'id = ?', whereArgs: [profileId]);
        return LocalProfile._fromRow({...row, ...fields});
      });

  /// Call only after the system has verified device-owner authentication.
  Future<LocalProfile?> biometricProfile() async {
    final rows = await _db.query('profiles', limit: 2);
    if (rows.length != 1 || !_isBiometricsEnabled(rows.single)) return null;
    return LocalProfile._fromRow(rows.single);
  }

  Future<Row?> _profileById(Transaction txn, int profileId) async {
    final rows =
        await txn.query('profiles', where: 'id = ?', whereArgs: [profileId]);
    return rows.isEmpty ? null : rows.single;
  }

  Future<bool> _verify(Transaction txn, Row row, String pin) async {
    final previous = row['failed_attempts'] as int;
    final remaining =
        (row['locked_until'] as int) - _now().millisecondsSinceEpoch;
    if (remaining > 0) {
      final seconds = (remaining + 999) ~/ 1000;
      throw LocalDataException(
          'Too many incorrect PINs. Try again in $seconds seconds.');
    }
    final pattern = _isLegacy(row) ? _legacyPinPattern : _pinPattern;
    final valid = pattern.hasMatch(pin) && await _matchesPin(row, pin);
    final failures = valid ? 0 : min(previous + 1, 10);
    final delay = failures < 5 ? 0 : min(30 * (1 << (failures - 5)), 600);
    await txn.update(
      'profiles',
      {
        'failed_attempts': failures,
        'locked_until':
            delay == 0 ? 0 : _now().millisecondsSinceEpoch + delay * 1000,
      },
      where: 'id = ?',
      whereArgs: [row['id']],
    );
    return valid;
  }
}

bool _isLegacy(Row row) => row['pin_version'] == _legacyPinVersion;

bool _isBiometricsEnabled(Row row) =>
    row['pin_version'] == _fourDigitPinVersion &&
    row['biometrics_enabled'] == 1;

Future<void> _upgradeAccountDatabase(
  Database db,
  int oldVersion,
  int newVersion,
) async {
  if (oldVersion != 1 || newVersion != 2) {
    throw StateError(
      'Cannot upgrade account database from v$oldVersion to v$newVersion.',
    );
  }
  final batch = db.batch();
  for (final sql in _accountV2Schema) {
    batch.execute(sql);
  }
  await batch.commit(noResult: true);
}

Future<Row> _fourDigitPinFields(String pin) async {
  final random = Random.secure();
  final salt =
      Uint8List.fromList(List.generate(16, (_) => random.nextInt(256)));
  return {
    'pin_version': _fourDigitPinVersion,
    'pin_salt': salt,
    'pin_hash': await compute(_derivePin, (pin, salt)),
    'biometrics_enabled': 0,
  };
}

Future<bool> _matchesPin(Row row, String pin) async {
  final actual = await compute(_derivePin, (pin, row['pin_salt'] as Uint8List));
  final expected = row['pin_hash'] as Uint8List;
  var mismatch = actual.length ^ expected.length;
  for (var i = 0; i < min(actual.length, expected.length); i++) {
    mismatch |= actual[i] ^ expected[i];
  }
  return mismatch == 0;
}

// Keep the v1 Argon2id parameters for existing hashes. Run the KDF off the main
// Flutter isolate so that relatively slow phones can keep rendering.
Future<Uint8List> _derivePin((String, Uint8List) input) async {
  final (pin, salt) = input;
  const kdf = DartArgon2id(
    parallelism: 1,
    memory: 19456,
    iterations: 2,
    hashLength: 32,
    maxIsolates: 1,
  );
  final hash =
      await kdf.deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: salt);
  return Uint8List.fromList(await hash.extractBytes());
}
