import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../core/severity.dart';
import '../../core/theme.dart';
import '../../data/models/news_models.dart';
import '../../data/repositories/news_repository.dart';
import '../../providers/auth_provider.dart';
import '../../providers/news_provider.dart';
import '../../providers/portfolio_provider.dart';
import '../../providers/watchlist_provider.dart';
import '../../widgets/advice_notice.dart';
import '../../widgets/impact.dart';
import '../../widgets/layout.dart';
import '../alerts/alert_row.dart';
import 'asset_news_screen.dart';

/// The symbols the user owns or follows.
Set<String> watchOwnSymbols(WidgetRef ref) => {
      for (final a in ref.watch(portfolioProvider).assets) a.assetSymbol,
      for (final i in ref.watch(watchlistProvider).items) i.assetSymbol,
    };

List<AssetImpact> _strongestFirst(Iterable<AssetImpact> impacts) =>
    impacts.toList()..sort((a, b) => b.severity.compareTo(a.severity));

/// One story in a list. What it means for the user's own assets comes first; a story
/// that touches none of them shows its overall level instead.
class ArticleRow extends ConsumerWidget {
  final FeedArticle article;
  final VoidCallback onTap;

  const ArticleRow({super.key, required this.article, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final own = watchOwnSymbols(ref);
    // Every related asset has an impact, so none of the user's assets is left out.
    final myImpacts = _strongestFirst(article.assetImpacts.where((i) => own.contains(i.symbol)));
    final source = article.source == null ? null : cleanSource(article.source!);
    final time = timeAgo(article.publishedAt);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(pageMargin, 16, pageMargin, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (!article.read) ...[const UnreadDot(), const SizedBox(width: 8)],
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      if (source != null)
                        TextSpan(text: source),
                      if (source != null && article.sources.length > 1)
                        TextSpan(
                          text: ' +${article.sources.length - 1}',
                          style: TextStyle(color: c.ink, fontWeight: FontWeight.w700),
                        ),
                      if (time.isNotEmpty) TextSpan(text: source == null ? time : ' · $time'),
                      if (article.isManual) const TextSpan(text: ' · Your source'),
                      if (article.analyzedByName != null) ...[
                        const TextSpan(text: ' · '),
                        TextSpan(text: article.analyzedByName, style: TextStyle(color: c.model)),
                      ],
                    ]),
                    style: context.text.labelSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              article.title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: article.read
                  ? context.text.titleMedium?.copyWith(fontWeight: FontWeight.w500)
                  : context.text.titleMedium,
            ),
            if (article.analysisFailed) ...[const SizedBox(height: 6), const _AnalysisFailedNote()],
            if (article.summary != null) ...[
              const SizedBox(height: 5),
              Text(
                article.summary!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.text.bodyMedium?.copyWith(color: c.muted),
              ),
            ],
            if (myImpacts.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final i in myImpacts) AssetImpactTag(symbol: i.symbol, impact: i.impact, severity: i.severity),
                ],
              ),
            ] else if (article.severity != null) ...[
              const SizedBox(height: 10),
              _Verdict(severity: article.severity, sentiment: article.sentimentLabel),
            ],
            if (article.matchedTopics.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('You follow ${article.matchedTopics.take(2).join(' and ')}', style: context.text.labelSmall),
            ],
          ],
        ),
      ),
    );
  }
}

/// A story's overall importance and direction, in words next to the marks.
class _Verdict extends StatelessWidget {
  final int? severity;
  final String? sentiment;

  const _Verdict({required this.severity, required this.sentiment});

  @override
  Widget build(BuildContext context) {
    final style = context.text.labelMedium;
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        if (severity != null)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(child: ImpactBars(severity!)),
              const SizedBox(width: 6),
              Text('${severityLabel(severity!)} impact', style: style),
            ],
          ),
        if (sentiment != null) DirectionWord(sentiment!),
      ],
    );
  }
}

/// "▲ Positive": an analysis direction as a mark and a word.
class DirectionWord extends StatelessWidget {
  final String word;

  const DirectionWord(this.word, {super.key});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          DirectionMark.of(word),
          const SizedBox(width: 6),
          Text(
            capitalize(word.toLowerCase()),
            style: context.text.labelMedium
                ?.copyWith(color: context.colors.direction(DirectionMark.directionOf(word))),
          ),
        ],
      );
}

class _AnalysisFailedNote extends StatelessWidget {
  const _AnalysisFailedNote();

  @override
  Widget build(BuildContext context) => Text(
        'None of your models could analyze this story.',
        style: context.text.bodySmall?.copyWith(color: context.colors.caution),
      );
}

void showArticle(BuildContext context, FeedArticle article) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ArticleScreen(article: article)));

/// Opens a story of the user's feed by its id, for alerts, pushes and reports.
void openFeedArticle(BuildContext context, WidgetRef ref, String articleId) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ArticleLoader(articleId)));

class _ArticleLoader extends ConsumerStatefulWidget {
  final String articleId;

  const _ArticleLoader(this.articleId);

  @override
  ConsumerState<_ArticleLoader> createState() => _ArticleLoaderState();
}

class _ArticleLoaderState extends ConsumerState<_ArticleLoader> {
  FeedArticle? _article;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = ref.read(authProvider).token ?? '';
    final news = ref.read(newsProvider.notifier);
    try {
      final article = await ref.read(newsRepositoryProvider).getArticle(token, widget.articleId);
      if (!mounted) return;
      setState(() => _article = article);
      if (!article.read) news.markRead(token, article.id);
    } on NewsException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Network error. Please try again.');
    }
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final article = _article;
    if (article != null) return ArticleScreen(article: article);
    return Scaffold(
      appBar: AppBar(),
      body: _error == null
          ? const LoadingRows(count: 3)
          : SingleChildScrollView(
              child: StateMessage.error(title: 'The story did not open', detail: _error!, onRetry: _retry),
            ),
    );
  }
}

/// One story in full. When several models analyzed it, the page switches between
/// their analyses; the feed entry itself keeps the analysis it was delivered with.
class ArticleScreen extends ConsumerStatefulWidget {
  final FeedArticle article;

  const ArticleScreen({super.key, required this.article});

  @override
  ConsumerState<ArticleScreen> createState() => _ArticleScreenState();
}

class _ArticleScreenState extends ConsumerState<ArticleScreen> {
  List<ArticleAnalysis> _analyses = const [];
  late String? _selected = widget.article.analyzedBy;

  FeedArticle get article => widget.article;

  @override
  void initState() {
    super.initState();
    _loadAnalyses();
  }

  Future<void> _loadAnalyses() async {
    final token = ref.read(authProvider).token ?? '';
    try {
      final analyses = await ref.read(newsRepositoryProvider).getAnalyses(token, article.id);
      if (mounted) setState(() => _analyses = analyses);
    } catch (_) {
      // The page still shows the analysis the article came with.
    }
  }

  ArticleAnalysis? get _other =>
      _selected == article.analyzedBy ? null : _analyses.where((a) => a.provider == _selected).firstOrNull;

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    final opened = uri != null &&
        await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((Object _) => false);
    if (!opened && mounted) showMessage(context, 'The link could not be opened.');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final other = _other;
    final sentiment = other != null ? other.sentimentLabel : article.sentimentLabel;
    final severity = other != null ? other.severity : article.severity;
    final summary = other != null ? other.summary : article.summary;
    final impacts = other != null ? other.assetImpacts : article.assetImpacts;
    final own = watchOwnSymbols(ref);
    final mine = _strongestFirst(impacts.where((i) => own.contains(i.symbol)));
    final rest = _strongestFirst(impacts.where((i) => !own.contains(i.symbol)));
    final source = article.source == null ? null : cleanSource(article.source!);
    final meta = [
      ?source,
      if (article.publishedAt != null) timeAgo(article.publishedAt),
      if (article.isManual) 'Your source',
    ].where((part) => part.isNotEmpty).join(' · ');

    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(pageMargin, 0, pageMargin, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (meta.isNotEmpty) Text(meta, style: context.text.bodySmall),
                const SizedBox(height: 8),
                Semantics(header: true, child: Text(article.title, style: context.text.headlineMedium)),
                if (article.analysisFailed) ...[const SizedBox(height: 12), const _AnalysisFailedNote()],
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  alignment: Alignment.topLeft,
                  child: _analyses.length > 1
                      ? Padding(
                          padding: const EdgeInsets.only(top: 20),
                          child: _ModelPicker(
                            analyses: _analyses,
                            selected: _selected,
                            onSelect: (provider) => setState(() => _selected = provider),
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                ),
                if (article.isFallback && other == null) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: c.cautionWash, borderRadius: BorderRadius.circular(8)),
                    child: Text(
                      'Your model had no analysis for this story, so this one is from '
                      '${article.analyzedByName ?? 'another model'}.',
                      style: context.text.bodySmall?.copyWith(color: c.caution),
                    ),
                  ),
                ],
                if (severity != null || (sentiment != null && !article.analysisFailed)) ...[
                  const SizedBox(height: 18),
                  _Verdict(severity: severity, sentiment: sentiment),
                ],
                if (summary != null) ...[const SizedBox(height: 10), Text(summary, style: context.text.bodyLarge)],
                if (_analyses.length <= 1 && article.analyzedByName != null) ...[
                  const SizedBox(height: 10),
                  Text.rich(
                    TextSpan(
                      text: 'Analyzed by ',
                      children: [TextSpan(text: article.analyzedByName, style: TextStyle(color: c.model))],
                    ),
                    style: context.text.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          if (mine.isNotEmpty) ...[
            const SectionHeader('Your assets'),
            ...ruled([for (final i in mine) _ImpactRow(i)]),
          ],
          if (rest.isNotEmpty) ...[
            SectionHeader(mine.isEmpty ? 'Assets it affects' : 'Other assets'),
            ...ruled([for (final i in rest) _ImpactRow(i)]),
          ],
          if (summary != null || impacts.isNotEmpty)
            const Padding(padding: EdgeInsets.fromLTRB(pageMargin, 16, pageMargin, 0), child: AdviceNotice()),
          if (article.sources.length > 1) ...[
            SectionHeader('Reported by ${article.sources.length} outlets'),
            ...ruled([for (final s in article.sources) _OutletRow(source: s, onTap: () => _openUrl(s.url))]),
          ],
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(color: c.paper, border: Border(top: BorderSide(color: c.rule))),
        child: SafeArea(
          minimum: const EdgeInsets.only(bottom: 10),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(pageMargin, 10, pageMargin, 0),
            child: FilledButton(
              onPressed: () => _openUrl(article.url),
              child: Text(
                source == null ? 'Read the full story' : 'Read the full story at $source',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The models that read the story, each with its own direction and level, so they can
/// be compared before one is opened.
class _ModelPicker extends StatelessWidget {
  final List<ArticleAnalysis> analyses;
  final String? selected;
  final ValueChanged<String> onSelect;

  const _ModelPicker({required this.analyses, required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Compare models', style: context.text.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final a in analyses) _tab(context, a)],
        ),
      ],
    );
  }

  Widget _tab(BuildContext context, ArticleAnalysis analysis) {
    final c = context.colors;
    final isSelected = analysis.provider == selected;
    final shape = BorderRadius.circular(8);
    final verdict = [
      if (analysis.sentimentLabel != null) analysis.sentimentLabel!.toLowerCase(),
      if (analysis.severity != null) '${severityLabel(analysis.severity!)} impact',
    ].join(', ');
    return Semantics(
      button: true,
      selected: isSelected,
      label: '${analysis.providerName}: $verdict',
      excludeSemantics: true,
      onTap: () => onSelect(analysis.provider),
      child: Material(
        color: isSelected ? c.accentWash : c.paper,
        shape: RoundedRectangleBorder(
          borderRadius: shape,
          side: BorderSide(color: isSelected ? c.accent : c.outline, width: isSelected ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onSelect(analysis.provider),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  analysis.providerName,
                  style: context.text.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: isSelected ? c.accent : c.ink,
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DirectionMark.of(analysis.sentimentLabel),
                    const SizedBox(width: 6),
                    if (analysis.severity != null) ImpactBars(analysis.severity!, height: 11),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What the story means for one asset, and the model's reason.
class _ImpactRow extends ConsumerWidget {
  final AssetImpact impact;

  const _ImpactRow(this.impact);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return InkWell(
      onTap: () => openAssetPage(context, ref, impact.symbol),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(pageMargin, 14, 12, 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 14,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(impact.symbol, style: context.text.titleSmall),
                      _Verdict(severity: impact.severity, sentiment: impact.impact),
                    ],
                  ),
                  if (impact.reason.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(impact.reason, style: context.text.bodyMedium),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, size: 22, color: context.colors.muted),
          ],
        ),
      ),
    );
  }
}

class _OutletRow extends StatelessWidget {
  final ArticleSource source;
  final VoidCallback onTap;

  const _OutletRow({required this.source, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: pageMargin, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (source.source != null) Text(cleanSource(source.source!), style: context.text.labelSmall),
                  const SizedBox(height: 2),
                  Text(source.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Icon(Icons.open_in_new_rounded, size: 18, color: context.colors.muted, semanticLabel: 'Opens the browser'),
          ],
        ),
      ),
    );
  }
}
