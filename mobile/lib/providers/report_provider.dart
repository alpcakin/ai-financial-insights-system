import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/report_models.dart';
import '../data/repositories/report_repository.dart';

final reportRepositoryProvider =
    Provider<ReportRepository>((_) => ReportRepository());

class ReportState {
  final List<ReportItem> reports;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;
  final String? error;

  const ReportState({
    this.reports = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = false,
    this.error,
  });

  ReportState copyWith({
    List<ReportItem>? reports,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    String? error,
    bool clearError = false,
  }) =>
      ReportState(
        reports: reports ?? this.reports,
        isLoading: isLoading ?? this.isLoading,
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
        hasMore: hasMore ?? this.hasMore,
        error: clearError ? null : error ?? this.error,
      );
}

class ReportNotifier extends StateNotifier<ReportState> {
  final ReportRepository _repository;
  static const _pageSize = 10;

  ReportNotifier(this._repository) : super(const ReportState());

  Future<void> load(String token) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final response = await _repository.getReports(token, limit: _pageSize);
      state = state.copyWith(
        reports: response.reports,
        isLoading: false,
        hasMore: response.reports.length >= _pageSize,
      );
    } on ReportException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
    } catch (_) {
      state = state.copyWith(
          isLoading: false, error: 'Network error. Please try again.');
    }
  }

  Future<void> loadMore(String token) async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;
    final before = state.reports;
    state = state.copyWith(isLoadingMore: true);
    try {
      final response = await _repository.getReports(
        token,
        limit: _pageSize,
        offset: before.length,
      );
      if (!mounted) return;
      // The list was reloaded meanwhile, so this page may not fit it.
      if (!identical(state.reports, before)) {
        state = state.copyWith(isLoadingMore: false);
        return;
      }
      final seen = before.map((r) => r.id).toSet();
      state = state.copyWith(
        reports: [...before, ...response.reports.where((r) => seen.add(r.id))],
        isLoadingMore: false,
        hasMore: response.reports.length >= _pageSize,
      );
    } catch (_) {
      if (mounted) state = state.copyWith(isLoadingMore: false);
    }
  }
}

final reportProvider =
    StateNotifierProvider<ReportNotifier, ReportState>((ref) {
  return ReportNotifier(ref.read(reportRepositoryProvider));
});
