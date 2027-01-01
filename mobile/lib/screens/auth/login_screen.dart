import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/brand.dart';
import '../../widgets/credentials.dart';
import '../../widgets/layout.dart';
import 'forgot_password_screen.dart';
import 'register_screen.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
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
    final signedIn = await ref.read(authProvider.notifier).login(_email.text.trim(), _password.text);
    if (signedIn) TextInput.finishAutofillContext();
  }

  /// An error belongs to the form it came from, so it does not follow to another screen or back.
  Future<void> _open(Widget screen) async {
    final auth = ref.read(authProvider.notifier)..clearError();
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted) auth.clearError();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final muted = context.text.bodyMedium?.copyWith(color: context.colors.muted);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: pageMargin, vertical: 32),
              child: Form(
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                key: _formKey,
                child: AutofillGroup(
                  // Only an accepted password is offered for saving, in _submit.
                  onDisposeAction: AutofillContextAction.cancel,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Align(alignment: Alignment.centerLeft, child: BrandMark(size: 52)),
                      const SizedBox(height: 20),
                      Text('Financial Insights', style: context.text.headlineMedium),
                      const SizedBox(height: 6),
                      Text('The news that matters for what you own, read and ranked by AI models.', style: muted),
                      const SizedBox(height: 32),
                      EmailField(controller: _email),
                      const SizedBox(height: 14),
                      PasswordField(
                        controller: _password,
                        label: 'Password',
                        action: TextInputAction.done,
                        validator: (v) => v == null || v.isEmpty ? 'Enter your password' : null,
                        onSubmitted: _submit,
                      ),
                      if (auth.error != null) ...[
                        const SizedBox(height: 14),
                        FormError(
                          auth.error!.contains('verify your email')
                              ? 'Please verify your email first. The link is in your inbox.'
                              : auth.error!,
                        ),
                      ],
                      const SizedBox(height: 20),
                      SubmitButton(label: 'Sign in', busy: auth.isLoading, onPressed: _submit),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () => _open(ForgotPasswordScreen(email: _email.text.trim())),
                          style: TextButton.styleFrom(padding: EdgeInsets.zero),
                          child: const Text('Forgot your password?'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Divider(),
                      const SizedBox(height: 20),
                      Text('New here?', style: muted),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: () => _open(const RegisterScreen()),
                        child: const Text('Create an account'),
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
