import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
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
  const SessionSignedOut({required this.access});

  final LocalAccountAccess access;
  bool get hasAccounts => access.accountCount > 0;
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
final localAuthenticationProvider =
    Provider<LocalAuthentication>((ref) => LocalAuthentication());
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
      final access = await accounts.access();
      if (!_disposed) state = SessionSignedOut(access: access);
    } catch (_) {
      if (!_disposed) state = const SessionUnavailable();
    }
  }

  Future<void> login(String username, String pin) =>
      _signIn((accounts) => accounts.login(username, pin));

  Future<void> loginWithPin(String pin) =>
      _signIn((accounts) => accounts.loginWithPin(pin));

  Future<void> loginBiometrically() async {
    final authentication = ref.read(localAuthenticationProvider);
    await _authenticateBiometrically(authentication);
    await _signIn((accounts) async {
      final profile = await accounts.biometricProfile();
      if (profile == null) {
        throw const LocalDataException(
          'Biometric sign-in is not enabled for this local account.',
        );
      }
      return profile;
    });
  }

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
    final profile =
        await _accounts!.changePin(session.profile.id, current, next);
    state = SessionSignedIn(profile, session.store);
  }

  Future<void> setBiometrics({
    required bool enabled,
    required String currentPin,
  }) async {
    final session = state;
    if (session is! SessionSignedIn) {
      throw const LocalDataException(
          'Sign in to change biometric sign-in settings.');
    }
    await _accounts!.verifyCurrentPin(session.profile.id, currentPin);
    if (enabled) {
      await _authenticateBiometrically(ref.read(localAuthenticationProvider));
    }
    final profile =
        await _accounts!.setBiometrics(session.profile.id, enabled);
    state = SessionSignedIn(profile, session.store);
  }

  Future<void> logout() async {
    final store = _store;
    if (store == null) return;
    _store = null;
    state = const SessionLoading();
    try {
      await store.close();
      if (!_disposed) {
        state = SessionSignedOut(access: await _accounts!.access());
      }
    } catch (_) {
      if (!_disposed) state = const SessionUnavailable();
    }
  }

  Future<void> _authenticateBiometrically(
      LocalAuthentication authentication) async {
    final supported = await authentication.canCheckBiometrics;
    final enrolled = await authentication.getAvailableBiometrics();
    if (!supported || enrolled.isEmpty) {
      throw const LocalDataException(
        'Set up a fingerprint or face unlock on this device first.',
      );
    }
    final authenticated = await authentication.authenticate(
      localizedReason: 'Verify your identity to open LipaTrack.',
      biometricOnly: true,
      persistAcrossBackgrounding: true,
    );
    if (!authenticated) {
      throw const LocalDataException('Biometric verification was not completed.');
    }
  }
}
