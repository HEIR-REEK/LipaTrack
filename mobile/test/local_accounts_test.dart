import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lipatrack_mobile/core/local_data_exception.dart';
import 'package:lipatrack_mobile/core/storage/business_store.dart';
import 'package:lipatrack_mobile/features/auth/local_accounts.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

typedef Row = Map<String, Object?>;

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late DatabaseFactory factory;
  late String accountsPath;
  late DateTime now;
  LocalAccounts? openedAccounts;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('lipa-accounts-');
    factory = createDatabaseFactoryFfi();
    await factory.setDatabasesPath(directory.path);
    accountsPath = path.join(directory.path, 'lipatrack_accounts.sqlite');
    now = DateTime.utc(2026, 12, 15);
  });

  Future<void> closeAccounts() async {
    final accounts = openedAccounts;
    openedAccounts = null;
    await accounts?.close();
  }

  tearDown(() async {
    await closeAccounts();
    await directory.delete(recursive: true);
  });

  Future<LocalAccounts> openAccounts() async {
    await closeAccounts();
    return openedAccounts = await LocalAccounts.open(factory, now: () => now);
  }

  Future<void> seedLegacy(List<Row> rows) async {
    final db = await factory.openDatabase(
      accountsPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => db.execute(_v1Profiles),
      ),
    );
    try {
      for (final row in rows) {
        await db.insert('profiles', row);
      }
    } finally {
      await db.close();
    }
  }

  Future<T> withAccountDb<T>(Future<T> Function(Database) read) async {
    final db = await factory.openDatabase(
      accountsPath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      return await read(db);
    } finally {
      await db.close();
    }
  }

  Future<T> withBusiness<T>(
      int id, Future<T> Function(BusinessStore) use) async {
    final business = await BusinessStore.open(factory, id, now: () => now);
    try {
      return await use(business);
    } finally {
      await business.close();
    }
  }

  Future<void> expectAccess(
    LocalAccounts accounts, {
    required int count,
    String? username,
    String? businessName,
    bool legacy = false,
    bool biometrics = false,
  }) async {
    final access = await accounts.access();
    expect(access.accountCount, count);
    expect(access.username, username);
    if (businessName != null) expect(access.businessName, businessName);
    expect(access.mayUseLegacyPin, legacy);
    expect(access.biometricsEnabled, biometrics);
  }

  final rejected = throwsA(isA<LocalDataException>());
  Matcher accountExists() => throwsA(
        isA<LocalDataException>().having(
          (error) => error.message,
          'message',
          contains('already exists'),
        ),
      );
  Matcher cooldown(int seconds) => throwsA(
        isA<LocalDataException>().having(
          (error) => error.message,
          'message',
          contains('Try again in $seconds seconds'),
        ),
      );

  test('new and sign-in PIN validators distinguish four digits and legacy PINs',
      () {
    for (final pin in ['0000', '0846', '9999']) {
      expect(pinError(pin), isNull);
      expect(signInPinError(pin), isNull);
    }
    for (final pin in [_legacyPin, _otherLegacyPin]) {
      expect(pinError(pin), isNotNull);
      expect(signInPinError(pin), isNull);
    }
    for (final pin in [
      null,
      '',
      '012',
      '01234',
      '1234567890123',
      '012a',
      '١٢٣٤',
      '１２３４',
      ' 1234',
      '1234\n',
      '123456\n'
    ]) {
      expect(pinError(pin), isNotNull, reason: jsonEncode(pin));
      expect(signInPinError(pin), isNotNull, reason: jsonEncode(pin));
    }
  });

  test('fresh profile uses a hashed four-digit PIN and survives reopening',
      () async {
    var accounts = await openAccounts();
    expect(await accounts.hasAccounts(), isFalse);
    await expectAccess(accounts, count: 0);
    expect(await accounts.biometricProfile(), isNull);
    await expectLater(
      accounts.register(
          username: 'Shop.One', pin: _legacyPin, businessName: 'Shop'),
      rejected,
    );
    final first = await accounts.register(
      username: ' Shop.One ',
      pin: '0846',
      businessName: 'Example shop',
    );
    expect(first.account.userName, 'Shop.One');
    expect(first.needsPinUpgrade, isFalse);
    expect(first.biometricsEnabled, isFalse);
    await closeAccounts();

    await withAccountDb((db) async {
      expect(await db.getVersion(), 2);
      final row = (await db.query('profiles')).single;
      expect(row.keys, isNot(contains('pin')));
      expect(row['pin_salt'],
          isA<Uint8List>().having((salt) => salt.length, 'length', 16));
      expect(row['pin_hash'],
          isA<Uint8List>().having((hash) => hash.length, 'length', 32));
      expect(row.values, isNot(contains('0846')));
    });

    accounts = await openAccounts();
    expect(await accounts.hasAccounts(), isTrue);
    await expectAccess(
      accounts,
      count: 1,
      username: 'Shop.One',
      businessName: 'Example shop',
    );
    final signedIn = await accounts.login(' SHOP.ONE ', '0846');
    expect(signedIn.id, first.id);
    expect(signedIn.account.businessName, 'Example shop');
    expect((await accounts.loginWithPin('0846')).id, first.id);
    expect(signedIn.needsPinUpgrade, isFalse);
  });

  test(
      'a different username cannot create another account or modify business data',
      () async {
    final accounts = await openAccounts();
    final original = await accounts.register(
      username: 'shop.one',
      pin: '0846',
      businessName: 'Original shop',
    );
    final (customer, products) =
        await withBusiness(original.id, (business) async {
      final customer =
          await business.ledger.saveCustomer(name: 'Sample customer');
      await business.inventory.createProduct(
        details: {
          'name': 'Notebook',
          'category': 'Stationery',
          'price': '20.00',
          'cost': '10.00',
          'threshold': '1',
        },
        unit: 'piece',
        quantity: '5',
      );
      return (customer, (await business.inventory.read())['products']);
    });

    await expectLater(
      accounts.register(
          username: 'different', pin: '9912', businessName: 'Another shop'),
      accountExists(),
    );
    await expectLater(accounts.loginWithPin('9912'), rejected);
    await expectAccess(
      accounts,
      count: 1,
      username: 'shop.one',
      businessName: 'Original shop',
    );
    final signedIn = await accounts.login('shop.one', '0846');
    expect(signedIn.id, original.id);
    expect(signedIn.account.businessName, 'Original shop');
    await withBusiness(signedIn.id, (business) async {
      expect(await business.ledger.listCustomers(), [customer]);
      expect((await business.inventory.read())['products'], products);
    });
  });

  test('only one concurrent initial registration wins, enforced in SQLite',
      () async {
    final accounts = await openAccounts();
    Future<LocalProfile?> register(String username) async {
      try {
        return await accounts.register(
            username: username, pin: '0042', businessName: username);
      } on LocalDataException catch (error) {
        expect(error.message, contains('already exists'));
        return null;
      }
    }

    final results = await Future.wait([register('owner1'), register('owner2')]);
    final winner = results.whereType<LocalProfile>().single;
    await expectAccess(accounts, count: 1, username: winner.account.userName);
    expect(
        (await accounts.login(winner.account.userName, '0042')).id, winner.id);

    // A separate connection cannot bypass the single-account rule.
    await withAccountDb((db) async {
      final original = (await db.query('profiles')).single;
      final extra = {...original, 'username': 'owner3'}..remove('id');
      await expectLater(
          db.insert('profiles', extra), throwsA(isA<DatabaseException>()));
      expect(await db.query('profiles'), [original]);
    });
  });

  test(
      'additive v1 migration and one PIN upgrade keep both profiles and business files',
      () async {
    final firstRow = _legacyOwner();
    final secondRow = _otherLegacyOwner();
    await seedLegacy([firstRow, secondRow]);
    final id = firstRow['id'] as int;
    final otherId = secondRow['id'] as int;
    final firstCustomer = await withBusiness(
        id,
        (business) =>
            business.ledger.saveCustomer(name: 'First sample customer'));
    final otherCustomer = await withBusiness(
        otherId,
        (business) =>
            business.ledger.saveCustomer(name: 'Other sample customer'));

    var accounts = await openAccounts();
    await expectAccess(accounts, count: 2, legacy: true);
    expect(await accounts.biometricProfile(), isNull);
    await expectLater(
      accounts.register(
          username: 'third', pin: '4141', businessName: 'Third shop'),
      accountExists(),
    );
    await withAccountDb((db) async {
      expect(await db.getVersion(), 2);
      expect(await db.query('profiles', orderBy: 'id'), [
        for (final row in [firstRow, secondRow])
          {
            ...row,
            'failed_attempts': 0,
            'locked_until': 0,
            'pin_version': 1,
            'biometrics_enabled': 0
          },
      ]);
    });

    await expectLater(accounts.setBiometrics(id, true), rejected);
    final unverified = await accounts.setBiometrics(id, false);
    expect(unverified.needsPinUpgrade, isTrue);
    await expectLater(accounts.upgradePin(unverified, '0010'), rejected);
    final previousSession = await accounts.login('OLD.SHOP', _legacyPin);
    expect(previousSession.id, id);
    expect(previousSession.needsPinUpgrade, isTrue);
    expect(previousSession.biometricsEnabled, isFalse);

    accounts = await openAccounts();
    await expectLater(accounts.upgradePin(previousSession, '0010'), rejected);
    final verified = await accounts.login('old.shop', _legacyPin);
    await expectLater(accounts.upgradePin(verified, _legacyPin), rejected);
    final upgraded = await accounts.upgradePin(verified, '0010');
    expect(upgraded.id, id);
    expect(upgraded.account.businessName, firstRow['business_name']);
    expect(upgraded.needsPinUpgrade, isFalse);
    expect(upgraded.biometricsEnabled, isFalse);
    await expectLater(accounts.upgradePin(verified, '2222'), rejected);
    await expectLater(accounts.setBiometrics(id, true), rejected);
    await expectAccess(accounts, count: 2, legacy: true);
    await withAccountDb((db) async {
      final rows = await db.query('profiles', orderBy: 'id');
      expect(rows.first['pin_salt'], isNot(equals(firstRow['pin_salt'])));
      expect(rows.first['pin_hash'], isNot(equals(firstRow['pin_hash'])));
      expect(rows.last['pin_salt'], secondRow['pin_salt']);
      expect(rows.last['pin_hash'], secondRow['pin_hash']);
    });

    accounts = await openAccounts();
    await expectLater(accounts.login('old.shop', _legacyPin), rejected);
    final signedIn = await accounts.login('old.shop', '0010');
    final other = await accounts.login('old.other', _otherLegacyPin);
    expect(signedIn.id, id);
    expect(other.id, otherId);
    expect(other.needsPinUpgrade, isTrue);
    await withBusiness(signedIn.id, (business) async {
      expect(await business.ledger.listCustomers(), [firstCustomer]);
    });
    await withBusiness(other.id, (business) async {
      expect(await business.ledger.listCustomers(), [otherCustomer]);
    });
  });

  test(
      'v1 cooldown survives the migration and changePin accepts legacy current PIN',
      () async {
    final row = _legacyOwner();
    final id = row['id'] as int;
    await seedLegacy([
      {
        ...row,
        'failed_attempts': 5,
        'locked_until':
            now.add(const Duration(seconds: 30)).millisecondsSinceEpoch
      },
    ]);
    final accounts = await openAccounts();
    await expectAccess(accounts, count: 1, username: 'old.shop', legacy: true);
    await expectLater(accounts.login('old.shop', _legacyPin), cooldown(30));
    await expectLater(accounts.changePin(id, _legacyPin, '0420'), cooldown(30));
    now = now.add(const Duration(seconds: 30));
    final changed = await accounts.changePin(id, _legacyPin, '0420');
    expect(changed.id, id);
    expect(changed.needsPinUpgrade, isFalse);
    await expectAccess(accounts, count: 1, username: 'old.shop');
    expect((await accounts.login('old.shop', '0420')).id, id);
  });

  test(
      'failed attempts from login, verification and PIN change share a persisted cooldown',
      () async {
    var accounts = await openAccounts();
    final profile = await accounts.register(
        username: 'owner', pin: '0846', businessName: 'Shop');
    for (var i = 0; i < 3; i++) {
      await expectLater(accounts.login('owner', '1284'), rejected);
    }
    await expectLater(accounts.verifyCurrentPin(profile.id, '1284'), rejected);
    await expectLater(accounts.changePin(profile.id, '1284', '9999'), rejected);
    accounts = await openAccounts();
    await expectLater(accounts.login('owner', '0846'), cooldown(30));
    await expectLater(
        accounts.verifyCurrentPin(profile.id, '0846'), cooldown(30));
    now = now.add(const Duration(seconds: 30));
    expect((await accounts.login('owner', '0846')).id, profile.id);
    await expectLater(accounts.login('owner', '1284'), rejected);
    expect((await accounts.login('owner', '0846')).id, profile.id);
  });

  test('biometric opt-in is optional, persisted, and cleared by PIN change',
      () async {
    var accounts = await openAccounts();
    final profile = await accounts.register(
        username: 'owner', pin: '0846', businessName: 'Shop');
    expect(await accounts.biometricProfile(), isNull);
    await accounts.verifyCurrentPin(profile.id, '0846');
    expect((await accounts.setBiometrics(profile.id, true)).biometricsEnabled,
        isTrue);
    accounts = await openAccounts();
    await expectAccess(accounts, count: 1, username: 'owner', biometrics: true);
    final biometric = await accounts.biometricProfile();
    expect(biometric?.id, profile.id);
    expect(biometric?.biometricsEnabled, isTrue);
    expect(biometric?.needsPinUpgrade, isFalse);

    expect((await accounts.setBiometrics(profile.id, false)).biometricsEnabled,
        isFalse);
    accounts = await openAccounts();
    expect(await accounts.biometricProfile(), isNull);
    await accounts.verifyCurrentPin(profile.id, '0846');
    await accounts.setBiometrics(profile.id, true);
    final changed = await accounts.changePin(profile.id, '0846', '0037');
    expect(changed.id, profile.id);
    expect(changed.biometricsEnabled, isFalse);
    accounts = await openAccounts();
    await expectAccess(accounts, count: 1, username: 'owner');
    expect(await accounts.biometricProfile(), isNull);
    await expectLater(accounts.login('owner', '0846'), rejected);
    expect((await accounts.login('owner', '0037')).id, profile.id);
  });
}

const _v1Profiles = '''CREATE TABLE profiles (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  username TEXT NOT NULL COLLATE NOCASE UNIQUE,
  business_name TEXT NOT NULL,
  location TEXT NOT NULL,
  category TEXT NOT NULL,
  pin_salt BLOB NOT NULL,
  pin_hash BLOB NOT NULL,
  failed_attempts INTEGER NOT NULL DEFAULT 0,
  locked_until INTEGER NOT NULL DEFAULT 0
)''';

// Fake PINs and fixed Argon2id test vectors generated independently with the
// v1 parameters (19,456 KiB, 2 iterations, 1 lane, 32 output bytes).
const _legacyPin = '084627';
const _otherLegacyPin = '001284731026';

Row _legacyOwner() => {
      'id': 41,
      'username': 'old.shop',
      'business_name': 'Original shop',
      'location': 'Sample location',
      'category': 'Retail',
      'pin_salt': base64Decode('AAECAwQFBgcICQoLDA0ODw=='),
      'pin_hash': base64Decode('KsRlEiKXqzNKLmtkwbVKcRZsacHnWG8KOuRABrKstNs='),
    };

Row _otherLegacyOwner() => {
      'id': 73,
      'username': 'old.other',
      'business_name': 'Other original shop',
      'location': '',
      'category': '',
      'pin_salt': base64Decode('EBESExQVFhcYGRobHB0eHw=='),
      'pin_hash': base64Decode('mNYSsA65o5DvzaN1nObA7fJaSqOC8AyKsln86M5q+/g='),
    };
