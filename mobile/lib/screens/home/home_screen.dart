import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/money.dart';
import '../../core/severity.dart';
import '../../core/theme.dart';
import '../../data/models/alert_models.dart';
import '../../data/models/asset_catalog.dart';
import '../../data/models/portfolio_models.dart';
import '../../data/models/watchlist_models.dart';
import '../../providers/alert_provider.dart';
import '../../providers/alert_settings_provider.dart';
import '../../providers/asset_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/news_provider.dart';
import '../../providers/portfolio_provider.dart';
import '../../providers/watchlist_provider.dart';
import '../../widgets/asset_logo.dart';
import '../../widgets/brand.dart';
import '../../widgets/impact.dart';
import '../../widgets/layout.dart';
import '../../widgets/value_chart.dart';
import '../alerts/alerts_screen.dart';
import '../news/asset_news_screen.dart';
import '../topics/topics_screen.dart';
import 'asset_picker.dart';
import 'holding_sheet.dart';
import 'welcome.dart';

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

/// What the user's portfolio is worth, which of their assets have important news today,
/// and the assets themselves. The stories are on the asset's page and in News.
class HomeScreen extends ConsumerStatefulWidget {
  final ScrollController? scroll;

  /// Switches to the News tab.
  final VoidCallback? onOpenNews;

  const HomeScreen({super.key, this.scroll, this.onOpenNews});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// Until the first answer, an empty list does not mean the user has no assets.
  bool _loaded = false;

  String get _token => ref.read(authProvider).token ?? '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      ref.read(alertProvider.notifier).load(_token);
      ref.read(alertSettingsProvider.notifier).load(_token);
      await _loadAssets();
      if (mounted) setState(() => _loaded = true);
    });
  }

  Future<void> _loadAssets() => Future.wait([
        ref.read(portfolioProvider.notifier).load(_token),
        ref.read(watchlistProvider.notifier).load(_token),
      ]);

  Future<void> _refresh() async {
    ref.invalidate(portfolioHistoryProvider);
    await Future.wait([
      _loadAssets(),
      ref.read(alertProvider.notifier).load(_token),
      ref.read(alertSettingsProvider.notifier).load(_token),
      ref.read(newsProvider.notifier).refresh(_token),
    ]);
  }

  void _openCategory(String category) {
    ref.read(newsProvider.notifier).setCategory(_token, category);
    widget.onOpenNews?.call();
  }

  Future<void> _addHolding() async {
    final asset = await pickAsset(context, title: 'Add to your portfolio');
    if (asset == null || !mounted) return;
    await showAppSheet<void>(context, HoldingSheet.add(asset: asset));
  }

  Future<void> _addWatched() async {
    final asset = await pickAsset(context, title: 'Add to your watchlist');
    if (asset != null && mounted) await addToWatchlist(context, ref, asset.symbol);
  }

  Future<bool> _removeHolding(PortfolioAsset asset) => removeHolding(context, ref, asset);

  Future<bool> _removeWatched(WatchlistItem item) => removeWatched(context, ref, item);

  @override
  Widget build(BuildContext context) {
    final portfolio = ref.watch(portfolioProvider);
    final watchlist = ref.watch(watchlistProvider);
    final today = todayImpactAlerts(ref.watch(alertProvider).alerts);
    final names = {
      for (final a in ref.watch(assetCatalogProvider).valueOrNull ?? const <AssetInfo>[]) a.symbol: a.name,
    };
    final tracked = {
      for (final a in portfolio.assets) a.assetSymbol,
      for (final w in watchlist.items) w.assetSymbol,
    };
    // Each asset once, with the strongest of its stories.
    final impacted = <String, int>{};
    for (final alert in today) {
      final symbol = alert.assetSymbol;
      if (symbol != null && tracked.contains(symbol)) impacted.putIfAbsent(symbol, () => alert.severity ?? 3);
    }

    // With assets on screen a failed refresh keeps them and says so here.
    ref.listen(portfolioProvider.select((s) => s.isLoading ? null : s.error), (_, error) {
      if (error != null && _loaded) showMessage(context, error);
    });

    final hasHoldings = portfolio.assets.isNotEmpty;
    final hasWatched = watchlist.items.isNotEmpty;
    final error = portfolio.error ?? watchlist.error;

    final List<Widget> content;
    if (!hasHoldings && !hasWatched && !_loaded) {
      content = const [LoadingRows()];
    } else if (!hasHoldings && !hasWatched && error != null) {
      content = [StateMessage.error(title: 'Your assets did not load', detail: error, onRetry: _refresh)];
    } else if (!hasHoldings && !hasWatched) {
      content = [Welcome(onAddHolding: _addHolding, onSearch: _addWatched)];
    } else {
      content = [
        if (hasHoldings) PortfolioSummary(state: portfolio),
        if (impacted.isNotEmpty) _ImpactedAssets(levels: impacted),
        SectionHeader('Holdings', action: _AddButton(tooltip: 'Add a holding', onPressed: _addHolding)),
        if (!hasHoldings && portfolio.error != null)
          _NotLoaded('Your holdings did not load.', onRetry: _refresh)
        else if (!hasHoldings)
          const _Hint('Add what you own to see its value, profit and news here.')
        else
          ...ruled([
            for (final asset in portfolio.assets)
              _Removable(
                key: Key(asset.id),
                onRemove: () => _removeHolding(asset),
                child: _AssetRow(
                  symbol: asset.assetSymbol,
                  subtitle: names[asset.assetSymbol] ?? assetTypeLabel(asset.assetType),
                  amount: asset.currentValue != null ? formatAmount(asset.currentValue!) : '–',
                  changePct: asset.dailyChangePct,
                  onTap: () => openAssetPage(context, ref, asset.assetSymbol),
                ),
              ),
          ]),
        SectionHeader('Watchlist', action: _AddButton(tooltip: 'Add to your watchlist', onPressed: _addWatched)),
        if (!hasWatched && watchlist.error != null)
          _NotLoaded('Your watchlist did not load.', onRetry: _refresh)
        else if (!hasWatched)
          const _Hint('Add an asset you do not own to follow its price and news.')
        else
          ...ruled([
            for (final item in watchlist.items)
              _Removable(
                key: Key(item.id),
                onRemove: () => _removeWatched(item),
                child: _AssetRow(
                  symbol: item.assetSymbol,
                  subtitle: names[item.assetSymbol] ?? assetTypeLabel(item.assetType),
                  amount: item.currentPrice != null ? formatPrice(item.currentPrice!) : '–',
                  changePct: item.priceChangePct,
                  onTap: () => openAssetPage(context, ref, item.assetSymbol),
                ),
              ),
          ]),
        _Interests(onOpen: _openCategory, onEdit: () => openInterests(context, ref), onRetry: _refresh),
      ];
    }

    return Scaffold(
      appBar: AppBar(title: const Wordmark(), actions: const [_AlertsButton(), SizedBox(width: 8)]),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          controller: widget.scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 32),
          children: [_SearchField(onTap: () => searchAssetNews(context)), ...content],
        ),
      ),
    );
  }
}

class _AddButton extends StatelessWidget {
  final String tooltip;
  final VoidCallback onPressed;

  const _AddButton({required this.tooltip, required this.onPressed});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: TextButton.icon(onPressed: onPressed, icon: const Icon(Icons.add_rounded, size: 20), label: const Text('Add')),
      );
}

class _Hint extends StatelessWidget {
  final String text;

  const _Hint(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: pageMargin),
        child: Text(text, style: context.text.bodyMedium?.copyWith(color: context.colors.muted)),
      );
}

/// One section that failed while the rest of Home loaded; it must not look empty.
class _NotLoaded extends StatelessWidget {
  final String text;
  final VoidCallback onRetry;

  const _NotLoaded(this.text, {required this.onRetry});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: pageMargin, right: pageMargin - 12),
        child: Row(
          children: [
            Expanded(child: Text(text, style: context.text.bodyMedium?.copyWith(color: context.colors.muted))),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      );
}

/// Opens the asset search. Looks like a field so its purpose is readable, unlike an icon.
class _SearchField extends StatelessWidget {
  final VoidCallback onTap;

  const _SearchField({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(pageMargin, 6, pageMargin, 0),
      child: Semantics(
        button: true,
        child: Material(
          color: c.wash,
          borderRadius: BorderRadius.circular(8),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                children: [
                  Icon(Icons.search_rounded, size: 20, color: c.muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Search news about any asset',
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyMedium?.copyWith(color: c.muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the portfolio is worth, today's move and its last 30 days. Dragging along
/// the line shows the value on that day in place of today's.
class PortfolioSummary extends ConsumerStatefulWidget {
  final PortfolioState state;

  const PortfolioSummary({super.key, required this.state});

  @override
  ConsumerState<PortfolioSummary> createState() => _PortfolioSummaryState();
}

class _PortfolioSummaryState extends ConsumerState<PortfolioSummary> {
  PortfolioPoint? _picked;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final picked = _picked;
    final history = ref.watch(portfolioHistoryProvider).valueOrNull ?? const <PortfolioPoint>[];
    final c = context.colors;
    final strong = context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w700);

    Widget change(double amount, double pct, String label) => Text.rich(
          TextSpan(children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(right: 5),
                child: DirectionMark((amount * 100).round().sign, size: 10),
              ),
            ),
            TextSpan(
              text: '${formatAmount(amount, signed: true)} (${formatPct(pct)})',
              style: strong?.copyWith(color: c.direction((amount * 100).round())),
            ),
            TextSpan(text: '  $label', style: context.text.bodyMedium?.copyWith(color: c.muted)),
          ]),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(pageMargin, 18, pageMargin, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            picked == null ? 'Portfolio value' : 'Value at the close on ${formatDay(picked.date)}',
            style: context.text.bodySmall,
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              formatAmount(picked?.value ?? state.totalValue),
              style: context.text.displaySmall?.copyWith(fontSize: 30),
            ),
          ),
          const SizedBox(height: 4),
          change(state.totalDailyChange, state.totalDailyChangePct, 'today'),
          const SizedBox(height: 2),
          change(state.totalPnl, state.totalPnlPct, 'since you bought'),
          if (state.unpriced > 0) ...[
            const SizedBox(height: 4),
            Text(
              state.unpriced == 1
                  ? '1 holding has no price right now and is not counted'
                  : '${state.unpriced} holdings have no price right now and are not counted',
              style: context.text.bodySmall,
            ),
          ],
          if (history.length >= 2) ...[
            const SizedBox(height: 10),
            ValueChart(points: history, onPick: (point) => setState(() => _picked = point)),
          ],
        ],
      ),
    );
  }
}

/// The held and watched assets with important news today, the strongest first. Each one
/// opens its page, where the stories are.
class _ImpactedAssets extends ConsumerWidget {
  final Map<String, int> levels;

  const _ImpactedAssets({required this.levels});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
        padding: const EdgeInsets.fromLTRB(pageMargin, 18, pageMargin, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text('Impacted assets today', textAlign: TextAlign.center, style: context.text.bodySmall),
            ),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 16,
              children: [
                for (final MapEntry(key: symbol, value: level) in levels.entries)
                  _ImpactedAsset(
                    symbol: symbol,
                    level: level,
                    onTap: () => openAssetPage(context, ref, symbol),
                  ),
              ],
            ),
          ],
        ),
      );
}

class _ImpactedAsset extends StatelessWidget {
  final String symbol;
  final int level;
  final VoidCallback onTap;

  const _ImpactedAsset({required this.symbol, required this.level, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AssetLogo(symbol, size: 30),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(symbol, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.labelLarge),
                      Text(severityLabel(level), style: context.text.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Every category and own topic the user follows, in the order they were followed,
/// each opening News filtered by it.
class _Interests extends ConsumerWidget {
  final void Function(String category) onOpen;
  final VoidCallback onEdit;
  final VoidCallback onRetry;

  const _Interests({required this.onOpen, required this.onEdit, required this.onRetry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final news = ref.watch(newsProvider);
    final followed = news.categories.where((c) => c.followed).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader('Your interests', action: TextButton(onPressed: onEdit, child: const Text('Edit'))),
        if (followed.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: pageMargin),
            child: ChipWrap(
              children: [
                for (final category in followed)
                  ActionChip(label: Text(category.name), onPressed: () => onOpen(category.name)),
              ],
            ),
          )
        else if (news.error != null)
          _NotLoaded('Your interests did not load.', onRetry: onRetry)
        // Until the list has loaded, nothing is said about what is followed.
        else if (!news.isLoading)
          const _Hint('Follow categories or write your own topics to get their news.'),
      ],
    );
  }
}

/// A row removed by swiping it to the left, after [onRemove] confirms. The asset's
/// page has the same action as a button.
class _Removable extends StatelessWidget {
  final Future<bool> Function() onRemove;
  final Widget child;

  const _Removable({required Key key, required this.onRemove, required this.child}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: key!,
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: pageMargin),
        color: context.colors.loss,
        child: Text('Remove', style: context.text.labelLarge?.copyWith(color: context.colors.paper)),
      ),
      confirmDismiss: (_) => onRemove(),
      child: child,
    );
  }
}

/// One asset: who it is on the left, what it is worth and how it moved today on the
/// right.
class _AssetRow extends StatelessWidget {
  final String symbol;
  final String subtitle;
  final String amount;
  final double? changePct;
  final VoidCallback onTap;

  const _AssetRow({
    required this.symbol,
    required this.subtitle,
    required this.amount,
    required this.changePct,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final numbers = Column(
      crossAxisAlignment: largeText ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        Text(amount, style: context.text.titleSmall),
        const SizedBox(height: 2),
        ChangeText(changePct),
      ],
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: pageMargin, vertical: 12),
        child: Row(
          children: [
            AssetLogo(symbol),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(symbol, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
                  const SizedBox(height: 2),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                  // Side by side, large text would leave no room for the name.
                  if (largeText) ...[const SizedBox(height: 4), numbers],
                ],
              ),
            ),
            if (!largeText) ...[const SizedBox(width: 12), numbers],
          ],
        ),
      ),
    );
  }
}

class _AlertsButton extends ConsumerWidget {
  const _AlertsButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(alertProvider).unreadCount;
    final c = context.colors;
    return IconButton(
      tooltip: count == 0 ? 'Alerts' : 'Alerts, $count new',
      icon: Badge(
        isLabelVisible: count > 0,
        backgroundColor: c.accent,
        textColor: c.onAccent,
        label: Text(count > 9 ? '9+' : '$count'),
        child: const Icon(Icons.notifications_none_rounded, size: 26),
      ),
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AlertsScreen())),
    );
  }
}
