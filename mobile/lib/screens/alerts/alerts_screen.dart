import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../providers/alert_provider.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/layout.dart';
import 'alert_row.dart';

class AlertsScreen extends ConsumerStatefulWidget {
  const AlertsScreen({super.key});

  @override
  ConsumerState<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends ConsumerState<AlertsScreen> {
  final _scroll = ScrollController();

  /// Opening the list marks everything read on the server; what was new keeps its
  /// mark until the screen is left.
  Set<String> _new = const {};

  String get _token => ref.read(authProvider).token ?? '';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final notifier = ref.read(alertProvider.notifier);
    final token = _token;
    await notifier.load(token);
    if (!mounted) return;
    final unread = ref.read(alertProvider).alerts.where((a) => !a.isRead).map((a) => a.id);
    setState(() => _new = {..._new, ...unread});
    await notifier.markAllRead(token);
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 400) ref.read(alertProvider.notifier).loadMore(_token);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(alertProvider);
    final alerts = state.alerts;

    return Scaffold(
      appBar: AppBar(title: const Text('Alerts'), titleSpacing: 0),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView.builder(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 32),
          itemCount: alerts.isEmpty ? 1 : alerts.length + (state.isLoadingMore ? 1 : 0),
          itemBuilder: (context, index) {
            if (alerts.isEmpty) {
              if (state.isLoading) return const LoadingRows();
              if (state.error != null) {
                return StateMessage.error(title: 'Your alerts did not load', detail: state.error!, onRetry: _load);
              }
              return const StateMessage(
                icon: Icons.notifications_none_rounded,
                title: 'No alerts yet',
                detail: 'You get one when high-impact news or an unusual price move touches an asset '
                    'in your portfolio or watchlist.',
              );
            }
            if (index == alerts.length) return const LoadingMore();
            final alert = alerts[index];
            final day = dayLabel(alert.createdAt);
            final opensDay = index == 0 || dayLabel(alerts[index - 1].createdAt) != day;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (opensDay) DayHeader(day) else const Divider(indent: pageMargin, endIndent: pageMargin),
                AlertRow(
                  alert: alert,
                  isNew: !alert.isRead || _new.contains(alert.id),
                  onTap: alertTarget(context, ref, alert),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Splits a long dated list into days.
class DayHeader extends StatelessWidget {
  final String label;

  const DayHeader(this.label, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(pageMargin, 16, pageMargin, 0),
        child: Container(
          padding: const EdgeInsets.only(top: 8),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: context.colors.ink, width: 2))),
          child: Semantics(header: true, child: Text(label, style: context.text.titleSmall)),
        ),
      );
}
