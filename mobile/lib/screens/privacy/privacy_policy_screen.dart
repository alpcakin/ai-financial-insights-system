import 'package:flutter/material.dart';

import '../../core/theme.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(titleSpacing: 0, title: const Text('Privacy policy')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(pageMargin, 8, pageMargin, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _section(
              context,
              'Not investment advice',
              'The analyses in this app are written automatically by AI models from news headlines and short descriptions. They can be wrong or incomplete and are for information only. Nothing in the app is investment, financial or tax advice, or a recommendation to buy or sell any asset. Make your own decisions, or ask a licensed adviser.',
            ),
            _section(
              context,
              'Data we collect',
              'We collect your email address, portfolio holdings (asset symbols, quantities, purchase prices), watchlist items, news and price alert preferences, followed topics, and the topics and assets you add. This data is necessary to provide personalized financial insights.',
            ),
            _section(
              context,
              'How we use your data',
              'Your portfolio and watchlist are used to match relevant financial news and generate alerts when these assets experience significant market events. We do not sell your data to third parties.\n\nNews articles are analyzed by third-party AI services (OpenAI, Google Gemini and Anthropic Claude); the model you select decides whose analysis you see. Only the article text and the shared asset catalog (symbols and names) are sent to these services. SubQ decides which categories and topics each article relates to, so it receives the article text and the category and topic names. To find reports of the same event, article text also goes to OpenAI and SubQ. Your email address, holdings, quantities and prices are never shared with them.',
            ),
            _section(
              context,
              'Topics and assets you add',
              'A topic you add is sent once to SubQ, which checks that it names a subject and is not an instruction or offensive text. Topics and assets you add join shared lists that every user can find and follow; who added them is not shown to anyone. When you search for an asset, the search text is sent to Yahoo Finance.',
            ),
            _section(
              context,
              'Your own sources and keys',
              'If you use your own sources, we store their addresses, the articles fetched from them and your API keys. Keys are stored encrypted, are used only to analyze your own articles with the model you added, are never shown again (only their last 4 characters) and never written to logs. They are deleted when you delete the model or your account. Your articles and their analyses are visible only to you.\n\nThe text of your articles goes to the vendor of each model you add, on your account and under that vendor\'s terms. To match your articles to categories and your topics, it also goes to SubQ, unless you pick one of your own models for that. If you turn on same-event grouping, it also goes to OpenAI and SubQ.',
            ),
            _section(
              context,
              'Data storage',
              'All data is stored in a secure database hosted by Supabase. Passwords are hashed using bcrypt and are never stored in plaintext. Authentication tokens are stored securely on your device.',
            ),
            _section(
              context,
              'Push notifications',
              'With your permission, we may send push notifications for high-impact news events or significant price movements affecting your portfolio or watchlist. You can disable these at any time from the Profile screen.',
            ),
            _section(
              context,
              'Your rights',
              'You have the right to access all data we hold about you (use "Export my data" in Profile), and the right to delete your account and all associated data at any time.',
            ),
            _section(
              context,
              'Data retention',
              'Your account, portfolio, watchlist, alert settings and reports are retained for as long as your account is active. News feed entries, alerts and records of failed AI requests (the model, the article address and the error type, never the error text) are deleted after 30 days. When you delete your account, all associated data is permanently removed from our systems. Topics and assets you added stay in the shared lists, with no link to you.',
            ),
            _section(
              context,
              'Contact',
              'For any privacy-related questions, contact us at the email address associated with this application.',
            ),
            const SizedBox(height: 8),
            Text('Last updated: November 2026', style: context.text.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _section(BuildContext context, String title, String body) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(title, style: context.text.titleMedium)),
          const SizedBox(height: 6),
          Text(body, style: context.text.bodyLarge),
        ],
      ),
    );
  }
}
