import 'package:financial_insights/core/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatAmount', () {
    test('groups thousands and keeps cents', () {
      expect(formatAmount(1234567.891), '\$1,234,567.89');
      expect(formatAmount(999.5), '\$999.50');
      expect(formatAmount(0), '\$0.00');
    });

    test('a loss keeps its minus sign', () {
      expect(formatAmount(-1520.4), '−\$1,520.40');
      expect(formatAmount(-1520.4, signed: true), '−\$1,520.40');
    });

    test('signed amounts mark gains, but not zero', () {
      expect(formatAmount(12.3, signed: true), '+\$12.30');
      expect(formatAmount(0, signed: true), '\$0.00');
      expect(formatAmount(-0.001, signed: true), '\$0.00');
    });
  });

  group('formatQuantity', () {
    test('groups thousands and drops trailing zeros', () {
      expect(formatQuantity(5000000), '5,000,000');
      expect(formatQuantity(10), '10');
      expect(formatQuantity(0.25), '0.25');
      expect(formatQuantity(1234.5), '1,234.5');
    });
  });

  group('formatPrice', () {
    test('prices from one dollar up look like amounts', () {
      expect(formatPrice(1), '\$1.00');
      expect(formatPrice(97123.456), '\$97,123.46');
    });

    test('prices below a dollar keep four significant digits', () {
      expect(formatPrice(0.0000123456), '\$0.00001235');
      expect(formatPrice(0.5432), '\$0.5432');
      expect(formatPrice(0.05), '\$0.05');
      expect(formatPrice(0.5), '\$0.50');
    });

    test('rounding up to a dollar still shows cents', () {
      expect(formatPrice(0.99999), '\$1.00');
    });
  });

  group('formatPct', () {
    test('carries a sign, except when it rounds to zero', () {
      expect(formatPct(1.2), '+1.20%');
      expect(formatPct(-0.8), '−0.80%');
      expect(formatPct(-0.001), '0.00%');
    });
  });

  group('parseDecimal', () {
    test('reads a dot or a comma as the decimal sign', () {
      expect(parseDecimal('0.25'), 0.25);
      expect(parseDecimal('0,25'), 0.25);
      expect(parseDecimal('0,125'), 0.125);
      expect(parseDecimal(' 12,5 '), 12.5);
    });

    test('reads grouped thousands the way the app writes them', () {
      expect(parseDecimal('5,000'), 5000);
      expect(parseDecimal('5,000,000'), 5000000);
      expect(parseDecimal('1,234.5'), 1234.5);
    });

    test('rejects what is not a number', () {
      expect(parseDecimal(''), isNull);
      expect(parseDecimal('ten'), isNull);
      expect(parseDecimal('1,2,3'), isNull);
    });
  });

  test('an edited number comes back without grouping or an exponent', () {
    expect(editableNumber(5000000), '5000000');
    expect(editableNumber(0.00001235), '0.00001235');
  });
}
