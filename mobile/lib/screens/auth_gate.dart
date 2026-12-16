import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/brand_mark.dart';
import '../features/auth/session.dart';
import '../features/shell/app_shell.dart';
import '../theme.dart';
import 'auth_flow.dart';

class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return switch (session) {
      SessionLoading() => const _SplashScreen(),
      SessionSignedOut(:final access) => AuthFlow(
          hasAccounts: access.accountCount > 0,
          accountAccess: access,
        ),
      SessionUnavailable() => _UnavailableScreen(
          onRetry: () => ref.read(sessionProvider.notifier).checkDevice(),
        ),
      SessionSignedIn(:final account) => AppShell(account: account),
    };
  }
}

class _UnavailableScreen extends StatelessWidget {
  const _UnavailableScreen({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.storage_outlined, size: 46),
              const SizedBox(height: 14),
              const Text(
                'Could not open local storage',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              const Text('Check that your device has free space and try again.',
                  textAlign: TextAlign.center),
              const SizedBox(height: 20),
              FilledButton(onPressed: onRetry, child: const Text('Try again')),
            ],
          ),
        ),
      ),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: brandGradient),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BrandMark(size: 72),
              SizedBox(height: 18),
              Text(
                'LipaTrack',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.2,
                  color: Colors.white,
                ),
              ),
              SizedBox(height: 28),
              SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: accentLime,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
