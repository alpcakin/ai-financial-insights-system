import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/models/asset_catalog.dart';
import '../../data/models/portfolio_models.dart';
import '../../providers/asset_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/portfolio_provider.dart';
import '../../widgets/layout.dart';

/// The quantity and price of a purchase, or of a holding being corrected. A failure
/// stays in the sheet, so nothing typed is lost.
class HoldingSheet extends ConsumerStatefulWidget {
  final String symbol;
  final String? name;

  /// The holding being edited; null when a purchase is added.
  final PortfolioAsset? holding;

  HoldingSheet.add({super.key, required AssetInfo asset})
      : symbol = asset.symbol,
        name = asset.name.isEmpty ? null : asset.name,
        holding = null;

  HoldingSheet.edit({super.key, required PortfolioAsset this.holding})
      : symbol = holding.assetSymbol,
        name = null;

  @override
  ConsumerState<HoldingSheet> createState() => _HoldingSheetState();
}

class _HoldingSheetState extends ConsumerState<HoldingSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _quantity = TextEditingController(
    text: widget.holding == null ? '' : editableNumber(widget.holding!.quantity),
  );
  late final _price = TextEditingController(
    text: widget.holding == null ? '' : editableNumber(widget.holding!.purchasePrice),
  );
  DateTime _date = DateTime.now();
  bool _busy = false;
  String? _error;

  bool get _editing => widget.holding != null;

  @override
  void dispose() {
    _quantity.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2005),
      lastDate: DateTime.now(),
      helpText: 'Day of the purchase',
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _save(String currency) async {
    if (_busy || !_formKey.currentState!.validate()) return;
    final token = ref.read(authProvider).token ?? '';
    final quantity = parseDecimal(_quantity.text)!;
    final price = parseDecimal(_price.text)!;
    final notifier = ref.read(portfolioProvider.notifier);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_editing) {
        await notifier.update(token, id: widget.holding!.id, quantity: quantity, purchasePrice: price);
      } else {
        await notifier.add(
          token,
          symbol: widget.symbol,
          quantity: quantity,
          purchasePrice: price,
          currency: currency,
          purchaseDate: currency == 'USD' ? null : _date,
        );
      }
      if (!mounted) return;
      showMessage(context, _editing ? '${widget.symbol} updated' : '${widget.symbol} added to your portfolio');
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = ref.read(portfolioProvider).error ?? 'It could not be saved. Please try again.';
      });
    }
  }

  String? _positive(String? text, String name) {
    if (text == null || text.trim().isEmpty) return 'Enter the $name';
    final n = parseDecimal(text);
    if (n == null) return 'Use digits only, such as 12.5';
    if (n <= 0) return 'The $name must be more than 0';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    // A holding is kept in dollars, so only a new purchase asks. Without an answer the
    // price is entered in dollars, as its label then says.
    final found = _editing ? const AsyncData('USD') : ref.watch(assetCurrencyProvider(widget.symbol));
    final currency = found.valueOrNull ?? 'USD';
    final foreign = currency != 'USD';
    final holdings = ref.watch(portfolioProvider).assets.where((a) => a.assetSymbol == widget.symbol);
    final held = _editing || holdings.isEmpty ? null : holdings.first;
    final quantity = parseDecimal(_quantity.text);
    final price = parseDecimal(_price.text);
    final total = quantity != null && price != null && quantity > 0 && price > 0 ? quantity * price : null;

    return Form(
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      key: _formKey,
      child: SheetBody(
        title: _editing
            ? 'Edit ${widget.symbol}'
            : held == null
                ? 'Add ${widget.symbol}'
                : 'Add a purchase of ${widget.symbol}',
        subtitle: widget.name,
        children: [
          if (held != null) ...[
            Text(
              'You hold ${formatQuantity(held.quantity)} at ${formatPrice(held.purchasePrice)}. '
              'This purchase joins it at the average price of both.',
              style: context.text.bodyMedium,
            ),
            const SizedBox(height: 20),
          ],
          TextFormField(
            controller: _quantity,
            autofocus: !_editing,
            decoration: const InputDecoration(labelText: 'Quantity'),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            validator: (v) => _positive(v, 'quantity'),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _price,
            decoration: InputDecoration(
              labelText: found.isLoading
                  ? 'Price paid per unit'
                  : 'Price paid per unit, in ${foreign ? currency : 'dollars'}',
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onFieldSubmitted: found.isLoading ? null : (_) => _save(currency),
            validator: (v) => _positive(v, 'price'),
          ),
          if (foreign) ...[
            const SizedBox(height: 14),
            InkWell(
              onTap: _pickDate,
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Day of the purchase',
                  suffixIcon: Icon(Icons.calendar_today_outlined, size: 20),
                  helperText: 'The price is kept in dollars at the exchange rate of this day.',
                  helperMaxLines: 2,
                ),
                child: Text(formatDay(_date)),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Text('Total paid', style: context.text.bodyMedium?.copyWith(color: context.colors.muted)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  total == null ? '–' : foreign ? '${formatQuantity(total)} $currency' : formatAmount(total),
                  textAlign: TextAlign.end,
                  style: context.text.titleSmall,
                ),
              ),
            ],
          ),
          if (_error != null) ...[const SizedBox(height: 14), FormError(_error!)],
          const SizedBox(height: 20),
          SubmitButton(
            label: _editing ? 'Save changes' : held == null ? 'Add to portfolio' : 'Add purchase',
            busy: _busy || found.isLoading,
            onPressed: () => _save(currency),
          ),
        ],
      ),
    );
  }
}
