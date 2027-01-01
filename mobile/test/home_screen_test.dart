import 'package:financial_insights/data/models/alert_models.dart';
import 'package:financial_insights/data/models/asset_catalog.dart';
import 'package:financial_insights/data/models/news_models.dart';
import 'package:financial_insights/data/models/portfolio_models.dart';
import 'package:financial_insights/data/models/watchlist_models.dart';
import 'package:financial_insights/data/repositories/alert_repository.dart';
import 'package:financial_insights/data/repositories/news_repository.dart';
import 'package:financial_insights/data/repositories/portfolio_repository.dart';
import 'package:financial_insights/data/repositories/watchlist_repository.dart';
import 'package:financial_insights/providers/alert_provider.dart';
import 'package:financial_insights/providers/alert_settings_provider.dart';
import 'package:financial_insights/providers/asset_provider.dart';
import 'package:financial_insights/providers/news_provider.dart';
import 'package:financial_insights/providers/portfolio_provider.dart';
import 'package:financial_insights/providers/watchlist_provider.dart';
import 'package:financial_insights/screens/home/asset_browser_modal.dart';
import 'package:financial_insights/screens/home/home_screen.dart';
import 'package:financial_insights/screens/news/asset_news_screen.dart';
import 'package:financial_insights/widgets/sparkline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

PortfolioAsset _holding(String id, String symbol, String type, double quantity, double price, double value) =>
    PortfolioAsset(
      id: id,
      assetSymbol: symbol,
      assetType: type,
      quantity: quantity,
      purchasePrice: price,
      currentPrice: value / quantity,
      currentValue: value,
      dailyChangePct: 1.2,
      addedAt: '2026-11-01T00:00:00Z',
    );

class _Portfolio extends PortfolioNotifier {
  _Portfolio() : super(PortfolioRepository()) {
    state = PortfolioState(
      assets: [
        _holding('p1', 'NVDA', 'stock', 10, 100, 1200),
        _holding('p2', 'DAL', 'stock', 20, 45, 824),
        _holding('p3', 'SHIB-USD', 'crypto', 5000000, 0.000012, 61.5),
      ],
      totalValue: 2085.5,
      totalPnl: 125.5,
      totalPnlPct: 6.4,
      totalDailyChange: 2.2,
      totalDailyChangePct: 0.11,
    );
  }

  @override
  Future<void> load(String token) async {}
}

class _Watchlist extends WatchlistNotifier {
  _Watchlist() : super(WatchlistRepository()) {
    state = const WatchlistState(items: [
      WatchlistItem(id: 'w1', assetSymbol: 'XOM', assetType: 'stock', currentPrice: 118.4, priceChange: -0.9,
          priceChangePct: -0.8, addedAt: '2026-11-01T00:00:00Z'),
      WatchlistItem(id: 'w2', assetSymbol: 'AAPL', assetType: 'stock', currentPrice: 229.1, priceChange: 0.9,
          priceChangePct: 0.4, addedAt: '2026-11-01T00:00:00Z'),
    ]);
  }

  @override
  Future<void> load(String token) async {}
}

class _Alerts extends AlertNotifier {
  _Alerts() : super(AlertRepository()) {
    state = AlertState(alerts: [
      for (final (i, symbol) in ['NVDA', 'DAL', 'XOM'].indexed)
        AlertItem(
          id: 'a$i',
          userId: 'u1',
          articleId: 's$i',
          assetSymbol: symbol,
          alertType: 'impact',
          severity: 3,
          message: '$symbol: a reason long enough to need more than one line on a narrow phone screen',
          notificationSent: false,
          createdAt: DateTime.now().toUtc().toIso8601String(),
        ),
    ]);
  }

  @override
  Future<void> load(String token) async {}
}

class _AlertSettings extends AlertSettingsNotifier {
  _AlertSettings() : super(AlertRepository());

  @override
  Future<void> load(String token) async {}
}

class _News extends NewsNotifier {
  final List<String?> opened = [];

  _News(List<FeedCategory> categories) : super(NewsRepository()) {
    state = NewsState(categories: categories);
  }

  @override
  Future<void> load(String token) async {}

  @override
  Future<void> setCategory(String token, String? category) async => opened.add(category);
}

class _Losing extends PortfolioNotifier {
  _Losing() : super(PortfolioRepository()) {
    state = PortfolioState(
      assets: [_holding('p1', 'NVDA', 'stock', 10, 100, 900)],
      totalValue: 900,
      totalPnl: -100,
      totalPnlPct: -10,
      totalDailyChange: -18.5,
      totalDailyChangePct: -2.01,
    );
  }

  @override
  Future<void> load(String token) async {}
}

class _NoHoldings extends PortfolioNotifier {
  _NoHoldings() : super(PortfolioRepository());

  @override
  Future<void> load(String token) async {}
}

class _NoWatched extends WatchlistNotifier {
  _NoWatched() : super(WatchlistRepository());

  @override
  Future<void> load(String token) async {}
}

Future<void> _pump(WidgetTester tester, List<Override> overrides, {List<double> history = const [2000, 2050, 2085.5], VoidCallback? onOpenNews, Size size = const Size(390, 1400)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      portfolioHistoryProvider.overrideWith((ref) async => history),
      alertSettingsProvider.overrideWith((ref) => _AlertSettings()),
      assetCatalogProvider.overrideWith((ref) async => const [
            AssetInfo(symbol: 'NVDA', name: 'NVIDIA Corporation', type: 'stock'),
            AssetInfo(symbol: 'XOM', name: 'Exxon Mobil Corporation', type: 'stock'),
          ]),
      ...overrides,
    ],
    child: MaterialApp(home: HomeScreen(onOpenNews: onOpenNews)),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('Home leads with the portfolio value and today\'s important news', (tester) async {
    await _pump(tester, [
      portfolioProvider.overrideWith((ref) => _Portfolio()),
      watchlistProvider.overrideWith((ref) => _Watchlist()),
      alertProvider.overrideWith((ref) => _Alerts()),
    ]);

    expect(find.text('\$2,085.50'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('+\$2.20'), findsOneWidget);
    expect(find.text('▲ 0.11%'), findsOneWidget);
    expect(find.text('All time'), findsOneWidget);
    expect(find.text('+\$125.50'), findsOneWidget);
    expect(find.text('▲ 6.40%'), findsOneWidget);
    expect(find.text('3 stories may move your assets'), findsOneWidget);
    expect(find.text('NVDA · DAL · XOM'), findsOneWidget);
    expect(find.byType(Sparkline), findsOneWidget);
    expect(find.text('30 days'), findsOneWidget);
  });

  testWidgets('no line is drawn before there are two closes', (tester) async {
    await _pump(tester, [
      portfolioProvider.overrideWith((ref) => _Portfolio()),
      watchlistProvider.overrideWith((ref) => _Watchlist()),
      alertProvider.overrideWith((ref) => _Alerts()),
    ], history: const [2085.5]);

    expect(find.text('\$2,085.50'), findsOneWidget);
    expect(find.byType(Sparkline), findsNothing);
  });

  testWidgets('each asset row shows its name, two numbers and a bolt for news', (tester) async {
    await _pump(tester, [
      portfolioProvider.overrideWith((ref) => _Portfolio()),
      watchlistProvider.overrideWith((ref) => _Watchlist()),
      alertProvider.overrideWith((ref) => _Alerts()),
    ]);

    expect(find.text('NVIDIA Corporation'), findsOneWidget);
    expect(find.text('Crypto'), findsOneWidget);
    expect(find.text('\$1,200.00'), findsOneWidget);
    expect(find.text('\$118.40'), findsOneWidget);
    expect(find.text('▼ 0.80%'), findsOneWidget);
    // NVDA, DAL and XOM have news today; the Today card has a bolt of its own.
    expect(find.byIcon(Icons.bolt_rounded), findsNWidgets(4));
  });

  testWidgets('a new user is asked to add an asset', (tester) async {
    await _pump(tester, [
      portfolioProvider.overrideWith((ref) => _NoHoldings()),
      watchlistProvider.overrideWith((ref) => _NoWatched()),
      alertProvider.overrideWith((ref) => _Alerts()),
    ]);

    expect(find.text('Start with an asset'), findsOneWidget);
    expect(find.text('Add an asset'), findsOneWidget);
    expect(find.text('Holdings'), findsNothing);
  });

  testWidgets('losses are shown with a minus and a down arrow', (tester) async {
    await _pump(tester, [
      portfolioProvider.overrideWith((ref) => _Losing()),
      watchlistProvider.overrideWith((ref) => _NoWatched()),
      alertProvider.overrideWith((ref) => _Alerts()),
    ]);

    expect(find.text('-\$18.50'), findsOneWidget);
    expect(find.text('▼ 2.01%'), findsOneWidget);
    expect(find.text('-\$100.00'), findsOneWidget);
    expect(find.text('▼ 10.00%'), findsOneWidget);
  });

  testWidgets('a followed category opens News filtered by it', (tester) async {
    final news = _News(const [
      FeedCategory(name: 'Banking', followed: true),
      FeedCategory(name: 'Energy', followed: false),
    ]);
    var newsOpened = 0;
    await _pump(tester, [
      portfolioProvider.overrideWith((ref) => _Portfolio()),
      watchlistProvider.overrideWith((ref) => _Watchlist()),
      alertProvider.overrideWith((ref) => _Alerts()),
      newsProvider.overrideWith((ref) => news),
    ], onOpenNews: () => newsOpened++);

    expect(find.text('Energy'), findsNothing);
    await tester.tap(find.text('Banking'));
    expect(news.opened, ['Banking']);
    expect(newsOpened, 1);
  });

  testWidgets('without followed categories the section says how to get them', (tester) async {
    await _pump(tester, [
      portfolioProvider.overrideWith((ref) => _Portfolio()),
      watchlistProvider.overrideWith((ref) => _Watchlist()),
      alertProvider.overrideWith((ref) => _Alerts()),
      newsProvider.overrideWith((ref) => _News(const [])),
    ]);

    expect(find.text('Follow categories or write your own topics to get their news.'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
  });

  testWidgets('the search bar opens the asset list and then the page of the chosen asset', (tester) async {
    await _pump(tester, [
      portfolioProvider.overrideWith((ref) => _NoHoldings()),
      watchlistProvider.overrideWith((ref) => _NoWatched()),
      alertProvider.overrideWith((ref) => _Alerts()),
    ]);

    await tester.tap(find.text('Search news about an asset'));
    await tester.pumpAndSettle();
    expect(find.byType(AssetBrowserModal), findsOneWidget);
    await tester.tap(find.text('XOM'));
    await tester.pumpAndSettle();
    expect(find.byType(AssetNewsScreen), findsOneWidget);
  });

  testWidgets('everything followed is listed in the order the server gives', (tester) async {
    await _pump(tester, [
      portfolioProvider.overrideWith((ref) => _Portfolio()),
      watchlistProvider.overrideWith((ref) => _Watchlist()),
      alertProvider.overrideWith((ref) => _Alerts()),
      newsProvider.overrideWith((ref) => _News(const [
            FeedCategory(name: 'Quantum computing', followed: true),
            FeedCategory(name: 'Banking', followed: true),
          ])),
    ]);

    expect(
      tester.getTopLeft(find.text('Quantum computing')).dx,
      lessThan(tester.getTopLeft(find.text('Banking')).dx),
    );
  });

  testWidgets('a narrow phone shows the whole screen without overflow', (tester) async {
    await _pump(tester, [
      portfolioProvider.overrideWith((ref) => _Portfolio()),
      watchlistProvider.overrideWith((ref) => _Watchlist()),
      alertProvider.overrideWith((ref) => _Alerts()),
      newsProvider.overrideWith((ref) => _News(const [
            FeedCategory(name: 'AI & Machine Learning', followed: true),
            FeedCategory(name: 'Pharmaceuticals', followed: true),
            FeedCategory(name: 'Renewable Energy', followed: true),
          ])),
    ], size: const Size(320, 1400));

    expect(tester.getSize(find.text('All time')).height, tester.getSize(find.text('Today')).height);
    expect(tester.takeException(), isNull);
  });
}
