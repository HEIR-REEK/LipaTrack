import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ui.dart';
import '../features/auth/local_accounts.dart';
import '../features/auth/session.dart';
import 'auth_widgets.dart';

class AuthFlow extends ConsumerStatefulWidget {
  const AuthFlow({
    required this.hasAccounts,
    this.accountAccess,
    super.key,
  });

  final bool hasAccounts;
  final LocalAccountAccess? accountAccess;

  @override
  ConsumerState<AuthFlow> createState() => _AuthFlowState();
}

class _AuthFlowState extends ConsumerState<AuthFlow> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _pin = TextEditingController();
  final _confirm = TextEditingController();
  final _business = TextEditingController();
  final _category = TextEditingController();
  final _location = TextEditingController();
  late final bool _register = !widget.hasAccounts;
  bool _busy = false;
  String _error = '';

  bool get _pinOnly => !_register && widget.accountAccess?.accountCount == 1;

  @override
  void dispose() {
    for (final controller in [
      _username,
      _pin,
      _confirm,
      _business,
      _category,
      _location
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final session = ref.read(sessionProvider.notifier);
      if (_register) {
        await session.register(
          username: _username.text,
          pin: _pin.text,
          businessName: _business.text,
          category: _category.text,
          location: _location.text,
        );
      } else if (_pinOnly) {
        await session.loginWithPin(_pin.text);
      } else {
        await session.login(_username.text, _pin.text);
      }
    } catch (error) {
      if (mounted) setState(() => _error = readableError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loginBiometrically() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await ref.read(sessionProvider.notifier).loginBiometrically();
    } catch (error) {
      if (mounted) setState(() => _error = readableError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const BrandHeader(onDark: true),
          const SizedBox(height: 30),
          Text(
            _register ? 'Set up your business' : 'Welcome back',
            style: const TextStyle(
                fontSize: 32,
                height: 1.1,
                letterSpacing: -1,
                fontWeight: FontWeight.w800,
                color: Colors.white),
          ),
          const SizedBox(height: 10),
          Text(
            _register
                ? 'Create an account on this device. No internet connection is needed, and a forgotten PIN cannot be reset.'
                : _pinOnly
                    ? 'Enter your PIN to open your business on this device.'
                    : 'Sign in with the username and PIN you created on this device.',
            style: TextStyle(
                fontSize: 15,
                height: 1.45,
                color: Colors.white.withValues(alpha: .76)),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormCard(
            child: Form(
              key: _form,
              child: Column(
                children: [
                  if (_register) ...[
                    TextFormField(
                      controller: _business,
                      enabled: !_busy,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Business name',
                        prefixIcon: Icon(Icons.storefront_outlined),
                      ),
                      validator: (value) => (value ?? '').trim().isEmpty
                          ? 'Enter your business name'
                          : null,
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (_pinOnly) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE9F5EF),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.accountAccess?.username ?? '',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF142533),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            widget.accountAccess?.businessName ?? '',
                            style: const TextStyle(
                              color: Color(0xFF637184),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ] else ...[
                    TextFormField(
                      controller: _username,
                      enabled: !_busy,
                      autocorrect: false,
                      textInputAction: TextInputAction.next,
                      inputFormatters: [LengthLimitingTextInputFormatter(32)],
                      decoration: const InputDecoration(
                        labelText: 'Username',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: usernameError,
                    ),
                    const SizedBox(height: 14),
                  ],
                  PinField(
                    controller: _pin,
                    label: 'PIN',
                    enabled: !_busy,
                    helperText: _register ? 'Four digits' : null,
                    validator: _register ? pinError : signInPinError,
                    onSubmit: _register ? null : _submit,
                  ),
                  if (_register) ...[
                    const SizedBox(height: 14),
                    PinField(
                      controller: _confirm,
                      label: 'Confirm PIN',
                      enabled: !_busy,
                      validator: (value) =>
                          value == _pin.text ? null : 'The PINs do not match.',
                      onSubmit: _submit,
                    ),
                    ExpansionTile(
                      enabled: !_busy,
                      tilePadding: EdgeInsets.zero,
                      title: const Text('Optional business details'),
                      children: [
                        TextFormField(
                          controller: _category,
                          enabled: !_busy,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          decoration:
                              const InputDecoration(labelText: 'Category'),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _location,
                          enabled: !_busy,
                          textCapitalization: TextCapitalization.words,
                          decoration:
                              const InputDecoration(labelText: 'Location'),
                        ),
                      ],
                    ),
                  ],
                  InlineError(_error),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(
                                strokeWidth: 2.4, color: Colors.white))
                        : Text(_register ? 'Create account' : 'Sign in'),
                  ),
                ],
              ),
            ),
          ),
          if (!_register &&
              widget.accountAccess?.biometricsEnabled == true) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _loginBiometrically,
              icon: const Icon(Icons.fingerprint),
              label: const Text('Sign in with biometrics'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
            ),
          ],
          const SizedBox(height: 18),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.lock_rounded, size: 14, color: Color(0xFF6D7F78)),
              SizedBox(width: 6),
              Text(
                'Business records are stored on this device only.',
                style: TextStyle(color: Color(0xFF6D7F78), fontSize: 13),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
