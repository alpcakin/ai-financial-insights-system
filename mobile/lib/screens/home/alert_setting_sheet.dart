import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/models/alert_models.dart';
import '../../providers/alert_settings_provider.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/layout.dart';

/// Volatility alert choice for one portfolio or watchlist asset.
class AlertSettingSheet extends ConsumerStatefulWidget {
  final String symbol;
  const AlertSettingSheet({super.key, required this.symbol});

  @override
  ConsumerState<AlertSettingSheet> createState() => _AlertSettingSheetState();
}

class _AlertSettingSheetState extends ConsumerState<AlertSettingSheet> {
  static const _descriptions = {
    'auto': 'Alerts when the price moves 2.58 times its usual daily move. '
        'The usual move is learned from the asset\'s own recent volatility.',
    'percent': 'Alerts when the price moves at least this much: '
        'since the previous close, or in 24 hours for crypto.',
    'off': 'No price alerts for this asset. News alerts are not affected.',
  };

  final _formKey = GlobalKey<FormState>();
  final _pctCtrl = TextEditingController();
  late String _mode;
  String? _error;

  @override
  void initState() {
    super.initState();
    final current = ref.read(alertSettingsProvider).forSymbol(widget.symbol);
    _mode = current.mode;
    _pctCtrl.text = current.thresholdText ?? '';
  }

  @override
  void dispose() {
    _pctCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _error = null);
    final token = ref.read(authProvider).token ?? '';
    final saved = await ref.read(alertSettingsProvider.notifier).save(
          token,
          widget.symbol,
          mode: _mode,
          thresholdPct: _mode == 'percent' ? parseDecimal(_pctCtrl.text) : null,
        );
    if (!mounted) return;
    if (saved) {
      Navigator.of(context).pop();
    } else {
      setState(() => _error = ref.read(alertSettingsProvider).error ?? 'It could not be saved. Please try again.');
    }
  }

  /// The automatic threshold as a percentage once the server has computed it.
  String _description(UsualMove? usual) {
    final threshold = usual?.thresholdPct;
    final normal = usual?.usualMovePct;
    if (_mode != 'auto' || threshold == null || normal == null) return _descriptions[_mode]!;
    return 'Alerts when the price moves about ±${threshold.toStringAsFixed(1)}% in a day: '
        '2.58 times its usual daily move of ${normal.toStringAsFixed(1)}%. '
        'The number follows the asset\'s own recent volatility.';
  }

  @override
  Widget build(BuildContext context) {
    final isSaving = ref.watch(alertSettingsProvider).isSaving;
    final usual = ref.watch(usualMoveProvider(widget.symbol)).valueOrNull;

    return Form(
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      key: _formKey,
      child: SheetBody(
        title: 'Price alert for ${widget.symbol}',
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'auto', label: Text('Automatic')),
              ButtonSegment(value: 'percent', label: Text('Custom %')),
              ButtonSegment(value: 'off', label: Text('Off')),
            ],
            selected: {_mode},
            showSelectedIcon: false,
            onSelectionChanged: (selection) => setState(() => _mode = selection.first),
          ),
          const SizedBox(height: 14),
          Text(_description(usual), style: context.text.bodyMedium),
          if (_mode == 'percent') ...[
            const SizedBox(height: 16),
            TextFormField(
              controller: _pctCtrl,
              decoration: const InputDecoration(labelText: 'Move', suffixText: '%', helperText: 'From 1 to 50'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onFieldSubmitted: (_) => _save(),
              validator: (v) {
                final n = parseDecimal(v ?? '');
                if (n == null) return 'Enter a percentage';
                if (n < 1 || n > 50) return 'Between 1 and 50';
                return null;
              },
            ),
          ],
          if (_error != null) ...[const SizedBox(height: 14), FormError(_error!)],
          const SizedBox(height: 24),
          SubmitButton(label: 'Save', busy: isSaving, onPressed: _save),
        ],
      ),
    );
  }
}

Future<void> showAlertSettingSheet(BuildContext context, String symbol) =>
    showAppSheet<void>(context, AlertSettingSheet(symbol: symbol));
