// Central authentication state management using Riverpod.
//
// [AuthState] holds the current session: whether the user is logged in,
// whether a request is in progress, and any error message to display.
//
// [AuthNotifier] is a StateNotifier that exposes [register], [login],
// and [logout] methods.  On app startup it automatically checks
// FlutterSecureStorage for a saved token and restores the session
// so users do not have to log in again every time they open the app.
// While the app runs, it renews the access token shortly before it expires.
//
// The two top-level providers ([authRepositoryProvider] and
// [secureStorageProvider]) are defined separately so they can be
// overridden in tests with mock implementations.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/constants.dart';
import '../data/models/auth_models.dart';
import '../data/repositories/auth_repository.dart';
import 'alert_provider.dart';
import 'manual_provider.dart';
import 'news_provider.dart';
import 'portfolio_provider.dart';
import 'report_provider.dart';
import 'topic_provider.dart';
import 'user_provider.dart';
import 'watchlist_provider.dart';

final authRepositoryProvider = Provider<AuthRepository>((_) => AuthRepository());

final secureStorageProvider = Provider<FlutterSecureStorage>(
  (_) => const FlutterSecureStorage(),
);

class AuthState {
  /// The saved session is still being read, so it is not known yet whether to ask for a login.
  final bool isRestoring;
  final bool isAuthenticated;
  final bool isLoading;
  final String? error;
  final String? userId;
  final String? email;
  final String? token;

  const AuthState({
    this.isRestoring = false,
    this.isAuthenticated = false,
    this.isLoading = false,
    this.error,
    this.userId,
    this.email,
    this.token,
  });

  /// Creates a copy with only the specified fields changed.
  /// Passing null for [error] clears any previous error message.
  AuthState copyWith({
    bool? isRestoring,
    bool? isAuthenticated,
    bool? isLoading,
    String? error,
    String? userId,
    String? email,
    String? token,
  }) =>
      AuthState(
        isRestoring: isRestoring ?? this.isRestoring,
        isAuthenticated: isAuthenticated ?? this.isAuthenticated,
        isLoading: isLoading ?? this.isLoading,
        error: error,
        userId: userId ?? this.userId,
        email: email ?? this.email,
        token: token ?? this.token,
      );
}

class AuthNotifier extends StateNotifier<AuthState> {
  static const refreshMargin = Duration(minutes: 5);
  static const retryDelay = Duration(minutes: 1);

  final AuthRepository _repository;
  final FlutterSecureStorage _storage;
  final Ref _ref;
  Timer? _refreshTimer;
  Future<void>? _refreshing;
  // Bumped on login and logout, so a refresh that started before either one
  // does not write its tokens over the new session.
  int _session = 0;

  AuthNotifier(this._repository, this._storage, this._ref) : super(const AuthState(isRestoring: true)) {
    _restoreSession().whenComplete(() {
      if (mounted && state.isRestoring) state = state.copyWith(isRestoring: false);
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _invalidateDataProviders() {
    _ref.invalidate(portfolioProvider);
    _ref.invalidate(watchlistProvider);
    _ref.invalidate(newsProvider);
    _ref.invalidate(alertProvider);
    _ref.invalidate(manualProvider);
    _ref.invalidate(reportProvider);
    _ref.invalidate(topicProvider);
    _ref.invalidate(userProvider);
  }

  void clearError() {
    state = state.copyWith(error: null);
  }

  DateTime? _expiry(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final payload = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
      final exp = (jsonDecode(payload) as Map<String, dynamic>)['exp'] as int?;
      return exp == null ? null : DateTime.fromMillisecondsSinceEpoch(exp * 1000);
    } catch (_) {
      return null;
    }
  }

  bool _isTokenExpired(String token) {
    final expiry = _expiry(token);
    return expiry == null || DateTime.now().isAfter(expiry);
  }

  Future<void> _restoreSession() async {
    final session = _session;
    final token = await _storage.read(key: AppConstants.tokenKey);
    final userId = await _storage.read(key: AppConstants.userIdKey);
    final email = await _storage.read(key: AppConstants.userEmailKey);
    final storedRefreshToken = await _storage.read(key: AppConstants.refreshTokenKey);

    if (token == null || userId == null || email == null) return;
    if (!mounted || session != _session) return;

    if (!_isTokenExpired(token)) {
      state = state.copyWith(
        isAuthenticated: true,
        userId: userId,
        email: email,
        token: token,
      );
      _scheduleRefresh(token);
      return;
    }

    if (storedRefreshToken != null) {
      final AuthToken? refreshed;
      try {
        refreshed = await _repository.refresh(storedRefreshToken);
      } catch (_) {
        if (!mounted || session != _session) return;
        state = state.copyWith(
          isAuthenticated: true,
          userId: userId,
          email: email,
          token: token,
        );
        _retryLater();
        return;
      }
      if (!mounted || session != _session) return;
      if (refreshed != null) {
        await _persistSession(refreshed);
        state = state.copyWith(
          isAuthenticated: true,
          userId: refreshed.userId,
          email: refreshed.email,
          token: refreshed.accessToken,
        );
        _scheduleRefresh(refreshed.accessToken);
        return;
      }
    }

    await _storage.deleteAll();
  }

  void _scheduleRefresh(String token) {
    final expiry = _expiry(token);
    if (expiry == null) return;
    final delay = expiry.subtract(refreshMargin).difference(DateTime.now());
    _refreshTimer?.cancel();
    _refreshTimer = Timer(delay.isNegative ? Duration.zero : delay, _refreshSession);
  }

  void _retryLater() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer(retryDelay, _refreshSession);
  }

  // The server rotates the refresh token on every use, so two refreshes at
  // once would make the second one fail; callers share the one in flight.
  Future<void> _refreshSession() {
    return _refreshing ??= _rotateTokens().whenComplete(() {
      _refreshing = null;
    });
  }

  Future<void> _rotateTokens() async {
    final session = _session;
    final refreshToken = await _storage.read(key: AppConstants.refreshTokenKey);
    if (refreshToken == null || !mounted || session != _session) return;

    final AuthToken? refreshed;
    try {
      refreshed = await _repository.refresh(refreshToken);
    } catch (_) {
      if (mounted && session == _session) _retryLater();
      return;
    }
    if (!mounted || session != _session) return;

    if (refreshed == null) {
      await logout();
      return;
    }
    await _persistSession(refreshed);
    state = state.copyWith(token: refreshed.accessToken);
    _scheduleRefresh(refreshed.accessToken);
  }

  /// Timers stop while the phone sleeps, so the token is checked again when
  /// the app comes back to the foreground.
  void onAppResumed() {
    final token = state.token;
    if (!state.isAuthenticated || token == null || _refreshing != null) return;
    _scheduleRefresh(token);
  }

  /// Create a new account.  Returns true when the server accepted the request
  /// and a verification email was sent.  Does not authenticate — the user must
  /// verify their email first and then log in.
  Future<bool> register(String email, String password) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _repository.register(email: email, password: password);
      state = state.copyWith(isLoading: false);
      return true;
    } on AuthException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return false;
    } catch (_) {
      state = state.copyWith(isLoading: false, error: 'Network error. Please try again.');
      return false;
    }
  }

  /// Authenticate with existing credentials.  Same error handling as register.
  Future<bool> login(String email, String password) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final token = await _repository.login(email: email, password: password);
      _session++;
      _invalidateDataProviders();
      await _persistSession(token);
      state = state.copyWith(
        isAuthenticated: true,
        isLoading: false,
        userId: token.userId,
        email: token.email,
        token: token.accessToken,
      );
      _scheduleRefresh(token.accessToken);
      return true;
    } on AuthException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return false;
    } catch (_) {
      state = state.copyWith(isLoading: false, error: 'Network error. Please try again.');
      return false;
    }
  }

  Future<void> logout() async {
    _session++;
    _refreshTimer?.cancel();
    final refreshToken = await _storage.read(key: AppConstants.refreshTokenKey);
    await _storage.deleteAll();
    _invalidateDataProviders();
    state = const AuthState();
    if (refreshToken != null) {
      _repository.serverLogout(refreshToken);
    }
  }

  Future<void> _persistSession(AuthToken token) async {
    await _storage.write(key: AppConstants.tokenKey, value: token.accessToken);
    await _storage.write(key: AppConstants.refreshTokenKey, value: token.refreshToken);
    await _storage.write(key: AppConstants.userIdKey, value: token.userId);
    await _storage.write(key: AppConstants.userEmailKey, value: token.email);
  }
}

/// The single source of truth for authentication state.
/// UI widgets call ref.watch(authProvider) to rebuild when the state changes.
final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  return AuthNotifier(
    ref.read(authRepositoryProvider),
    ref.read(secureStorageProvider),
    ref,
  );
});
