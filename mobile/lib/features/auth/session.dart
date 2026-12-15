import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/local_data_exception.dart';
import '../../core/storage/business_store.dart';
import 'account.dart';
import 'local_accounts.dart';

sealed class SessionState {
  const SessionState();
}

class SessionLoading extends SessionState {
  const SessionLoading();
}

class SessionSignedOut extends SessionState {
  const SessionSignedOut({required this.hasAccounts});

  final bool hasAccounts;
}

class SessionUnavailable extends SessionState {
  const SessionUnavailable();
}

class SessionSignedIn extends SessionState {
  const SessionSignedIn(this.profile, this.store);

  final LocalProfile profile;
  final BusinessStore store;
  Account get account => profile.account;
}

final localDatabaseFactoryProvider =
    Provider<DatabaseFactory>((ref) => databaseFactory);
final sessionProvider = NotifierProvider<SessionController, SessionState>(
  SessionController.new,
);

final signedInAccountProvider = Provider<Account?>((ref) {
  final session = ref.watch(sessionProvider);
  return session is SessionSignedIn ? session.account : null;
});

final localStoreProvider = Provider<BusinessStore>((ref) {
  final session = ref.watch(sessionProvider);
  if (session is SessionSignedIn) return session.store;
  throw const LocalDataException('Sign in to access your business data.');
});

class SessionController extends Notifier<SessionState> {
  LocalAccounts? _accounts;
  BusinessStore? _store;
  bool _disposed = false;
  bool _opening = false;

  DatabaseFactory get _factory => ref.read(localDatabaseFactoryProvider);

  @override
  SessionState build() {
    ref.onDispose(() {
      _disposed = true;
      final accounts = _accounts;
      final store = _store;
      if (accounts != null) unawaited(accounts.close());
      if (store != null) unawaited(store.close());
    });
    Future.microtask(checkDevice);
    return const SessionLoading();
  }

  Future<void> checkDevice() async {
    if (_disposed) return;
    state = const SessionLoading();
    try {
      final accounts = _accounts ?? await LocalAccounts.open(_factory);
      if (_disposed) {
        await accounts.close();
        return;
      }
      _accounts = accounts;
      final hasAccounts = await accounts.hasAccounts();
      if (!_disposed) state = SessionSignedOut(hasAccounts: hasAccounts);
    } catch (_) {
      if (!_disposed) state = const SessionUnavailable();
    }
  }

  Future<void> login(String username, String pin) =>
      _signIn((accounts) => accounts.login(username, pin));

  Future<void> register({
    required String username,
    required String pin,
    required String businessName,
    String location = '',
    String category = '',
  }) =>
      _signIn((accounts) => accounts.register(
            username: username,
            pin: pin,
            businessName: businessName,
            location: location,
            category: category,
          ));

  Future<void> _signIn(
      Future<LocalProfile> Function(LocalAccounts) verify) async {
    final accounts = _accounts;
    if (accounts == null || state is! SessionSignedOut || _opening) return;
    _opening = true;
    try {
      final profile = await verify(accounts);
      if (_disposed) return;
      final store = await BusinessStore.open(_factory, profile.id);
      if (_disposed) {
        await store.close();
        return;
      }
      _store = store;
      state = SessionSignedIn(profile, store);
    } finally {
      _opening = false;
    }
  }

  Future<void> changePin(String current, String next) async {
    final session = state;
    if (session is! SessionSignedIn) {
      throw const LocalDataException('Sign in to change your PIN.');
    }
    await _accounts!.changePin(session.profile.id, current, next);
  }

  Future<void> logout() async {
    final store = _store;
    if (store == null) return;
    _store = null;
    state = const SessionLoading();
    try {
      await store.close();
      if (!_disposed) state = const SessionSignedOut(hasAccounts: true);
    } catch (_) {
      if (!_disposed) state = const SessionUnavailable();
    }
  }
}
