import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';

import '../../core/ui.dart';
import '../../theme.dart';
import '../../screens/auth_widgets.dart';
import '../auth/account.dart';
import '../auth/session.dart';
import '../debts/debts_screen.dart';
import '../inventory/inventory_screen.dart';
import '../lending/lending_screen.dart';
import '../notifications/notifications_screen.dart';
import '../reports/reports_screen.dart';
import '../sales/sales_history_screen.dart';

class MoreScreen extends ConsumerWidget {
  const MoreScreen({required this.account, super.key});

  final Account account;

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'Your records will stay on this device. You’ll need your PIN or enabled biometric sign-in to open them again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await ref.read(sessionProvider.notifier).logout();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              gradient: brandGradient,
              borderRadius: BorderRadius.circular(26),
              boxShadow: softShadow,
            ),
            child: Stack(
              children: [
                Positioned(
                  right: -40,
                  top: -50,
                  child: Container(
                    width: 160,
                    height: 160,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: .07),
                        width: 22,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 30,
                        backgroundColor: accentLime,
                        foregroundColor: brandDark,
                        child: Text(
                          account.userName.isEmpty
                              ? 'L'
                              : account.userName[0].toUpperCase(),
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              account.userName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: -.4,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              account.businessName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: .75),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: .16),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                account.role,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            elevation: 2,
            shadowColor: const Color(0x260D3B2D),
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                ListTile(
                  leading: const TileIcon(Icons.storefront_outlined),
                  title: const Text('Stock and products'),
                  subtitle: const Text('See what you have in the shop'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) =>
                          InventoryScreen(accountRole: account.role))),
                ),
                if (account.canSell) const Divider(height: 1),
                if (account.canSell)
                  ListTile(
                    leading: const TileIcon(Icons.receipt_long_outlined),
                    title: const Text('Sales history'),
                    subtitle: const Text('See what you sold and find receipts'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const SalesHistoryScreen(),
                      ),
                    ),
                  ),
                if (account.canSell) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const TileIcon(Icons.schedule),
                    title: const Text('Money owed'),
                    subtitle:
                        const Text('Money lent, payments and pay-later sales'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const DebtsScreen()),
                    ),
                  ),
                ],
                if (account.canSell) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const TileIcon(Icons.outbond_outlined),
                    title: const Text('Items lent'),
                    subtitle: const Text('See who needs to bring an item back'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            LendingScreen(accountRole: account.role),
                      ),
                    ),
                  ),
                ],
                if (account.canViewNotifications) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const TileIcon(Icons.notifications_outlined),
                    title: const Text('Alerts'),
                    subtitle: const Text('Stock, debt and borrowing alerts'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const NotificationsScreen(),
                      ),
                    ),
                  ),
                ],
                if (account.canViewReports) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const TileIcon(Icons.bar_chart_outlined),
                    title: const Text('Reports'),
                    subtitle:
                        const Text('Sales, money owed, stock and items lent'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ReportsScreen(),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          const BiometricSignInSetting(),
          const SizedBox(height: 16),
          Card(
            elevation: 2,
            shadowColor: const Color(0x260D3B2D),
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            child: ExpansionTile(
              leading: const TileIcon(Icons.key_outlined),
              title: const Text(
                'Change PIN',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('Change how you sign in on this device'),
              children: const [
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 18),
                  child: ChangePinForm(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            elevation: 2,
            shadowColor: const Color(0x260D3B2D),
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                ListTile(
                  leading: const TileIcon(Icons.storefront_outlined),
                  title: const Text('Business'),
                  subtitle: Text(
                    [
                      account.category,
                      account.location,
                    ].where((value) => value.isNotEmpty).join(' · '),
                  ),
                ),
                const Divider(height: 1),
                const ListTile(
                  leading: Icon(Icons.storage_outlined),
                  title: Text('On-device storage'),
                  subtitle: Text(
                      'Records are not synced or backed up. Clearing app data or uninstalling removes them.'),
                ),
                const Divider(height: 1),
                const ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('LipaTrack mobile'),
                  subtitle: Text('Version 0.2.0'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          OutlinedButton.icon(
            onPressed: () => _signOut(context, ref),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              foregroundColor: const Color(0xFFA33228),
              side: const BorderSide(color: Color(0xFFF0C8C3)),
            ),
            icon: const Icon(Icons.logout),
            label: const Text('Sign out'),
          ),
          const SizedBox(height: 14),
          const Text(
            'LipaTrack helps you keep records. It does not send money or collect payments.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Color(0xFF637184)),
          ),
        ],
      ),
    );
  }
}

class BiometricSignInSetting extends ConsumerStatefulWidget {
  const BiometricSignInSetting({super.key});

  @override
  ConsumerState<BiometricSignInSetting> createState() =>
      _BiometricSignInSettingState();
}

class _BiometricSignInSettingState
    extends ConsumerState<BiometricSignInSetting> {
  bool _busy = false;

  Future<String?> _requestPin() async {
    final controller = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Verify your PIN'),
          content: TextField(
            controller: controller,
            autofocus: true,
            obscureText: true,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(12),
            ],
            decoration: const InputDecoration(labelText: 'Current PIN'),
            onSubmitted: (value) => Navigator.of(context).pop(value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(controller.text),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> _setEnabled(bool enabled) async {
    final pin = await _requestPin();
    if (!mounted || pin == null) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(sessionProvider.notifier)
          .setBiometrics(enabled: enabled, currentPin: pin);
      if (mounted) {
        showMessageSnack(
          context,
          enabled
              ? 'Biometric sign-in is enabled.'
              : 'Biometric sign-in is disabled.',
        );
      }
    } catch (error) {
      if (mounted) showErrorSnack(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final enabled =
        session is SessionSignedIn && session.profile.biometricsEnabled;
    final canEnable = session is SessionSignedIn &&
        !session.profile.needsPinUpgrade;
    return Card(
      elevation: 2,
      shadowColor: const Color(0x260D3B2D),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: SwitchListTile.adaptive(
        secondary: const Icon(Icons.fingerprint),
        title: const Text(
          'Biometric sign-in',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: const Text(
          'Use fingerprint or face unlock. Your LipaTrack PIN remains available.',
        ),
        value: enabled,
        onChanged: _busy || !canEnable ? null : _setEnabled,
      ),
    );
  }
}

class ChangePinForm extends ConsumerStatefulWidget {
  const ChangePinForm({super.key});

  @override
  ConsumerState<ChangePinForm> createState() => _ChangePinFormState();
}

class _ChangePinFormState extends ConsumerState<ChangePinForm> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .changePin(_current.text, _next.text);
      if (!mounted) return;
      _current.clear();
      _next.clear();
      _confirm.clear();
      showMessageSnack(
          context, 'PIN changed. Use your new PIN next time you sign in.');
    } catch (error) {
      if (mounted) setState(() => _error = readableError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        children: [
          PinField(controller: _current, label: 'Current PIN', enabled: !_busy),
          const SizedBox(height: 12),
          PinField(
              controller: _next,
              label: 'New PIN',
              helperText: 'Four digits',
              enabled: !_busy),
          const SizedBox(height: 12),
          PinField(
            controller: _confirm,
            label: 'Confirm new PIN',
            enabled: !_busy,
            validator: (value) =>
                value == _next.text ? null : 'The PINs do not match.',
            onSubmit: _submit,
          ),
          InlineError(_error),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.4, color: Colors.white))
                : const Text('Save new PIN'),
          ),
        ],
      ),
    );
  }
}
