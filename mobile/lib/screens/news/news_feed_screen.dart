import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/models/news_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/news_provider.dart';
import '../../widgets/layout.dart';
import '../topics/topics_screen.dart';
import 'article_widgets.dart';
import 'asset_news_screen.dart';

class NewsFeedScreen extends ConsumerStatefulWidget {
  final ScrollController? scroll;

  const NewsFeedScreen({super.key, this.scroll});

  @override
  ConsumerState<NewsFeedScreen> createState() => _NewsFeedScreenState();
}

class _NewsFeedScreenState extends ConsumerState<NewsFeedScreen> {
  late final _scroll = widget.scroll ?? ScrollController();

  String get _token => ref.read(authProvider).token ?? '';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(newsProvider.notifier).load(_token));
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    if (widget.scroll == null) _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 400) ref.read(newsProvider.notifier).loadMore(_token);
  }

  Future<void> _refresh() => ref.read(newsProvider.notifier).refresh(_token);

  void _setCategory(String? category) {
    if ((category ?? '') == (ref.read(newsProvider).selectedCategory ?? '')) return;
    ref.read(newsProvider.notifier).setCategory(_token, category);
  }

  void _open(FeedArticle article) {
    if (!article.read) ref.read(newsProvider.notifier).markRead(_token, article.id);
    showArticle(context, article);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(newsProvider);
    final articles = state.articles;
    final selected = state.selectedCategory ?? '';

    // With stories on screen a failed refresh keeps them and says so here.
    ref.listen<String?>(newsProvider.select((s) => s.error), (_, error) {
      if (error != null && ref.read(newsProvider).articles.isNotEmpty) showMessage(context, error);
    });

    Widget body;
    if (articles.isNotEmpty) {
      body = ListView.separated(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        itemCount: articles.length + (state.isLoadingMore ? 1 : 0),
        separatorBuilder: (_, _) => const Divider(indent: pageMargin, endIndent: pageMargin),
        itemBuilder: (context, index) => index == articles.length
            ? const LoadingMore()
            : ArticleRow(article: articles[index], onTap: () => _open(articles[index])),
      );
    } else {
      body = ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (state.isLoading)
            const LoadingRows()
          else if (state.error != null)
            StateMessage.error(title: 'Your news did not load', detail: state.error!, onRetry: _refresh)
          else if (selected.isEmpty)
            const _EmptyFeed()
          else
            StateMessage(
              icon: Icons.article_outlined,
              title: 'No news about $selected yet',
              detail: 'New stories about it show up here as they arrive.',
              action: OutlinedButton(onPressed: () => _setCategory(null), child: const Text('Show all news')),
            ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('News', style: context.text.headlineMedium),
            const SizedBox(width: 10),
            if (state.unread > 0)
              Flexible(
                child: Text(
                  '${state.unread} unread',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall,
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.search_rounded),
            tooltip: 'Search news by asset',
            onPressed: () => searchAssetNews(context),
          ),
          IconButton(
            icon: const Icon(Icons.tune_rounded),
            tooltip: 'Interests: categories and your own topics',
            onPressed: () => openInterests(context, ref),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          if (state.categories.isNotEmpty)
            _CategoryFilter(categories: state.categories, selected: selected, onSelect: _setCategory),
          Expanded(child: RefreshIndicator(onRefresh: _refresh, child: body)),
        ],
      ),
    );
  }
}

/// The feed only holds stories that arrived after an asset or topic was added,
/// so a new user starts with none. Recent news about their assets is offered
/// instead, read on demand and not copied into the feed.
class _EmptyFeed extends ConsumerWidget {
  const _EmptyFeed();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final symbols = watchOwnSymbols(ref);

    return StateMessage(
      icon: Icons.article_outlined,
      title: 'Your feed is empty for now',
      detail: symbols.isEmpty
          ? 'Stories reach it when they match your portfolio, watchlist or interests. '
              'You can also read about any asset right away.'
          : 'New stories about your assets and interests arrive here. '
              'Until then, read what was already analyzed about:',
      action: symbols.isEmpty
          ? Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(onPressed: () => searchAssetNews(context), child: const Text('Search an asset')),
                OutlinedButton(onPressed: () => openInterests(context, ref), child: const Text('Choose interests')),
              ],
            )
          : ChipWrap(
              children: [
                for (final symbol in symbols)
                  ActionChip(label: Text(symbol), onPressed: () => openAssetPage(context, ref, symbol)),
              ],
            ),
    );
  }
}

/// Everything the user follows first, then the other categories behind a line.
class _CategoryFilter extends StatefulWidget {
  final List<FeedCategory> categories;
  final String selected;
  final ValueChanged<String?> onSelect;

  const _CategoryFilter({required this.categories, required this.selected, required this.onSelect});

  @override
  State<_CategoryFilter> createState() => _CategoryFilterState();
}

class _CategoryFilterState extends State<_CategoryFilter> {
  final _selectedKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _revealSelected();
  }

  @override
  void didUpdateWidget(_CategoryFilter old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _revealSelected();
  }

  /// A category chosen on Home can be outside the visible part of the row.
  void _revealSelected() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final chip = _selectedKey.currentContext;
        if (chip != null) {
          Scrollable.ensureVisible(chip, alignment: 0.5, duration: const Duration(milliseconds: 200));
        }
      });

  Widget _chip(String label, {required bool selected, required VoidCallback onTap}) => ChoiceChip(
        key: selected ? _selectedKey : null,
        label: Text(label),
        showCheckmark: false,
        selected: selected,
        onSelected: (_) => onTap(),
      );

  @override
  Widget build(BuildContext context) {
    final followed = widget.categories.where((c) => c.followed).toList();
    final others = widget.categories.where((c) => !c.followed).toList();
    Widget chip(FeedCategory c) =>
        _chip(c.name, selected: widget.selected == c.name, onTap: () => widget.onSelect(c.name));

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: pageMargin),
      child: Row(
        spacing: 8,
        children: [
          _chip('All', selected: widget.selected.isEmpty, onTap: () => widget.onSelect(null)),
          ...followed.map(chip),
          if (followed.isNotEmpty && others.isNotEmpty)
            Container(width: 1, height: 22, color: context.colors.outline),
          ...others.map(chip),
        ],
      ),
    );
  }
}
