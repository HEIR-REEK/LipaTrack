import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/brand_mark.dart';
import '../features/auth/local_accounts.dart';
import '../theme.dart';

class BrandHeader extends StatelessWidget {
  const BrandHeader({this.onDark = false, super.key});

  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: const BrandMark(size: 40),
          ),
        ),
        const SizedBox(width: 12),
        RichText(
          text: TextSpan(
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -1,
              color: onDark ? Colors.white : const Color(0xFF142533),
            ),
            children: [
              const TextSpan(text: 'Lipa'),
              TextSpan(
                text: 'Track',
                style: TextStyle(color: onDark ? accentLime : const Color(0xFF008561)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Sign-in layout: a deep-green hero with the [header] on top and the
/// [child] (usually a [FormCard]) on the page below it.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({required this.header, required this.child, super.key});

  final Widget header;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: const BoxDecoration(
                    gradient: brandGradient,
                    borderRadius: BorderRadius.vertical(bottom: Radius.circular(38)),
                  ),
                  child: Stack(
                    children: [
                      Positioned(
                        right: -70,
                        top: -60,
                        child: Container(
                          width: 230,
                          height: 230,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white.withValues(alpha: .06), width: 28),
                          ),
                        ),
                      ),
                      Positioned(
                        left: -40,
                        bottom: -50,
                        child: Container(
                          width: 120,
                          height: 120,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accentLime.withValues(alpha: .09),
                          ),
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(24, top + 24, 24, 34),
                        child: header,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 28),
                  child: child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FormCard extends StatelessWidget {
  const FormCard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: cardBorder),
        boxShadow: softShadow,
      ),
      child: child,
    );
  }
}

class PinField extends StatefulWidget {
  const PinField({
    required this.controller,
    required this.label,
    this.enabled = true,
    this.helperText,
    this.validator,
    this.onSubmit,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final bool enabled;
  final String? helperText;
  final FormFieldValidator<String>? validator;
  final VoidCallback? onSubmit;

  @override
  State<PinField> createState() => _PinFieldState();
}

class _PinFieldState extends State<PinField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: widget.controller,
        enabled: widget.enabled,
        obscureText: _obscure,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.number,
        textInputAction: widget.onSubmit == null
            ? TextInputAction.next
            : TextInputAction.done,
        onFieldSubmitted:
            widget.onSubmit == null ? null : (_) => widget.onSubmit!(),
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(12)
        ],
        validator: widget.validator ?? pinError,
        decoration: InputDecoration(
          labelText: widget.label,
          helperText: widget.helperText,
          prefixIcon: const Icon(Icons.lock_outline),
          suffixIcon: IconButton(
            tooltip: _obscure
                ? 'Show ${widget.label.toLowerCase()}'
                : 'Hide ${widget.label.toLowerCase()}',
            onPressed: widget.enabled
                ? () => setState(() => _obscure = !_obscure)
                : null,
            icon: Icon(_obscure
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined),
          ),
        ),
      );
}

class InlineError extends StatelessWidget {
  const InlineError(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    if (message.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(message, style: const TextStyle(color: Color(0xFFA33228))),
    );
  }
}
