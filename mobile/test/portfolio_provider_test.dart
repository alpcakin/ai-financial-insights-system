import 'package:financial_insights/data/models/portfolio_models.dart';
import 'package:financial_insights/data/repositories/portfolio_repository.dart';
import 'package:financial_insights/providers/portfolio_provider.dart';
import 'package:flutter_test/flutter_test.dart';

PortfolioAsset _nvda(double quantity, double price) => PortfolioAsset(
      id: 'p1',
      assetSymbol: 'NVDA',
      assetType: 'stock',
      quantity: quantity,
      purchasePrice: price,
      addedAt: '2026-11-01T00:00:00Z',
    );

/// The server joins a second purchase to the holding and returns that holding.
class _Merging extends PortfolioRepository {
  @override
  Future<PortfolioAsset> addAsset(
    String token, {
    required String symbol,
    required double quantity,
    required double purchasePrice,
  }) async =>
      _nvda(30, 170);
}

void main() {
  test('a second purchase updates the holding instead of listing it twice', () async {
    final notifier = PortfolioNotifier(_Merging());
    notifier.state = PortfolioState(assets: [_nvda(10, 150)]);

    await notifier.add('', symbol: 'NVDA', quantity: 20, purchasePrice: 180);

    expect(notifier.state.assets, hasLength(1));
    expect(notifier.state.assets.single.quantity, 30);
    expect(notifier.state.assets.single.purchasePrice, 170);
  });
}
