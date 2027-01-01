import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/models/asset_catalog.dart';
import '../../data/repositories/asset_repository.dart';
import '../../providers/asset_provider.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/asset_logo.dart';
import '../../widgets/layout.dart';

/// Opens the asset list as a page and returns the chosen asset.
Future<AssetInfo?> pickAsset(BuildContext context, {required String title}) => Navigator.of(context).push<AssetInfo>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => AssetPicker(title: title)),
    );

class AssetPicker extends ConsumerStatefulWidget {
  final String title;

  const AssetPicker({super.key, required this.title});

  @override
  ConsumerState<AssetPicker> createState() => _AssetPickerState();
}

class _AssetPickerState extends ConsumerState<AssetPicker> {
  String _searchQuery = '';
  String? _selectedType;

  List<AssetCandidate>? _yahooResults;
  bool _yahooLoading = false;
  String? _yahooError;
  String? _adding;

  bool _matchesType(String type) => _selectedType == null || type == _selectedType;

  List<AssetInfo> _filter(List<AssetInfo> assets) => assets
      .where((a) => _matchesType(a.type))
      .where((a) =>
          _searchQuery.isEmpty ||
          a.symbol.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          a.name.toLowerCase().contains(_searchQuery.toLowerCase()))
      .toList();

  void _onQueryChanged(String value) => setState(() {
        _searchQuery = value;
        _yahooResults = null;
        _yahooLoading = false;
        _yahooError = null;
      });

  Future<void> _searchYahoo() async {
    final query = _searchQuery.trim();
    setState(() {
      _yahooLoading = true;
      _yahooError = null;
    });
    try {
      final token = ref.read(authProvider).token ?? '';
      final results = await ref.read(assetRepositoryProvider).search(token, query);
      if (!mounted || query != _searchQuery.trim()) return;
      setState(() {
        _yahooResults = results;
        _yahooLoading = false;
      });
    } catch (e) {
      if (!mounted || query != _searchQuery.trim()) return;
      setState(() {
        _yahooLoading = false;
        _yahooError = e is AssetException ? e.message : 'Search failed. Please try again.';
      });
    }
  }

  Future<void> _add(AssetCandidate candidate) async {
    setState(() {
      _adding = candidate.symbol;
      _yahooError = null;
    });
    try {
      final token = ref.read(authProvider).token ?? '';
      final asset = await ref.read(assetRepositoryProvider).add(token, candidate.symbol);
      ref.invalidate(assetCatalogProvider);
      if (mounted) Navigator.of(context).pop(asset);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _adding = null;
        _yahooError = e is AssetException ? e.message : 'Could not add ${candidate.symbol}.';
      });
    }
  }

  Widget _assetRow(AssetInfo asset) => _PickerRow(
        symbol: asset.symbol,
        lines: [asset.name],
        trailing: _TypeText(asset.type),
        onTap: () => Navigator.of(context).pop(asset),
      );

  Widget _candidateRow(AssetCandidate candidate) {
    final catalogAsset = candidate.catalogAsset;
    final String note;
    if (candidate.blocked != null) {
      note = candidate.blocked!;
    } else if (catalogAsset == null) {
      note = 'Tap to add';
    } else if (catalogAsset.symbol == candidate.symbol) {
      note = 'Already in the catalog';
    } else {
      note = 'In the catalog as ${catalogAsset.symbol}';
    }

    Widget trailing = _TypeText(candidate.type);
    if (_adding == candidate.symbol) {
      trailing = const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2));
    } else if (candidate.blocked == null && catalogAsset == null) {
      trailing = Icon(Icons.add_rounded, color: context.colors.accent);
    }

    return _PickerRow(
      symbol: candidate.symbol,
      lines: [
        if (candidate.exchange == null) candidate.name else '${candidate.name} · ${candidate.exchange}',
        note,
      ],
      trailing: trailing,
      onTap: candidate.blocked != null || _adding != null
          ? null
          : () => catalogAsset != null ? Navigator.of(context).pop(catalogAsset) : _add(candidate),
    );
  }

  List<Widget> _yahooSection({required bool nothingListed}) {
    final query = _searchQuery.trim();
    if (query.isEmpty) return [];
    final results = _yahooResults?.where((c) => _matchesType(c.type)).toList();
    Widget note(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(pageMargin, 0, pageMargin, 12),
          child: Text(text, style: context.text.bodySmall),
        );

    return [
      SectionHeader(nothingListed ? 'Not in the catalog yet' : 'Not the one you need?'),
      if (results == null && !_yahooLoading)
        InkWell(
          onTap: _searchYahoo,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: pageMargin, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.travel_explore_rounded, color: context.colors.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Search Yahoo for "$query"',
                    style: context.text.labelLarge?.copyWith(color: context.colors.accent),
                  ),
                ),
              ],
            ),
          ),
        ),
      if (_yahooLoading) const LoadingMore(),
      if (results != null) ...[
        note(results.isEmpty
            ? 'No stocks, ETFs or crypto found on Yahoo.'
            : 'From Yahoo. An asset you add is shared with everyone and its news is analyzed from now on.'),
        ...ruled(results.map(_candidateRow).toList()),
      ],
      if (_yahooError != null)
        Padding(padding: const EdgeInsets.fromLTRB(pageMargin, 8, pageMargin, 16), child: FormError(_yahooError!)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(assetCatalogProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        title: Text(widget.title),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(pageMargin, 6, pageMargin, 8),
            child: TextField(
              autofocus: true,
              autocorrect: false,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Symbol or name, such as AAPL or Apple',
                prefixIcon: Icon(Icons.search_rounded),
              ),
              inputFormatters: [LengthLimitingTextInputFormatter(50)],
              onChanged: _onQueryChanged,
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: pageMargin),
            child: Row(
              spacing: 8,
              children: [
                for (final type in [null, 'stock', 'etf', 'crypto', 'commodity'])
                  ChoiceChip(
                    label: Text(type == null ? 'All' : assetTypeLabel(type)),
                    showCheckmark: false,
                    selected: _selectedType == type,
                    onSelected: (_) => setState(() => _selectedType = type),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: catalog.when(
              loading: () => const SingleChildScrollView(child: LoadingRows()),
              error: (_, _) => SingleChildScrollView(
                child: StateMessage.error(
                  title: 'The assets did not load',
                  detail: 'Check your connection and try again.',
                  onRetry: () => ref.invalidate(assetCatalogProvider),
                ),
              ),
              data: (assets) {
                final filtered = _filter(assets);
                final yahoo = _yahooSection(nothingListed: filtered.isEmpty);
                return ListView.separated(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.only(bottom: 32),
                  itemCount: filtered.length + yahoo.length,
                  separatorBuilder: (_, index) => index < filtered.length - 1
                      ? const Divider(indent: pageMargin, endIndent: pageMargin)
                      : const SizedBox.shrink(),
                  itemBuilder: (context, index) =>
                      index < filtered.length ? _assetRow(filtered[index]) : yahoo[index - filtered.length],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _TypeText extends StatelessWidget {
  final String type;

  const _TypeText(this.type);

  @override
  Widget build(BuildContext context) => Text(assetTypeLabel(type), style: context.text.labelSmall);
}

class _PickerRow extends StatelessWidget {
  final String symbol;
  final List<String> lines;
  final Widget trailing;
  final VoidCallback? onTap;

  const _PickerRow({required this.symbol, required this.lines, required this.trailing, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: pageMargin, vertical: 11),
        child: Row(
          children: [
            AssetLogo(symbol),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(symbol, style: context.text.titleSmall),
                  for (final line in lines) ...[
                    const SizedBox(height: 2),
                    Text(line, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            trailing,
          ],
        ),
      ),
    );
  }
}
