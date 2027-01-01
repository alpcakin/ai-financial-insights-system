import 'dart:async';

import 'package:financial_insights/data/models/asset_catalog.dart';
import 'package:financial_insights/data/models/portfolio_models.dart';
import 'package:financial_insights/data/repositories/portfolio_repository.dart';
import 'package:financial_insights/providers/asset_provider.dart';
import 'package:financial_insights/providers/portfolio_provider.dart';
import 'package:financial_insights/screens/home/holding_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _Portfolio extends PortfolioNotifier {
  final added = <(String, double, double)>[];
  final paidIn = <(String, DateTime?)>[];

  _Portfolio(List<PortfolioAsset> assets) : super(PortfolioRepository()) {
    state = PortfolioState(assets: assets);
  }

  @override
  Future<void> add(
    String token, {
    required String symbol,
    required double quantity,
    required double purchasePrice,
    String currency = 'USD',
    DateTime? purchaseDate,
  }) async {
    added.add((symbol, quantity, purchasePrice));
    paidIn.add((currency, purchaseDate));
  }
}

Future<_Portfolio> _pump(WidgetTester tester, {List<PortfolioAsset> assets = const [], Future<String> Function()? currency}) async {
  final portfolio = _Portfolio(assets);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      portfolioProvider.overrideWith((ref) => portfolio),
      assetCurrencyProvider.overrideWith((ref, symbol) => currency == null ? Future.value('USD') : currency()),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: HoldingSheet.add(asset: const AssetInfo(symbol: 'AAPL', name: 'Apple Inc.', type: 'stock')),
      ),
    ),
  ));
  await tester.pump();
  return portfolio;
}

void main() {
  setUpAll(() => FlutterSecureStorage.setMockInitialValues({}));

  final quantity = find.byType(TextFormField).first;
  final price = find.byType(TextFormField).last;

  testWidgets('a comma works as the decimal sign and the total follows the typing', (tester) async {
    final portfolio = await _pump(tester);
    await tester.enterText(quantity, '1,5');
    await tester.enterText(price, '200,50');
    await tester.pump();
    expect(find.text('\$300.75'), findsOneWidget);
    await tester.tap(find.text('Add to portfolio'));
    await tester.pump();
    expect(portfolio.added, [('AAPL', 1.5, 200.5)]);
  });

  testWidgets('a foreign price is entered in its own currency with the day of the purchase', (tester) async {
    final portfolio = await _pump(tester, currency: () async => 'HUF');
    await tester.enterText(quantity, '2');
    await tester.enterText(price, '39000');
    await tester.pump();
    expect(find.text('Price paid per unit, in HUF'), findsOneWidget);
    expect(find.text('Day of the purchase'), findsOneWidget);
    expect(find.text('78,000 HUF'), findsOneWidget);
    await tester.tap(find.text('Add to portfolio'));
    await tester.pump();
    final (currency, day) = portfolio.paidIn.single;
    expect(currency, 'HUF');
    expect(DateUtils.isSameDay(day, DateTime.now()), isTrue);
  });

  testWidgets('a dollar price sends no day, and an unknown currency is entered in dollars', (tester) async {
    final portfolio = await _pump(tester, currency: () async => throw 'offline');
    expect(find.text('Price paid per unit, in dollars'), findsOneWidget);
    expect(find.text('Day of the purchase'), findsNothing);
    await tester.enterText(quantity, '2');
    await tester.enterText(price, '10');
    await tester.tap(find.text('Add to portfolio'));
    await tester.pump();
    expect(portfolio.paidIn, [('USD', null)]);
  });

  testWidgets('nothing is saved before the currency is known', (tester) async {
    final portfolio = await _pump(tester, currency: () => Completer<String>().future);
    await tester.enterText(quantity, '2');
    await tester.enterText(price, '10');
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(portfolio.added, isEmpty);
  });

  testWidgets('a missing price is named, and the error goes away once it is typed', (tester) async {
    final portfolio = await _pump(tester);
    await tester.enterText(quantity, '2');
    await tester.tap(find.text('Add to portfolio'));
    await tester.pump();
    expect(find.text('Enter the price'), findsOneWidget);
    expect(portfolio.added, isEmpty);
    await tester.enterText(price, '10');
    await tester.pump();
    expect(find.text('Enter the price'), findsNothing);
  });

  testWidgets('zero and text are refused', (tester) async {
    final portfolio = await _pump(tester);
    await tester.enterText(quantity, '0');
    await tester.enterText(price, 'ten');
    await tester.tap(find.text('Add to portfolio'));
    await tester.pump();
    expect(find.text('The quantity must be more than 0'), findsOneWidget);
    expect(find.text('Use digits only, such as 12.5'), findsOneWidget);
    expect(portfolio.added, isEmpty);
  });

  testWidgets('a second purchase says it joins the first', (tester) async {
    await _pump(tester, assets: const [
      PortfolioAsset(
        id: 'p1', assetSymbol: 'AAPL', assetType: 'stock', quantity: 3, purchasePrice: 150, addedAt: '2026-11-01T00:00:00Z',
      ),
    ]);
    expect(find.textContaining('You hold 3 at \$150.00.'), findsOneWidget);
    expect(find.text('Add purchase'), findsOneWidget);
  });
}
