import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/money.dart';
import '../../core/severity.dart';
import '../../core/theme.dart';
import '../../data/models/report_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/report_provider.dart';
import '../../widgets/advice_notice.dart';
import '../../widgets/impact.dart';
import '../../widgets/layout.dart';
import '../news/article_widgets.dart';

/// The weekly reports. The latest one is open; the weeks above it switch to another.
class ReportsScreen extends ConsumerStatefulWidget {
  final ScrollController? scroll;

  const ReportsScreen({super.key, this.scroll});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  final _weeks = ScrollController();
  String? _selectedId;

  String get _token => ref.read(authProvider).token ?? '';

  @override
  void initState() {
    super.initState();
    _weeks.addListener(() {
      if (_weeks.position.extentAfter < 200) ref.read(reportProvider.notifier).loadMore(_token);
    });
  }

  @override
  void dispose() {
    _weeks.dispose();
    super.dispose();
  }

  Future<void> _refresh() => ref.read(reportProvider.notifier).load(_token);

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(reportProvider);
    final reports = state.reports;
    final selected = reports.where((r) => r.id == _selectedId).firstOrNull ?? reports.firstOrNull;

    return Scaffold(
      appBar: AppBar(title: Text('Reports', style: context.text.headlineMedium)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (reports.length > 1)
            SingleChildScrollView(
              controller: _weeks,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: pageMargin),
              child: Row(
                spacing: 8,
                children: [
                  for (final report in reports)
                    ChoiceChip(
                      label: Text(formatPeriod(report.periodStart, report.periodEnd)),
                      showCheckmark: false,
                      selected: report.id == selected?.id,
                      onSelected: (_) => setState(() => _selectedId = report.id),
                    ),
                  if (state.isLoadingMore)
                    const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                controller: widget.scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 32),
                children: [
                  if (selected != null)
                    _Report(key: ValueKey(selected.id), report: selected, isLatest: selected.id == reports.first.id)
                  else if (state.isLoading)
                    const LoadingRows()
                  else if (state.error != null)
                    StateMessage.error(title: 'Your reports did not load', detail: state.error!, onRetry: _refresh)
                  else
                    const StateMessage(
                      icon: Icons.bar_chart_rounded,
                      title: 'Your first report comes on Sunday',
                      detail: 'Every week you get how your portfolio moved, which assets moved it and the '
                          'stories that mattered for them.',
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Report extends StatelessWidget {
  final ReportItem report;
  final bool isLatest;

  const _Report({super.key, required this.report, required this.isLatest});

  @override
  Widget build(BuildContext context) {
    final content = report.content;
    if (content == null) {
      return const StateMessage(title: 'This report could not be read', detail: 'The other weeks are not affected.');
    }
    final assets = [...content.portfolioPerformance]..sort((a, b) => b.changePct.compareTo(a.changePct));
    final largest = assets.fold(0.0, (most, a) => max(most, a.changePct.abs()));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(pageMargin, 20, pageMargin, 0),
          child: _Headline(
            period: '${formatPeriod(report.periodStart, report.periodEnd)}${isLatest ? ', latest week' : ''}',
            content: content,
            assets: assets,
          ),
        ),
        if (assets.isNotEmpty) ...[
          const SectionHeader('How your assets moved'),
          ...ruled([for (final a in assets) _AssetWeek(asset: a, largest: largest)]),
        ],
        const SectionHeader('Top stories'),
        if (content.topArticles.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: pageMargin),
            child: Text(
              'No stories reached your feed this week.',
              style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
            ),
          )
        else ...[
          ...ruled([for (final a in content.topArticles) _Story(a)]),
          const Padding(padding: EdgeInsets.fromLTRB(pageMargin, 14, pageMargin, 0), child: AdviceNotice()),
        ],
      ],
    );
  }
}

/// The week in one number and one sentence.
class _Headline extends StatelessWidget {
  final String period;
  final ReportContent content;

  /// Sorted from the largest gain to the largest loss.
  final List<AssetPerformance> assets;

  const _Headline({required this.period, required this.content, required this.assets});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pct = content.totalChangePct;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(period, style: context.text.bodySmall),
        const SizedBox(height: 4),
        if (assets.isEmpty)
          Text('No portfolio to compare this week', style: context.text.titleLarge)
        else ...[
          Row(
            children: [
              DirectionMark((pct * 100).round().sign, size: 20),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  formatPct(pct),
                  style: context.text.displaySmall?.copyWith(color: c.direction((pct * 100).round())),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Your portfolio went from ${formatAmount(content.totalValue7dAgo)} to '
            '${formatAmount(content.totalValueNow)}.${_movers()}',
            style: context.text.bodyLarge,
          ),
        ],
      ],
    );
  }

  String _movers() {
    if (assets.length < 2) return '';
    final best = assets.first;
    final worst = assets.last;
    final up = best.changePct > 0 ? 'rose the most' : 'held up best';
    final down = worst.changePct < 0 ? 'fell the most' : 'rose the least';
    return ' ${best.symbol} $up and ${worst.symbol} $down.';
  }
}

/// One asset's week: a bar to the right of the middle line for a gain, to the left
/// for a loss, and under it the stories about the asset and the strongest of them.
class _AssetWeek extends ConsumerWidget {
  final AssetPerformance asset;
  final double largest;

  const _AssetWeek({required this.asset, required this.largest});

  static String _stories(AssetNews news) {
    if (news.stories == 0) return 'No stories about it in your feed this week';
    final parts = [
      if (news.negative > 0) '${news.negative} negative',
      if (news.positive > 0) '${news.positive} positive',
      if (news.neutral > 0) '${news.neutral} neutral',
    ];
    return '${news.stories} ${news.stories == 1 ? 'story' : 'stories'}: ${parts.join(', ')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final news = asset.news;
    final top = news?.top;
    final color = c.direction((asset.changePct * 100).round());

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: pageMargin),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(fit: BoxFit.scaleDown, child: Text(asset.symbol, style: context.text.titleSmall)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(formatAmount(asset.valueNow), style: context.text.labelSmall),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 4,
                  child: CustomPaint(
                    size: const Size.fromHeight(18),
                    painter: _ChangeBarPainter(largest == 0 ? 0 : asset.changePct / largest, color, c.outline),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: ChangeText(asset.changePct, style: context.text.titleSmall),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (news != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(pageMargin, 6, pageMargin, 0),
              child: Text(_stories(news), style: context.text.bodySmall),
            ),
          if (top != null)
            InkWell(
              onTap: () => openFeedArticle(context, ref, top.id),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(pageMargin, 8, 12, 8),
                child: Row(
                  children: [
                    DirectionMark.of(top.impact),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        top.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.labelMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.chevron_right_rounded, size: 22, color: c.muted),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ChangeBarPainter extends CustomPainter {
  /// From -1, the longest bar to the left, to 1, the longest to the right.
  final double share;
  final Color color;
  final Color axis;

  _ChangeBarPainter(this.share, this.color, this.axis);

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.width / 2;
    final length = (middle - 1) * share;
    canvas.drawRect(
      Rect.fromLTRB(min(middle, middle + length), 3, max(middle, middle + length), size.height - 3),
      Paint()..color = color,
    );
    canvas.drawRect(Rect.fromLTWH(middle - 0.5, 0, 1, size.height), Paint()..color = axis);
  }

  @override
  bool shouldRepaint(_ChangeBarPainter old) => old.share != share || old.color != color || old.axis != axis;
}

class _Story extends ConsumerWidget {
  final ArticleSummary article;

  const _Story(this.article);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = article.id;
    final severity = article.severity;
    return InkWell(
      onTap: id == null ? null : () => openFeedArticle(context, ref, id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: pageMargin, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (article.source != null) ...[
              Text(cleanSource(article.source!), style: context.text.labelSmall),
              const SizedBox(height: 4),
            ],
            if (article.title != null)
              Text(article.title!, maxLines: 3, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
            if (article.summary != null) ...[
              const SizedBox(height: 4),
              Text(
                article.summary!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
              ),
            ],
            if (severity != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  ExcludeSemantics(child: ImpactBars(severity)),
                  const SizedBox(width: 6),
                  Flexible(child: Text('${severityLabel(severity)} impact', style: context.text.labelMedium)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
