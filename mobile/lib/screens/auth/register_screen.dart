import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/credentials.dart';
import '../../widgets/layout.dart';
import '../privacy/privacy_policy_screen.dart';
import 'email_pending_screen.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (ref.read(authProvider).isLoading || !_formKey.currentState!.validate()) return;
    final email = _email.text.trim();
    final registered = await ref.read(authProvider.notifier).register(email, _password.text);
    if (!registered || !mounted) return;
    TextInput.finishAutofillContext();
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => EmailPendingScreen(email: email)));
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final exists = auth.error?.contains('already exists') ?? false;

    return Scaffold(
      appBar: AppBar(titleSpacing: 0, title: const Text('Create an account')),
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
                child: AutofillGroup(
                  // Only an accepted password is offered for saving, in _submit.
                  onDisposeAction: AutofillContextAction.cancel,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'We send a link to your email to confirm it is yours.',
                        style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
                      ),
                      const SizedBox(height: 24),
                      EmailField(controller: _email),
                      const SizedBox(height: 14),
                      PasswordField(
                        controller: _password,
                        label: 'Password',
                        isNew: true,
                        action: TextInputAction.done,
                        validator: validateNewPassword,
                        onSubmitted: _submit,
                      ),
                      const SizedBox(height: 6),
                      PasswordRules(controller: _password),
                      if (auth.error != null) ...[
                        const SizedBox(height: 16),
                        FormError(auth.error!),
                        if (exists)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: () => Navigator.pop(context),
                              style: TextButton.styleFrom(padding: EdgeInsets.zero),
                              child: const Text('Sign in instead'),
                            ),
                          ),
                      ],
                      const SizedBox(height: 24),
                      SubmitButton(label: 'Create account', busy: auth.isLoading, onPressed: _submit),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const PrivacyPolicyScreen()),
                          ),
                          style: TextButton.styleFrom(padding: EdgeInsets.zero),
                          child: const Text('How we use your data'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
