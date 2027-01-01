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
    String currency = 'USD',
    DateTime? purchaseDate,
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

  test('the totals follow a change without asking the server again', () {
    PortfolioAsset holding(String id, double quantity, double paid, double? price, double? change) => PortfolioAsset(
          id: id,
          assetSymbol: id,
          assetType: 'stock',
          quantity: quantity,
          purchasePrice: paid,
          currentPrice: price,
          currentValue: price == null ? null : price * quantity,
          dailyChange: change,
          addedAt: '2026-11-01T00:00:00Z',
        );

    final both = const PortfolioState().withAssets([holding('A', 10, 100, 120, 2), holding('B', 5, 50, 40, -1)]);
    expect(both.totalValue, 1400);
    expect(both.totalPnl, 150);
    expect(both.totalPnlPct, 12);
    expect(both.totalDailyChange, 15);
    expect(both.totalDailyChangePct, closeTo(15 / 1385 * 100, 1e-9));

    final unpriced = both.withAssets([...both.assets, holding('C', 1, 900, null, null)]);
    expect(unpriced.unpriced, 1);
    expect(unpriced.totalValue, 1400);
    expect(unpriced.totalPnl, 150);
    expect(unpriced.totalPnlPct, 12);

    final none = both.withAssets(const []);
    expect(none.totalValue, 0);
    expect(none.totalPnlPct, 0);
    expect(none.totalDailyChangePct, 0);
  });
}
