import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/brand_mark.dart';
import '../features/auth/local_accounts.dart';

class BrandHeader extends StatelessWidget {
  const BrandHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const BrandMark(size: 46),
        const SizedBox(width: 12),
        RichText(
          text: const TextSpan(
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -1,
              color: Color(0xFF142533),
            ),
            children: [
              TextSpan(text: 'Lipa'),
              TextSpan(
                text: 'Track',
                style: TextStyle(color: Color(0xFF008561)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AuthScaffold extends StatelessWidget {
  const AuthScaffold({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: child,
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
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(padding: const EdgeInsets.all(20), child: child),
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
