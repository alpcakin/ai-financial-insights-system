import 'package:flutter/material.dart';

import '../../core/theme.dart';

class EmailPendingScreen extends StatelessWidget {
  final String email;

  const EmailPendingScreen({super.key, required this.email});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: CheckInbox(
          before: 'We sent a link to ',
          email: email,
          after: '. Open it to confirm your address, then sign in.',
        ),
      );
}

/// Tells the user that the next step waits in their inbox.
class CheckInbox extends StatelessWidget {
  final String before;
  final String email;
  final String after;

  const CheckInbox({super.key, required this.before, required this.email, required this.after});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(pageMargin, 24, pageMargin, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Icon(Icons.mark_email_unread_outlined, size: 40, color: context.colors.accent),
                ),
                const SizedBox(height: 18),
                Text('Check your email', style: context.text.headlineMedium),
                const SizedBox(height: 10),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: before),
                    TextSpan(text: email, style: const TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: after),
                  ]),
                  style: context.text.bodyLarge,
                ),
                const SizedBox(height: 10),
                Text('Nothing there after a few minutes? Look in the spam folder.', style: context.text.bodySmall),
                const SizedBox(height: 28),
                FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Back to sign in')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
