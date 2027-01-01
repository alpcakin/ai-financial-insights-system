import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme.dart';
import '../../data/models/manual_models.dart';
import '../../data/models/user_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/manual_provider.dart';
import '../../providers/topic_provider.dart';
import '../../providers/user_provider.dart';
import '../../widgets/credentials.dart';
import '../../widgets/info_tip.dart';
import '../../widgets/layout.dart';
import '../../widgets/settings.dart';
import '../manual/manual_mode_screen.dart';
import '../privacy/privacy_policy_screen.dart';
import '../topics/topics_screen.dart';

final shareProvider = Provider<Future<ShareResult> Function(ShareParams)>((_) => SharePlus.instance.share);

class ProfileScreen extends ConsumerStatefulWidget {
  final ScrollController? scroll;

  const ProfileScreen({super.key, this.scroll});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  /// Preferences shown as changed while the server saves them.
  final _saving = <String, Object>{};
  bool _exporting = false;

  String get _token => ref.read(authProvider).token ?? '';

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      if (ref.read(userProvider).providers.isEmpty) ref.read(userProvider.notifier).loadProviders(_token);
      if (ref.read(manualProvider).settings == null) ref.read(manualProvider.notifier).load(_token);
      if (ref.read(topicProvider).groups.isEmpty) ref.read(topicProvider.notifier).load(_token);
    });
  }

  void _show(String message) {
    if (mounted) showMessage(context, message);
  }

  Future<void> _setModes({bool? package, bool? manual}) async {
    try {
      await ref.read(manualProvider.notifier).updateSettings(_token, packageEnabled: package, manualEnabled: manual);
    } on ManualException catch (e) {
      _show(e.message);
    } catch (_) {
      _show('The change could not be saved. Please try again.');
    }
  }

  Future<void> _save(String name, Object value, Future<void> Function(UserNotifier user) send) async {
    setState(() => _saving[name] = value);
    try {
      await send(ref.read(userProvider.notifier));
    } catch (_) {
      _show('The change could not be saved. Please try again.');
    }
    if (mounted) setState(() => _saving.remove(name));
  }

  void _open(Widget screen) => Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  /// Opens the share sheet with a JSON file. A browser that cannot share files
  /// downloads it instead.
  Future<void> _exportData() async {
    if (_exporting) return;
    _exporting = true;
    final token = ref.read(authProvider).token ?? '';
    final share = ref.read(shareProvider);
    try {
      final data = await ref.read(userProvider.notifier).exportData(token);
      final day = DateTime.now().toIso8601String().substring(0, 10);
      final fileName = 'financial-insights-data-$day.json';
      final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(data));
      await share(ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'application/json', name: fileName)],
        fileNameOverrides: [fileName],
      ));
      if (!mounted || !kIsWeb) return;
      showMessage(context, 'Your data has been exported.');
    } catch (_) {
      _show('Your data could not be exported. Please try again.');
    } finally {
      _exporting = false;
    }
  }

  Future<void> _deleteAccount() async {
    final confirmed = await confirmRemoval(
      context,
      title: 'Delete your account?',
      message: 'Your portfolio, watchlist, alerts, reports and keys are deleted for good. This cannot be undone.',
      action: 'Delete account',
    );
    if (!confirmed || !mounted) return;
    try {
      await ref.read(userProvider.notifier).deleteAccount(_token);
      if (mounted) await ref.read(authProvider.notifier).logout();
    } catch (_) {
      _show('Your account could not be deleted. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = ref.watch(authProvider.select((s) => s.email));
    final user = ref.watch(userProvider);
    final topics = ref.watch(topicProvider);
    final followed = topics.followedCount;
    final prefs = user.profile?.preferences;

    final impact = _saving['impact'] as bool? ?? prefs?.impactAlerts ?? true;
    final impactLevel = _saving['impactLevel'] as String? ?? prefs?.impactAlertLevel ?? 'high';
    final volatility = _saving['volatility'] as bool? ?? prefs?.volatilityAlerts ?? true;
    final feedLevel = _saving['feedLevel'] as String? ?? prefs?.feedLevel ?? 'medium';
    // Nothing can be changed before the saved choices are known, or while one is saved.
    bool ready(String name) => prefs != null && !_saving.containsKey(name);

    return Scaffold(
      appBar: AppBar(title: Text('Profile', style: context.text.headlineMedium)),
      body: ListView(
        controller: widget.scroll,
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (email != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: pageMargin),
              child: Text('Signed in as $email', style: context.text.bodyMedium?.copyWith(color: context.colors.muted)),
            ),
          ..._newsAndAi(user),
          const SectionHeader('Feed and alerts'),
          if (prefs == null && user.error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(pageMargin, 0, pageMargin, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FormError('Your settings did not load. ${user.error}'),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => ref.read(userProvider.notifier).loadProfile(_token),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          ...ruled([
            SettingRow(
              title: 'Interests',
              subtitle: followed == 0
                  ? 'Follow categories or write your own topics'
                  : '$followed followed: categories and your own topics',
              onTap: () => openInterests(context, ref),
            ),
            SettingRow(
              title: 'Show in feed',
              info: 'Low-impact news is mostly opinion, previews and ordinary moves. With Medium and above it '
                  'stays out of the feed; an asset\'s page still lists it. A change applies to news arriving '
                  'from now on.',
              below: SettingChoice(
                options: const {'medium': 'Medium and above', 'low': 'Everything'},
                value: feedLevel,
                onChanged: ready('feedLevel')
                    ? (v) => _save('feedLevel', v, (u) => u.updatePreferences(_token, feedLevel: v))
                    : null,
              ),
            ),
            SettingSwitch(
              title: 'Impact alerts',
              subtitle: 'News with a high impact on your assets',
              value: impact,
              onChanged: ready('impact')
                  ? (v) => _save('impact', v, (u) => u.updatePreferences(_token, impactAlerts: v))
                  : null,
              below: !impact
                  ? null
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Flexible(child: Text('Notify me for', style: context.text.bodySmall)),
                            const InfoTip(
                              'Very high news is rare, so Very high only sends few notifications. High news '
                              'still appears in your alerts either way.',
                            ),
                          ],
                        ),
                        SettingChoice(
                          options: const {'high': 'High and above', 'very_high': 'Very high only'},
                          value: impactLevel,
                          onChanged: ready('impactLevel')
                              ? (v) => _save('impactLevel', v, (u) => u.updatePreferences(_token, impactAlertLevel: v))
                              : null,
                        ),
                      ],
                    ),
            ),
            SettingSwitch(
              title: 'Price alerts',
              subtitle: 'When one of your assets moves more than usual',
              value: volatility,
              onChanged: ready('volatility')
                  ? (v) => _save('volatility', v, (u) => u.updatePreferences(_token, volatilityAlerts: v))
                  : null,
            ),
          ]),
          const SectionHeader('Account'),
          ...ruled([
            SettingRow(
              title: 'Change password',
              onTap: () => showAppSheet<void>(context, const _ChangePasswordSheet()),
            ),
            SettingRow(title: 'Export my data', subtitle: 'Everything we store about you, as a file', onTap: _exportData),
            SettingRow(title: 'Privacy policy', onTap: () => _open(const PrivacyPolicyScreen())),
          ]),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: pageMargin),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => ref.read(authProvider.notifier).logout(),
                  child: const Text('Sign out'),
                ),
                TextButton(
                  onPressed: _deleteAccount,
                  style: TextButton.styleFrom(foregroundColor: context.colors.loss),
                  child: const Text('Delete account'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// One place for everything about where news comes from and which AI reads it.
  List<Widget> _newsAndAi(UserState user) {
    final manual = ref.watch(manualProvider);
    final settings = manual.settings;
    final packageOn = settings?.packageEnabled ?? false;
    final manualOn = settings?.manualEnabled ?? false;
    final needsSetup = manualOn && (manual.sources.isEmpty || !manual.hasWorkingModel);
    final caution = context.colors.caution;

    final provider = user.currentProvider;
    final packageModel =
        provider == null ? user.profile?.aiProvider ?? 'Default' : '${provider.displayName} · ${provider.model}';

    final own = manual.sources.where((s) => !s.fromPackage).length;
    final feeds = [
      if (settings?.followPackageFeeds ?? false) 'the app\'s feeds',
      if (own > 0) own == 1 ? '1 feed' : '$own feeds',
    ];
    final models = manual.models;
    final String mine;
    if (feeds.isEmpty && models.isEmpty) {
      mine = 'add your own RSS feeds and API keys';
    } else {
      final modelText = switch (models.length) {
        0 => 'no model yet',
        1 => models.first.label,
        _ => '${models.length} models',
      };
      mine = '${feeds.isEmpty ? 'no feed yet' : feeds.join(' + ')} · $modelText';
    }

    return [
      const SectionHeader(
        'News & AI',
        info: InfoTip('Where your news comes from and which AI reads it. Both can be on.'),
      ),
      if (settings != null && !packageOn && !manualOn)
        Padding(
          padding: const EdgeInsets.fromLTRB(pageMargin, 0, pageMargin, 8),
          child: Text(
            'No news source is on, so nothing new reaches your feed.',
            style: context.text.bodySmall?.copyWith(color: caution),
          ),
        ),
      ...ruled([
        SettingSwitch(
          title: 'News package',
          subtitle: 'Our sources, read by our AI models',
          value: packageOn,
          onChanged: settings == null ? null : (v) => _setModes(package: v),
        ),
        SettingSwitch(
          title: 'My sources',
          subtitle: needsSetup ? 'Needs a feed and a working model' : 'Your feeds, read with your own API keys',
          subtitleColor: needsSetup ? caution : null,
          value: manualOn,
          onChanged: settings == null ? null : (v) => _setModes(manual: v),
        ),
        SettingRow(
          title: 'Feeds and AI models',
          subtitle: 'News package: $packageModel\nMy sources: $mine',
          onTap: () => _open(const ManualModeScreen()),
        ),
      ]),
    ];
  }
}

class _ChangePasswordSheet extends ConsumerStatefulWidget {
  const _ChangePasswordSheet();

  @override
  ConsumerState<_ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends ConsumerState<_ChangePasswordSheet> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = ref.read(authProvider.notifier);
    try {
      await ref.read(userProvider.notifier).changePassword(
            ref.read(authProvider).token ?? '',
            currentPassword: _current.text,
            newPassword: _new.text,
          );
      if (!mounted) return;
      showMessage(context, 'Password changed. Please sign in again.');
      Navigator.pop(context);
      // The server ends every session when the password changes.
      await auth.logout();
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is UserException ? e.message : 'Your password could not be changed. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      key: _formKey,
      child: SheetBody(
        title: 'Change password',
        subtitle: 'You will sign in again with the new one.',
        children: [
          PasswordField(
            controller: _current,
            label: 'Current password',
            validator: (v) => v == null || v.isEmpty ? 'Enter your current password' : null,
          ),
          const SizedBox(height: 14),
          PasswordField(
            controller: _new,
            label: 'New password',
            isNew: true,
            action: TextInputAction.done,
            validator: validateNewPassword,
            onSubmitted: _save,
          ),
          const SizedBox(height: 6),
          PasswordRules(controller: _new),
          if (_error != null) ...[const SizedBox(height: 14), FormError(_error!)],
          const SizedBox(height: 24),
          SubmitButton(label: 'Change password', busy: _busy, onPressed: _save),
        ],
      ),
    );
  }
}
