import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/severity.dart';
import '../../data/models/alert_models.dart';
import '../../widgets/ai_provider_badge.dart';
import '../news/article_widgets.dart';
import '../news/asset_news_screen.dart';

/// What tapping an alert opens: the story of a news alert, the page of the
/// asset that moved, or nothing.
VoidCallback? alertTarget(BuildContext context, WidgetRef ref, AlertItem alert) {
  final articleId = alert.articleId;
  final symbol = alert.assetSymbol;
  if (articleId != null) return () => openFeedArticle(context, ref, articleId);
  if (alert.alertType == 'volatility' && symbol != null) return () => openAssetPage(context, ref, symbol);
  return null;
}

class AlertCard extends StatelessWidget {
  final AlertItem alert;

  /// Opens what the alert is about; null when there is nothing to open.
  final VoidCallback? onTap;

  const AlertCard({super.key, required this.alert, this.onTap});

  bool get _isImpact => alert.alertType == 'impact';
  bool get _isModelStopped => alert.alertType == 'model_stopped';

  String _timeAgo() {
    final dt = DateTime.tryParse(alert.createdAt);
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.inDays > 0) return '${diff.inDays}d ago';
    if (diff.inHours > 0) return '${diff.inHours}h ago';
    return '${diff.inMinutes}m ago';
  }

  @override
  Widget build(BuildContext context) {
    final color = severityColor(alert.severity);

    final card = Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withAlpha(15),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: color.withAlpha(60)),
            ),
            child: Icon(
              _isModelStopped
                  ? Icons.warning_amber_rounded
                  : _isImpact
                      ? Icons.article_rounded
                      : Icons.trending_up_rounded,
              color: color,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (alert.assetSymbol != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F172A),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          alert.assetSymbol!,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    const SizedBox(width: 6),
                    if (alert.severity != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: color.withAlpha(15),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: color.withAlpha(80)),
                        ),
                        child: Text(
                          severityLabel(alert.severity!),
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                      ),
                    if (alert.aiProviderName != null) ...[
                      const SizedBox(width: 6),
                      Flexible(flex: 3, child: AiProviderBadge(name: alert.aiProviderName)),
                    ],
                    const Spacer(),
                    Text(
                      _timeAgo(),
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: const Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
                if (alert.message != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    alert.message!,
                    maxLines: _isModelStopped ? 4 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF334155),
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right_rounded, size: 20, color: Color(0xFF94A3B8)),
          ],
        ],
      ),
    );
    return onTap == null ? card : GestureDetector(onTap: onTap, child: card);
  }
}
