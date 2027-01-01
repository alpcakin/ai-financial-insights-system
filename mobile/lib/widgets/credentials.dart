import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

String? validateEmail(String? text) {
  final value = (text ?? '').trim();
  if (value.isEmpty) return 'Enter your email';
  if (!_email.hasMatch(value)) return 'This does not look like an email address';
  return null;
}

/// The server enforces the same rules.
final passwordRules = <String, bool Function(String)>{
  '8 characters or more': (p) => p.length >= 8,
  'An uppercase letter': (p) => p.contains(RegExp('[A-Z]')),
  'A lowercase letter': (p) => p.contains(RegExp('[a-z]')),
  'A number': (p) => p.contains(RegExp(r'\d')),
  'A symbol, such as ! or ?': (p) => p.contains(RegExp('[^A-Za-z0-9]')),
};

String? validateNewPassword(String? text) {
  if (text == null || text.isEmpty) return 'Enter a password';
  return passwordRules.values.every((rule) => rule(text)) ? null : 'The password misses a rule below';
}

class EmailField extends StatelessWidget {
  final TextEditingController controller;
  final TextInputAction action;
  final VoidCallback? onSubmitted;

  const EmailField({super.key, required this.controller, this.action = TextInputAction.next, this.onSubmitted});

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        keyboardType: TextInputType.emailAddress,
        textInputAction: action,
        autocorrect: false,
        enableSuggestions: false,
        autofillHints: const [AutofillHints.username, AutofillHints.email],
        inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
        decoration: const InputDecoration(labelText: 'Email'),
        validator: validateEmail,
        onFieldSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
      );
}

class PasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final bool isNew;
  final TextInputAction action;
  final String? Function(String?) validator;
  final VoidCallback? onSubmitted;

  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    required this.validator,
    this.isNew = false,
    this.action = TextInputAction.next,
    this.onSubmitted,
  });

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: widget.controller,
        obscureText: _hidden,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: widget.action,
        autofillHints: [widget.isNew ? AutofillHints.newPassword : AutofillHints.password],
        decoration: InputDecoration(
          labelText: widget.label,
          suffixIcon: IconButton(
            tooltip: _hidden ? 'Show password' : 'Hide password',
            icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
            onPressed: () => setState(() => _hidden = !_hidden),
          ),
        ),
        validator: widget.validator,
        onFieldSubmitted: widget.onSubmitted == null ? null : (_) => widget.onSubmitted!(),
      );
}

/// The rules of a new password, each ticked as soon as the typed text meets it.
class PasswordRules extends StatelessWidget {
  final TextEditingController controller;

  const PasswordRules({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, value, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final rule in passwordRules.entries)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Icon(
                    rule.value(value.text) ? Icons.check_rounded : Icons.circle_outlined,
                    size: 16,
                    color: rule.value(value.text) ? c.accent : c.outline,
                    semanticLabel: rule.value(value.text) ? 'Met' : 'Not met',
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      rule.key,
                      style: context.text.bodySmall?.copyWith(color: rule.value(value.text) ? c.ink : c.muted),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
