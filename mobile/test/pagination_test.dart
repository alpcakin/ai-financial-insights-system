import 'dart:async';

import 'package:financial_insights/data/models/alert_models.dart';
import 'package:financial_insights/data/models/report_models.dart';
import 'package:financial_insights/data/repositories/alert_repository.dart';
import 'package:financial_insights/data/repositories/report_repository.dart';
import 'package:financial_insights/providers/alert_provider.dart';
import 'package:financial_insights/providers/report_provider.dart';
import 'package:financial_insights/screens/alerts/alerts_screen.dart';
import 'package:financial_insights/screens/reports/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

AlertItem _alert(int i) => AlertItem.fromJson({
      'id': 'a$i',
      'user_id': 'u1',
      'asset_symbol': 'AAPL',
      'alert_type': 'price',
      'severity': 3,
      'message': 'Alert $i',
      'notification_sent': true,
      'is_read': false,
      'created_at': '2026-12-01T10:00:00Z',
    });

ReportItem _report(int i) => ReportItem.fromJson({
      'id': 'r$i',
      'user_id': 'u1',
      'report_type': 'weekly',
      'period_start': '2026-01-01',
      'period_end': '2026-01-08',
      'content': null,
      'generated_at': '2026-01-08T20:00:00Z',
    });

class _AlertPages extends AlertRepository {
  List<AlertItem> all;
  final offsets = <int>[];
  bool fail = false;
  Completer<void>? hold;

  _AlertPages(int count) : all = List.generate(count, _alert);

  @override
  Future<AlertsResponse> getAlerts(String token, {int limit = 20, int offset = 0}) async {
    offsets.add(offset);
    if (fail) throw const AlertException('down');
    final page = all.skip(offset).take(limit).toList();
    if (offset > 0) await hold?.future;
    return AlertsResponse(alerts: page, total: all.length, offset: offset, limit: limit);
  }

  @override
  Future<void> markAllRead(String token) async {}
}

class _ReportPages extends ReportRepository {
  final List<ReportItem> all;
  final offsets = <int>[];
  Completer<void>? hold;

  _ReportPages(int count) : all = List.generate(count, _report);

  @override
  Future<ReportsResponse> getReports(String token, {int limit = 10, int offset = 0}) async {
    offsets.add(offset);
    final page = all.skip(offset).take(limit).toList();
    if (offset > 0) await hold?.future;
    return ReportsResponse(reports: page, total: all.length, offset: offset, limit: limit);
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('alerts', () {
    test('later pages are added until the last one', () async {
      final pages = _AlertPages(45);
      final alerts = AlertNotifier(pages);
      await alerts.load('t');
      expect(alerts.state.alerts.length, 20);
      expect(alerts.state.total, 45);
      await alerts.loadMore('t');
      await alerts.loadMore('t');
      await alerts.loadMore('t');
      expect(alerts.state.alerts.map((a) => a.id), List.generate(45, (i) => 'a$i'));
      expect(alerts.state.hasMore, isFalse);
      expect(pages.offsets, [0, 20, 40]);
    });

    test('an alert that moved to the next page is not shown twice', () async {
      final pages = _AlertPages(30);
      final alerts = AlertNotifier(pages);
      await alerts.load('t');
      pages.all = [_alert(99), ...pages.all];
      await alerts.loadMore('t');
      final ids = alerts.state.alerts.map((a) => a.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(ids.length, 30);
    });

    test('a page that arrives after a refresh is dropped', () async {
      final pages = _AlertPages(60);
      final alerts = AlertNotifier(pages);
      await alerts.load('t');
      await alerts.loadMore('t');
      pages.hold = Completer<void>();
      final late = alerts.loadMore('t');
      await alerts.refresh('t');
      pages.hold!.complete();
      await late;
      expect(alerts.state.alerts.length, 20);
      expect(alerts.state.isLoadingMore, isFalse);
      expect(alerts.state.hasMore, isTrue);
    });

    test('a failed page keeps the list and can be asked again', () async {
      final pages = _AlertPages(30);
      final alerts = AlertNotifier(pages);
      await alerts.load('t');
      pages.fail = true;
      await alerts.loadMore('t');
      expect(alerts.state.alerts.length, 20);
      expect(alerts.state.error, isNull);
      pages.fail = false;
      await alerts.loadMore('t');
      expect(alerts.state.alerts.length, 30);
    });
  });

  test('reports: later pages are added, a page after a reload is dropped', () async {
    final pages = _ReportPages(25);
    final reports = ReportNotifier(pages);
    await reports.load('t');
    expect(reports.state.reports.length, 10);
    await reports.loadMore('t');
    expect(reports.state.reports.length, 20);

    pages.hold = Completer<void>();
    final late = reports.loadMore('t');
    await reports.load('t');
    pages.hold!.complete();
    await late;
    expect(reports.state.reports.length, 10);

    await reports.loadMore('t');
    await reports.loadMore('t');
    await reports.loadMore('t');
    expect(reports.state.reports.map((r) => r.id), List.generate(25, (i) => 'r$i'));
    expect(reports.state.hasMore, isFalse);
  });

  testWidgets('scrolling the alerts screen loads the rest and the badge shows the total', (tester) async {
    final pages = _AlertPages(30);
    await tester.pumpWidget(ProviderScope(
      overrides: [alertRepositoryProvider.overrideWithValue(pages)],
      child: const MaterialApp(home: AlertsScreen()),
    ));
    await tester.pumpAndSettle();
    expect(pages.offsets, [0]);
    expect(find.text('30'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Alert 29'), 300, scrollable: find.byType(Scrollable).first);
    expect(pages.offsets, [0, 20]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrolling the reports screen loads the older ones', (tester) async {
    final pages = _ReportPages(15);
    final container = ProviderContainer(overrides: [reportRepositoryProvider.overrideWithValue(pages)]);
    addTearDown(container.dispose);
    await container.read(reportProvider.notifier).load('t');
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: ReportsScreen()),
    ));
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pump();
    }
    expect(pages.offsets, [0, 10]);
    expect(container.read(reportProvider).reports.length, 15);
    expect(tester.takeException(), isNull);
  });
}
