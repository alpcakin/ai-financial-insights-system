import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/credentials.dart';
import '../../widgets/layout.dart';
import 'email_pending_screen.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  /// What was typed on the sign-in screen.
  final String email;

  const ForgotPasswordScreen({super.key, this.email = ''});

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.email);
  bool _busy = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).forgotPassword(_email.text.trim());
      if (mounted) setState(() => _sent = true);
    } catch (_) {
      if (mounted) setState(() => _error = 'The link could not be sent. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_sent) {
      return Scaffold(
        appBar: AppBar(),
        body: CheckInbox(
          before: 'If there is an account for ',
          email: _email.text.trim(),
          after: ', we sent it a link to set a new password. The link works for 1 hour.',
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(titleSpacing: 0, title: const Text('Reset your password')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(pageMargin, 12, pageMargin, 32),
              child: Form(
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'We send you a link to set a new one.',
                      style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
                    ),
                    const SizedBox(height: 24),
                    EmailField(controller: _email, action: TextInputAction.done, onSubmitted: _submit),
                    if (_error != null) ...[const SizedBox(height: 14), FormError(_error!)],
                    const SizedBox(height: 20),
                    SubmitButton(label: 'Send the link', busy: _busy, onPressed: _submit),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
