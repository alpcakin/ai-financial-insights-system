import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/models/asset_catalog.dart';
import '../../data/models/news_models.dart';
import '../../data/models/portfolio_models.dart';
import '../../data/models/watchlist_models.dart';
import '../../providers/alert_settings_provider.dart';
import '../../providers/asset_news_provider.dart';
import '../../providers/asset_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/news_provider.dart';
import '../../providers/portfolio_provider.dart';
import '../../providers/watchlist_provider.dart';
import '../../widgets/asset_logo.dart';
import '../../widgets/impact.dart';
import '../../widgets/info_tip.dart';
import '../../widgets/layout.dart';
import '../home/alert_setting_sheet.dart';
import '../home/asset_picker.dart';
import '../home/holding_sheet.dart';
import 'article_widgets.dart';

/// Opens the page of an asset known only by its symbol, such as one from the
/// portfolio, the watchlist or an alert. Its name comes from the catalog.
void openAssetPage(BuildContext context, WidgetRef ref, String symbol) {
  final catalog = ref.read(assetCatalogProvider).valueOrNull ?? const <AssetInfo>[];
  final known = catalog.where((a) => a.symbol == symbol);
  final asset = known.isEmpty ? AssetInfo(symbol: symbol, name: '', type: '') : known.first;
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => AssetNewsScreen(asset: asset)));
}

/// Lets the user pick any asset, then opens its page.
Future<void> searchAssetNews(BuildContext context) async {
  final asset = await pickAsset(context, title: 'Search news by asset');
  if (asset == null || !context.mounted) return;
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => AssetNewsScreen(asset: asset)));
}

Future<void> addToWatchlist(BuildContext context, WidgetRef ref, String symbol) async {
  try {
    await ref.read(watchlistProvider.notifier).add(ref.read(authProvider).token ?? '', symbol: symbol);
    if (context.mounted) showMessage(context, '$symbol is on your watchlist. New stories about it will reach your feed.');
  } catch (_) {
    if (context.mounted) showMessage(context, ref.read(watchlistProvider).error ?? '$symbol could not be added.');
  }
}

/// Returns whether the holding is gone.
Future<bool> removeHolding(BuildContext context, WidgetRef ref, PortfolioAsset holding) async {
  final symbol = holding.assetSymbol;
  final confirmed = await confirmRemoval(
    context,
    title: 'Remove $symbol?',
    message: '${formatQuantity(holding.quantity)} $symbol will be removed from your portfolio.',
    action: 'Remove',
  );
  if (!confirmed || !context.mounted) return false;
  try {
    await ref.read(portfolioProvider.notifier).remove(ref.read(authProvider).token ?? '', id: holding.id);
    if (context.mounted) showMessage(context, '$symbol removed from your portfolio');
    return true;
  } catch (_) {
    if (context.mounted) showMessage(context, ref.read(portfolioProvider).error ?? '$symbol could not be removed.');
    return false;
  }
}

/// Returns whether the asset is off the watchlist.
Future<bool> removeWatched(BuildContext context, WidgetRef ref, WatchlistItem item) async {
  final symbol = item.assetSymbol;
  final confirmed = await confirmRemoval(
    context,
    title: 'Stop watching $symbol?',
    message: '$symbol will be removed from your watchlist.',
    action: 'Stop watching',
  );
  if (!confirmed || !context.mounted) return false;
  try {
    await ref.read(watchlistProvider.notifier).remove(ref.read(authProvider).token ?? '', id: item.id);
    if (context.mounted) showMessage(context, '$symbol removed from your watchlist');
    return true;
  } catch (_) {
    if (context.mounted) showMessage(context, ref.read(watchlistProvider).error ?? '$symbol could not be removed.');
    return false;
  }
}

/// One asset: its price, the user's holding or watch and its price alert, then
/// its recent stored news. The feed is not involved: nothing shown here is
/// written to it, and adding the asset only affects news that comes later.
class AssetNewsScreen extends ConsumerStatefulWidget {
  final AssetInfo asset;

  const AssetNewsScreen({super.key, required this.asset});

  @override
  ConsumerState<AssetNewsScreen> createState() => _AssetNewsScreenState();
}

class _AssetNewsScreenState extends ConsumerState<AssetNewsScreen> {
  final _scroll = ScrollController();
  bool _adding = false;

  String get _symbol => widget.asset.symbol;
  String get _token => ref.read(authProvider).token ?? '';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(assetNewsProvider(_symbol).notifier).load(_token);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 400) {
      ref.read(assetNewsProvider(_symbol).notifier).loadMore(_token);
    }
  }

  /// The catalog is read only when the page was opened without the name.
  AssetInfo _asset() {
    if (widget.asset.name.isNotEmpty) return widget.asset;
    final catalog = ref.watch(assetCatalogProvider).valueOrNull ?? const <AssetInfo>[];
    return catalog.where((a) => a.symbol == _symbol).firstOrNull ?? widget.asset;
  }

  Future<void> _pickAnother() async {
    final asset = await pickAsset(context, title: 'Search news by asset');
    if (asset == null || !mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => AssetNewsScreen(asset: asset)));
  }

  Future<void> _watch() async {
    setState(() => _adding = true);
    await addToWatchlist(context, ref, _symbol);
    if (mounted) setState(() => _adding = false);
  }

  void _open(FeedArticle article) {
    if (!article.read) {
      // Only marks anything when the story is also in the feed.
      ref.read(newsProvider.notifier).markRead(_token, article.id);
      ref.read(assetNewsProvider(_symbol).notifier).showAsRead(article.id);
    }
    showArticle(context, article);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(assetNewsProvider(_symbol));
    Future<void> reload() => ref.read(assetNewsProvider(_symbol).notifier).load(_token);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Text(_symbol),
        actions: [
          IconButton(
            icon: const Icon(Icons.search_rounded),
            tooltip: 'Search another asset',
            onPressed: _pickAnother,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            _AssetHeader(asset: _asset(), adding: _adding, onWatch: _watch),
            const SectionHeader(
              'News, last 30 days',
              info: InfoTip('Every story your model tagged with this asset, including the low-impact ones '
                  'that your feed leaves out.'),
            ),
            if (state.isLoading && state.articles.isEmpty)
              const LoadingRows(count: 4)
            else if (state.error != null && state.articles.isEmpty)
              StateMessage.error(title: 'The news did not load', detail: state.error!, onRetry: reload)
            else if (state.articles.isEmpty)
              const StateMessage(
                icon: Icons.article_outlined,
                title: 'No news yet',
                detail: 'No story about this asset was analyzed in the last 30 days.',
              )
            else ...[
              ...ruled([for (final a in state.articles) ArticleRow(article: a, onTap: () => _open(a))]),
              if (state.isLoadingMore) const LoadingMore(),
            ],
          ],
        ),
      ),
    );
  }
}

/// The asset's price, the user's holding or watch, what can be done with it and its
/// price alert. An asset the user does not track offers to follow or add it.
class _AssetHeader extends ConsumerWidget {
  final AssetInfo asset;
  final bool adding;
  final VoidCallback onWatch;

  const _AssetHeader({required this.asset, required this.adding, required this.onWatch});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final symbol = asset.symbol;
    final portfolio = ref.watch(portfolioProvider);
    final watchlist = ref.watch(watchlistProvider);
    final holding = portfolio.assets.where((a) => a.assetSymbol == symbol).firstOrNull;
    final watched = watchlist.items.where((i) => i.assetSymbol == symbol).firstOrNull;
    final tracked = holding != null || watched != null;
    final busy = adding || watchlist.isLoading || portfolio.isLoading;
    final price = holding?.currentPrice ?? watched?.currentPrice;
    final type = asset.type.isNotEmpty ? asset.type : holding?.assetType ?? watched?.assetType ?? '';
    void addHolding() => showAppSheet<void>(context, HoldingSheet.add(asset: asset));

    return Padding(
      padding: const EdgeInsets.fromLTRB(pageMargin, 8, pageMargin, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AssetLogo(symbol, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(asset.name.isEmpty ? symbol : asset.name, style: context.text.titleMedium),
                    if (type.isNotEmpty) Text(assetTypeLabel(type), style: context.text.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          if (tracked) ...[
            const SizedBox(height: 16),
            if (price == null)
              Text('No price right now', style: context.text.titleLarge)
            else
              Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(formatPrice(price), style: context.text.displaySmall),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ChangeText(holding != null ? holding.dailyChangePct : watched!.priceChangePct,
                          style: context.text.titleSmall),
                      const SizedBox(width: 6),
                      Text('today', style: context.text.bodyMedium?.copyWith(color: context.colors.muted)),
                    ],
                  ),
                ],
              ),
            if (holding != null) ...[const SizedBox(height: 14), _Holding(holding: holding)],
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (holding != null) ...[
                  OutlinedButton(onPressed: addHolding, child: const Text('Add purchase')),
                  OutlinedButton(
                    onPressed: () => showAppSheet<void>(context, HoldingSheet.edit(holding: holding)),
                    child: const Text('Edit'),
                  ),
                  TextButton(
                    onPressed: () => removeHolding(context, ref, holding),
                    style: TextButton.styleFrom(foregroundColor: context.colors.loss),
                    child: const Text('Remove'),
                  ),
                ] else ...[
                  OutlinedButton(onPressed: addHolding, child: const Text('I own this')),
                  TextButton(
                    onPressed: () => removeWatched(context, ref, watched!),
                    style: TextButton.styleFrom(foregroundColor: context.colors.loss),
                    child: const Text('Stop watching'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            _PriceAlertRow(symbol: symbol),
          ] else ...[
            const SizedBox(height: 14),
            Text(
              'Follow it to see its price, get its news in your feed and be told when it moves unusually.',
              style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(onPressed: busy ? null : onWatch, child: const Text('Add to watchlist')),
                OutlinedButton(onPressed: busy ? null : addHolding, child: const Text('I own this')),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Holding extends StatelessWidget {
  final PortfolioAsset holding;

  const _Holding({required this.holding});

  @override
  Widget build(BuildContext context) {
    final cost = holding.quantity * holding.purchasePrice;
    final value = holding.currentValue;
    final pnl = value == null ? null : value - cost;

    return Column(
      children: [
        const Divider(),
        _Line(label: 'You hold', value: formatQuantity(holding.quantity)),
        const Divider(),
        _Line(label: 'Bought at', value: formatPrice(holding.purchasePrice)),
        const Divider(),
        _Line(label: 'Value', value: value == null ? 'No price' : formatAmount(value)),
        if (pnl != null) ...[
          const Divider(),
          _Line(
            label: pnl < 0 ? 'Loss' : 'Profit',
            value: '${formatAmount(pnl, signed: true)} (${formatPct(cost > 0 ? pnl / cost * 100 : 0)})',
            color: context.colors.direction((pnl * 100).round()),
          ),
        ],
        const Divider(),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;

  const _Line({required this.label, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Text(label, style: context.text.bodyMedium?.copyWith(color: context.colors.muted)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(value, textAlign: TextAlign.end, style: context.text.titleSmall?.copyWith(color: color)),
          ),
        ],
      ),
    );
  }
}

/// The asset's price alert as one line that opens the choice. The automatic one
/// shows today's threshold.
class _PriceAlertRow extends ConsumerWidget {
  final String symbol;

  const _PriceAlertRow({required this.symbol});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setting = ref.watch(alertSettingsProvider).forSymbol(symbol);
    final String text;
    if (setting.isAutomatic) {
      final threshold = ref.watch(usualMoveProvider(symbol)).valueOrNull?.thresholdPct;
      text = threshold == null
          ? 'Automatic price alert'
          : 'Automatic price alert, about ±${threshold.toStringAsFixed(1)}%';
    } else if (setting.mode == 'off') {
      text = 'Price alert off';
    } else {
      text = 'Price alert at ${setting.label}';
    }

    return InkWell(
      onTap: () => showAlertSettingSheet(context, symbol),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            Icon(
              setting.mode == 'off' ? Icons.notifications_off_outlined : Icons.notifications_none_rounded,
              size: 20,
              color: context.colors.muted,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: context.text.bodyMedium)),
            const SizedBox(width: 10),
            Text('Change', style: context.text.labelLarge?.copyWith(color: context.colors.accent)),
          ],
        ),
      ),
    );
  }
}
