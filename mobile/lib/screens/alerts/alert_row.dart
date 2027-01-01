import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/severity.dart';
import '../../core/theme.dart';
import '../../data/models/alert_models.dart';
import '../../widgets/impact.dart';
import '../manual/manual_mode_screen.dart';
import '../news/article_widgets.dart';
import '../news/asset_news_screen.dart';

/// What tapping an alert opens: the story of a news alert, the page of the
/// asset that moved, the models when one stopped, or nothing.
VoidCallback? alertTarget(BuildContext context, WidgetRef ref, AlertItem alert) {
  final articleId = alert.articleId;
  final symbol = alert.assetSymbol;
  if (alert.alertType == 'model_stopped') {
    return () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ManualModeScreen()));
  }
  if (articleId != null) return () => openFeedArticle(context, ref, articleId);
  if (alert.alertType == 'volatility' && symbol != null) return () => openAssetPage(context, ref, symbol);
  return null;
}

class AlertRow extends StatelessWidget {
  final AlertItem alert;
  final bool isNew;

  /// Opens what the alert is about; null when there is nothing to open.
  final VoidCallback? onTap;

  const AlertRow({super.key, required this.alert, this.isNew = false, this.onTap});

  bool get _isImpact => alert.alertType == 'impact';
  bool get _isModelStopped => alert.alertType == 'model_stopped';

  /// Alert messages start with the symbol, which the row shows apart.
  String _message() {
    final message = alert.message ?? '';
    final symbol = alert.assetSymbol;
    if (symbol == null || !message.startsWith(symbol)) return message;
    return capitalize(message.substring(symbol.length).replaceFirst(RegExp(r'^:?\s*'), ''));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final severity = alert.severity;
    final meta = [
      if (_isImpact && severity != null) '${severityLabel(severity)} impact' else if (!_isModelStopped) 'Price move',
      timeAgo(alert.createdAt),
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(pageMargin, 14, onTap == null ? pageMargin : 12, 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (isNew) ...[const UnreadDot(), const SizedBox(width: 8)],
                      if (_isModelStopped) ...[
                        Icon(Icons.warning_amber_rounded, size: 18, color: c.caution),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: Text(
                          alert.assetSymbol ?? 'Your AI model stopped',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleSmall,
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_isImpact && severity != null)
                        ExcludeSemantics(child: ImpactBars(severity))
                      else if (!_isModelStopped)
                        Icon(Icons.show_chart_rounded, size: 17, color: c.muted),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _message(),
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodyMedium,
                  ),
                  const SizedBox(height: 5),
                  Text.rich(
                    TextSpan(
                      text: meta,
                      children: [
                        if (alert.aiProviderName != null) ...[
                          const TextSpan(text: ' · '),
                          TextSpan(text: alert.aiProviderName, style: TextStyle(color: c.model)),
                        ],
                      ],
                    ),
                    style: context.text.labelSmall,
                  ),
                ],
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, size: 22, color: c.muted),
            ],
          ],
        ),
      ),
    );
  }
}

/// Marks a story or alert the user has not opened yet.
class UnreadDot extends StatelessWidget {
  const UnreadDot({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'New',
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: context.colors.accent, shape: BoxShape.circle),
        ),
      );
}
