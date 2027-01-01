import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/models/asset_catalog.dart';
import '../../providers/asset_provider.dart';
import '../../widgets/asset_logo.dart';
import '../../widgets/layout.dart';
import '../news/asset_news_screen.dart';

/// Home for a new account. One tap on a familiar asset is enough to have something
/// to read, because its stored news opens at once.
class Welcome extends ConsumerStatefulWidget {
  static const suggestions = ['AAPL', 'NVDA', 'TSLA', 'BTC-USD', 'SPY'];

  final VoidCallback onAddHolding;
  final VoidCallback onSearch;

  const Welcome({super.key, required this.onAddHolding, required this.onSearch});

  @override
  ConsumerState<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends ConsumerState<Welcome> {
  String? _adding;

  Future<void> _watch(String symbol) async {
    setState(() => _adding = symbol);
    await addToWatchlist(context, ref, symbol);
    if (mounted) setState(() => _adding = null);
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(assetCatalogProvider).valueOrNull ?? const <AssetInfo>[];
    final suggested = [
      for (final symbol in Welcome.suggestions) ...catalog.where((a) => a.symbol == symbol),
    ];
    final c = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(pageMargin, 32, pageMargin, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Start with one asset', style: context.text.headlineMedium),
              const SizedBox(height: 8),
              Text(
                'AI models read the news and tell you which stories matter for what you own or follow, and why.',
                style: context.text.bodyLarge?.copyWith(color: c.muted),
              ),
              const SizedBox(height: 20),
              FilledButton(onPressed: widget.onAddHolding, child: const Text('Add something you own')),
              TextButton(
                onPressed: widget.onSearch,
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                child: const Text('Search all assets to follow'),
              ),
            ],
          ),
        ),
        if (suggested.isNotEmpty) ...[
          const SectionHeader('Or follow a popular one'),
          ...ruled([
            for (final asset in suggested)
              InkWell(
                onTap: _adding == null ? () => _watch(asset.symbol) : null,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(pageMargin, 12, pageMargin, 12),
                  child: Row(
                    children: [
                      AssetLogo(asset.symbol),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(asset.symbol, style: context.text.titleSmall),
                            Text(asset.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                          ],
                        ),
                      ),
                      SizedBox.square(
                        dimension: 24,
                        child: _adding == asset.symbol
                            ? const CircularProgressIndicator(strokeWidth: 2.5)
                            : Icon(Icons.add_rounded, color: c.accent, semanticLabel: 'Follow ${asset.symbol}'),
                      ),
                    ],
                  ),
                ),
              ),
          ]),
        ],
      ],
    );
  }
}
