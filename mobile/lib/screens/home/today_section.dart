import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/models/alert_models.dart';
import '../../widgets/layout.dart';
import '../alerts/alert_row.dart';
import '../alerts/alerts_screen.dart';

/// High-impact news about the user's assets in the last 24 hours. These are the
/// impact alerts, so Home follows the rule they were measured with and makes no
/// AI call of its own.
List<AlertItem> todayImpactAlerts(List<AlertItem> alerts) {
  final since = DateTime.now().subtract(const Duration(hours: 24));
  return alerts
      .where((a) => a.alertType == 'impact' && (DateTime.tryParse(a.createdAt)?.isAfter(since) ?? false))
      .toList()
    ..sort((a, b) => (b.severity ?? 0).compareTo(a.severity ?? 0));
}

/// Today's strongest stories about the user's assets, each one tap from its article.
class TodaySection extends ConsumerWidget {
  static const shown = 3;

  final List<AlertItem> alerts;

  const TodaySection({super.key, required this.alerts});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Moving your assets today',
          action: alerts.length > shown
              ? TextButton(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AlertsScreen())),
                  child: Text('All ${alerts.length}'),
                )
              : null,
        ),
        if (alerts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: pageMargin),
            child: Text(
              'No high-impact news about your assets in the last 24 hours.',
              style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
            ),
          )
        else
          ...ruled([
            for (final alert in alerts.take(shown))
              AlertRow(alert: alert, onTap: alertTarget(context, ref, alert)),
          ]),
      ],
    );
  }
}
