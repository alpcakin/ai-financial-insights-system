import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/portfolio_models.dart';
import '../data/repositories/portfolio_repository.dart';
import 'auth_provider.dart';

final portfolioRepositoryProvider = Provider<PortfolioRepository>(
  (_) => PortfolioRepository(),
);

class PortfolioState {
  final List<PortfolioAsset> assets;
  final double totalValue;
  final double totalPnl;
  final double totalPnlPct;
  final double totalDailyChange;
  final double totalDailyChangePct;
  final bool isLoading;
  final String? error;

  const PortfolioState({
    this.assets = const [],
    this.totalValue = 0.0,
    this.totalPnl = 0.0,
    this.totalPnlPct = 0.0,
    this.totalDailyChange = 0.0,
    this.totalDailyChangePct = 0.0,
    this.isLoading = false,
    this.error,
  });

  PortfolioState copyWith({
    List<PortfolioAsset>? assets,
    double? totalValue,
    double? totalPnl,
    double? totalPnlPct,
    double? totalDailyChange,
    double? totalDailyChangePct,
    bool? isLoading,
    String? error,
  }) =>
      PortfolioState(
        assets: assets ?? this.assets,
        totalValue: totalValue ?? this.totalValue,
        totalPnl: totalPnl ?? this.totalPnl,
        totalPnlPct: totalPnlPct ?? this.totalPnlPct,
        totalDailyChange: totalDailyChange ?? this.totalDailyChange,
        totalDailyChangePct: totalDailyChangePct ?? this.totalDailyChangePct,
        isLoading: isLoading ?? this.isLoading,
        error: error,
      );

  /// How many holdings are left out of the totals because they have no price.
  int get unpriced => assets.where((a) => a.currentValue == null).length;

  /// The holdings after a change, with the totals worked out as the server does:
  /// a holding without a price counts in neither the value nor the cost.
  PortfolioState withAssets(List<PortfolioAsset> assets) {
    var value = 0.0, cost = 0.0, change = 0.0, previous = 0.0;
    for (final a in assets) {
      if (a.currentValue != null) {
        value += a.currentValue!;
        cost += a.purchasePrice * a.quantity;
      }
      if (a.dailyChange != null && a.currentPrice != null) {
        change += a.dailyChange! * a.quantity;
        previous += (a.currentPrice! - a.dailyChange!) * a.quantity;
      }
    }
    return PortfolioState(
      assets: assets,
      totalValue: value,
      totalPnl: value - cost,
      totalPnlPct: cost > 0 ? (value - cost) / cost * 100 : 0,
      totalDailyChange: change,
      totalDailyChangePct: previous > 0 ? change / previous * 100 : 0,
    );
  }
}

class PortfolioNotifier extends StateNotifier<PortfolioState> {
  final PortfolioRepository _repository;

  PortfolioNotifier(this._repository) : super(const PortfolioState());

  Future<void> load(String token) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final response = await _repository.getPortfolio(token);
      state = state.copyWith(
        assets: response.assets,
        totalValue: response.totalValue,
        totalPnl: response.totalPnl,
        totalPnlPct: response.totalPnlPct,
        totalDailyChange: response.totalDailyChange,
        totalDailyChangePct: response.totalDailyChangePct,
        isLoading: false,
      );
    } on PortfolioException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
    } catch (_) {
      state = state.copyWith(isLoading: false, error: 'Network error. Please try again.');
    }
  }

  Future<void> add(
    String token, {
    required String symbol,
    required double quantity,
    required double purchasePrice,
    String currency = 'USD',
    DateTime? purchaseDate,
  }) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final asset = await _repository.addAsset(
        token,
        symbol: symbol,
        quantity: quantity,
        purchasePrice: purchasePrice,
        currency: currency,
        purchaseDate: purchaseDate,
      );
      // A second purchase comes back as the same holding, now at the average cost.
      final held = state.assets.any((a) => a.id == asset.id);
      state = state.withAssets(
        held ? [for (final a in state.assets) a.id == asset.id ? asset : a] : [...state.assets, asset],
      );
    } on PortfolioException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      rethrow;
    } catch (_) {
      state = state.copyWith(isLoading: false, error: 'Network error. Please try again.');
      rethrow;
    }
  }

  Future<void> update(
    String token, {
    required String id,
    required double quantity,
    required double purchasePrice,
  }) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final updated = await _repository.updateAsset(
        token,
        id: id,
        quantity: quantity,
        purchasePrice: purchasePrice,
      );
      state = state.withAssets([for (final a in state.assets) a.id == id ? updated : a]);
    } on PortfolioException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      rethrow;
    } catch (_) {
      state = state.copyWith(isLoading: false, error: 'Network error. Please try again.');
      rethrow;
    }
  }

  Future<void> remove(String token, {required String id}) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _repository.deleteAsset(token, id: id);
      state = state.withAssets(state.assets.where((a) => a.id != id).toList());
    } on PortfolioException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      rethrow;
    } catch (_) {
      state = state.copyWith(isLoading: false, error: 'Network error. Please try again.');
      rethrow;
    }
  }
}

final portfolioProvider = StateNotifierProvider<PortfolioNotifier, PortfolioState>((ref) {
  return PortfolioNotifier(ref.read(portfolioRepositoryProvider));
});

/// The portfolio's value over the last 30 days, read again when holdings change.
final portfolioHistoryProvider = FutureProvider.autoDispose<List<PortfolioPoint>>((ref) {
  ref.watch(portfolioProvider.select(
    (s) => [for (final a in s.assets) '${a.assetSymbol}:${a.quantity}'].join(','),
  ));
  final token = ref.watch(authProvider.select((s) => s.token)) ?? '';
  return ref.read(portfolioRepositoryProvider).getHistory(token);
});
