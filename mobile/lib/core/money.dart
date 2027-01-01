import 'dart:math';

final _thousands = RegExp(r'\B(?=(\d{3})+(?!\d))');

String _grouped(double value) {
  final parts = value.toStringAsFixed(2).split('.');
  return '${parts[0].replaceAll(_thousands, ',')}.${parts[1]}';
}

/// A dollar amount in cents with thousands separators: "$12,345.67", "−$8.20".
/// With [signed], gains get a "+" too.
String formatAmount(double value, {bool signed = false}) {
  final cents = (value * 100).round();
  final sign = cents < 0 ? '−' : signed && cents > 0 ? '+' : '';
  return '$sign\$${_grouped(value.abs())}';
}

/// A held quantity with thousands separators and no trailing zeros: "5,000,000", "0.25".
String formatQuantity(double value) {
  final parts = value.toStringAsFixed(8).replaceFirst(RegExp(r'\.?0+$'), '').split('.');
  final whole = parts[0].replaceAll(_thousands, ',');
  return parts.length > 1 ? '$whole.${parts[1]}' : whole;
}

/// A unit price. Below one dollar it keeps four significant digits, so a coin
/// worth a fraction of a cent does not read "$0.00".
String formatPrice(double value) {
  if (value >= 1 || value <= 0) return '\$${_grouped(value)}';
  final decimals = min((-log(value) / ln10).floor() + 4, 20);
  final trimmed = value.toStringAsFixed(decimals).replaceFirst(RegExp(r'0+$'), '');
  final kept = trimmed.length - trimmed.indexOf('.') - 1;
  return '\$${kept < 2 ? value.toStringAsFixed(2) : trimmed}';
}

/// A change in percent, always signed: "+1.20%", "−0.80%".
String formatPct(double value) {
  final hundredths = (value * 100).round();
  final sign = hundredths < 0 ? '−' : hundredths > 0 ? '+' : '';
  return '$sign${(hundredths.abs() / 100).toStringAsFixed(2)}%';
}

final _groupedInput = RegExp(r'^[1-9]\d{0,2}(,\d{3})+$');

/// Reads a number the user typed. "5,000" is five thousand, as the app itself writes it.
/// Any other lone comma is a decimal sign, which Hungarian and Turkish keyboards offer.
double? parseDecimal(String text) {
  final value = text.trim().replaceAll(RegExp(r'\s'), '');
  if (value.contains('.') || _groupedInput.hasMatch(value)) return double.tryParse(value.replaceAll(',', ''));
  return double.tryParse(value.replaceFirst(',', '.'));
}

/// A number as it goes into a text field: no grouping, no exponent, no trailing zeros.
String editableNumber(double value) => value.toStringAsFixed(12).replaceFirst(RegExp(r'\.?0+$'), '');
