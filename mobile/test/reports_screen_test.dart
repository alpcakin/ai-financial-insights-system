import 'package:financial_insights/data/models/report_models.dart';
import 'package:financial_insights/data/repositories/report_repository.dart';
import 'package:financial_insights/providers/report_provider.dart';
import 'package:financial_insights/screens/reports/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeReports extends ReportNotifier {
  _FakeReports(List<ReportItem> reports) : super(ReportRepository()) {
    state = ReportState(reports: reports);
  }

  @override
  Future<void> load(String token) async {}
}

AssetPerformance _asset(String symbol, double pct) => AssetPerformance(
      symbol: symbol,
      quantity: 1,
      priceNow: 100 + pct,
      price7dAgo: 100,
      changePct: pct,
      valueNow: 100 + pct,
    );

ReportItem _report(String id, String start, String end, {List<AssetPerformance> assets = const [], int stories = 0}) =>
    ReportItem(
      id: id,
      userId: 'u1',
      reportType: 'weekly',
      periodStart: start,
      periodEnd: end,
      generatedAt: '${end}T20:00:00Z',
      content: ReportContent(
        topArticles: List.generate(
          stories,
          (i) => ArticleSummary(id: 'a$i', title: 'Story $i', source: 'WSJ', severity: 3, summary: 'Summary $i'),
        ),
        portfolioPerformance: assets,
        totalValueNow: 300.64,
        totalValue7dAgo: 298.73,
        totalChangePct: 0.64,
      ),
    );

/// The test font is much wider than the app font, so this behaves like a narrow phone.
Future<void> _pump(WidgetTester tester, List<ReportItem> reports) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [reportProvider.overrideWith((ref) => _FakeReports(reports))],
    child: const MaterialApp(home: ReportsScreen()),
  ));
  await tester.pump();
}

/// The report itself, not the row of weeks above it.
final _page = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;

void main() {
  setUpAll(() => FlutterSecureStorage.setMockInitialValues({}));

  final week = _report(
    'r2', '2026-11-08', '2026-11-15',
    assets: [_asset('ORCL', 7.97), _asset('MSFT', -1.27), _asset('MS', 5.08)],
    stories: 5,
  );
  final older = _report('r1', '2026-11-01', '2026-11-08');

  testWidgets('the latest report is open, with the week in numbers', (tester) async {
    await _pump(tester, [week, older]);
    expect(find.text('8–15 Nov'), findsOneWidget);
    expect(find.text('8–15 Nov, latest week'), findsOneWidget);
    expect(find.text('+0.64%'), findsOneWidget);
    expect(find.text('ORCL'), findsOneWidget);
    expect(find.text('+7.97%'), findsOneWidget);
    expect(find.text('−1.27%'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Not investment advice.'), 200, scrollable: _page);
    expect(find.text('Top stories'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the weeks above switch to another report', (tester) async {
    await _pump(tester, [week, older]);
    await tester.tap(find.text('1–8 Nov'));
    await tester.pump();
    expect(find.text('ORCL'), findsNothing);
    expect(find.text('No stories reached your feed this week.'), findsOneWidget);
  });

  testWidgets('each asset shows what the week\'s stories said about it', (tester) async {
    final nvda = AssetPerformance(
      symbol: 'NVDA',
      quantity: 1,
      priceNow: 94,
      price7dAgo: 100,
      changePct: -6,
      valueNow: 94,
      news: const AssetNews(
        stories: 4,
        positive: 1,
        negative: 3,
        top: TopStory(id: 's1', title: 'Export curbs widen', impact: 'negative', severity: 3),
      ),
    );
    final quiet = AssetPerformance(
      symbol: 'XOM',
      quantity: 1,
      priceNow: 101,
      price7dAgo: 100,
      changePct: 1,
      valueNow: 101,
      news: const AssetNews(stories: 0, positive: 0, negative: 0),
    );
    await _pump(tester, [_report('r3', '2026-11-08', '2026-11-15', assets: [nvda, quiet, _asset('MS', 2)])]);
    expect(find.text('4 stories: 3 negative, 1 positive'), findsOneWidget);
    expect(find.text('Export curbs widen'), findsOneWidget);
    expect(find.text('No stories about it in your feed this week'), findsOneWidget);
    // A report made before the stories were counted shows only the price.
    expect(find.textContaining('stories:'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
