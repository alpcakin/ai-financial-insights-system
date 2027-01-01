import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme.dart';
import 'providers/auth_provider.dart';
import 'providers/portfolio_provider.dart';
import 'providers/watchlist_provider.dart';
import 'screens/alerts/alerts_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/main_screen.dart';
import 'screens/news/article_widgets.dart';
import 'screens/news/asset_news_screen.dart';
import 'services/fcm_service.dart';
import 'widgets/brand.dart';

final _navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The web build is a browser demo without push notifications, so it has no
  // Firebase configuration.
  if (!kIsWeb) await Firebase.initializeApp();
  runApp(const ProviderScope(child: App()));
}

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'Financial Insights',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      builder: (context, child) => _Frame(child: child!),
      home: const _AuthGate(),
    );
  }
}

/// Keeps lines readable on a tablet or a phone held sideways, and the system bar's
/// icons visible on both themes.
class _Frame extends StatelessWidget {
  final Widget child;

  const _Frame({required this.child});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: ColoredBox(
        color: context.colors.paper,
        child: Center(
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 680), child: child),
        ),
      ),
    );
  }
}

class _AuthGate extends ConsumerStatefulWidget {
  const _AuthGate();

  @override
  ConsumerState<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends ConsumerState<_AuthGate> with WidgetsBindingObserver {
  bool _fcmInitialized = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(authProvider.notifier).onAppResumed();
    }
  }

  /// A tapped push opens its story or the page of the asset that moved, else
  /// the alert list.
  void _openFromNotification(Map<String, dynamic> data) {
    final navigator = _navigatorKey.currentState;
    if (navigator == null || !ref.read(authProvider).isAuthenticated) return;
    final articleId = data['article_id'];
    final symbol = data['asset_symbol'];
    if (articleId is String) {
      openFeedArticle(navigator.context, ref, articleId);
    } else if (symbol is String) {
      openAssetPage(navigator.context, ref, symbol);
    } else {
      navigator.push(MaterialPageRoute(builder: (_) => const AlertsScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);

    // A session can end while another screen is open on top of this one.
    ref.listen(authProvider.select((s) => s.isAuthenticated), (_, signedIn) {
      if (!signedIn) _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    });

    if (authState.isRestoring && !authState.isAuthenticated) {
      return const Scaffold(body: Center(child: BrandMark(size: 72)));
    }

    // Alerts are about the user's assets, so the permission is asked for once there is one.
    final hasAssets = ref.watch(portfolioProvider.select((s) => s.assets.isNotEmpty)) ||
        ref.watch(watchlistProvider.select((s) => s.items.isNotEmpty));
    if (authState.isAuthenticated && hasAssets && !_fcmInitialized && authState.token != null) {
      _fcmInitialized = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        FcmService.init(() => ref.read(authProvider).token, onOpen: _openFromNotification);
      });
    }

    if (!authState.isAuthenticated) {
      _fcmInitialized = false;
    }

    return authState.isAuthenticated ? const MainScreen() : const LoginScreen();
  }
}
