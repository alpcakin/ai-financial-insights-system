import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/severity.dart';
import '../../data/models/alert_models.dart';
import '../news/article_widgets.dart';

/// High-impact news about the user's assets in the last 24 hours. These are the
/// impact alerts, so Home follows the rule they were measured with and makes no
/// AI call of its own.
List<AlertItem> todayImpactAlerts(List<AlertItem> alerts) {
  final since = DateTime.now().subtract(const Duration(hours: 24));
  return alerts
      .where((a) => a.alertType == 'impact' && (DateTime.tryParse(a.createdAt)?.isAfter(since) ?? false))
      .toList();
}

/// One line about today: how many important stories touch the user's assets
/// and which assets. The stories open in a sheet; a quiet day says so.
class TodayCard extends ConsumerWidget {
  final List<AlertItem> alerts;

  const TodayCard({super.key, required this.alerts});

  void _showStories(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Today for your assets',
                style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: const Color(0xFF0F172A)),
              ),
              const SizedBox(height: 2),
              Text(
                'High-impact news in the last 24 hours',
                style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF64748B)),
              ),
              const SizedBox(height: 8),
              for (final alert in alerts)
                _StoryRow(
                  alert: alert,
                  onTap: alert.articleId == null
                      ? null
                      : () {
                          Navigator.pop(sheet);
                          openFeedArticle(context, ref, alert.articleId!);
                        },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (alerts.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
        child: Row(
          children: [
            const Icon(Icons.check_circle_rounded, size: 16, color: Color(0xFF10B981)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'No high-impact news about your assets today',
                style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF64748B)),
              ),
            ),
          ],
        ),
      );
    }

    final symbols = {for (final a in alerts) a.assetSymbol}.whereType<String>().toList();
    final count = alerts.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Material(
        color: const Color(0xFFFFF7ED),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFFED7AA)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _showStories(context, ref),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: const BoxDecoration(color: Color(0xFFFFEDD5), shape: BoxShape.circle),
                  child: const Icon(Icons.bolt_rounded, size: 20, color: Color(0xFFEA580C)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        count == 1 ? '1 story may move your assets' : '$count stories may move your assets',
                        style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600, color: const Color(0xFF0F172A)),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        symbols.join(' · '),
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF9A3412)),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: Color(0xFFC2410C)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StoryRow extends StatelessWidget {
  final AlertItem alert;
  final VoidCallback? onTap;

  const _StoryRow({required this.alert, required this.onTap});

  /// Impact alert messages start with the symbol, which the row shows apart.
  String _reason() {
    final message = alert.message ?? '';
    final prefix = '${alert.assetSymbol}: ';
    return message.startsWith(prefix) ? message.substring(prefix.length) : message;
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                alert.assetSymbol ?? '',
                style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (alert.severity != null)
                    Text(
                      severityLabel(alert.severity!),
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: severityColor(alert.severity),
                      ),
                    ),
                  Text(
                    _reason(),
                    style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF334155), height: 1.4),
                  ),
                ],
              ),
            ),
            if (onTap != null) const Icon(Icons.chevron_right_rounded, size: 20, color: Color(0xFF94A3B8)),
          ],
        ),
      ),
    );
  }
}
