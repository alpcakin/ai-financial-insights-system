import 'package:financial_insights/core/format.dart';
import 'package:financial_insights/widgets/credentials.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2027, 1, 2, 12);

  String ago(Duration duration) => now.subtract(duration).toIso8601String();

  test('recent times read as how long ago', () {
    expect(timeAgo(ago(const Duration(seconds: 20)), now: now), 'Just now');
    expect(timeAgo(ago(const Duration(minutes: 5)), now: now), '5 min ago');
    expect(timeAgo(ago(const Duration(hours: 3)), now: now), '3 h ago');
    expect(timeAgo(ago(const Duration(days: 1)), now: now), '1 day ago');
    expect(timeAgo(ago(const Duration(days: 10)), now: now), '23 Dec');
    expect(timeAgo(null, now: now), '');
  });

  test('the year is shown only for old dates', () {
    expect(formatDay(DateTime(2026, 12, 3), now: now), '3 Dec');
    expect(formatDay(DateTime(2026, 2, 3), now: now), '3 Feb 2026');
  });

  test('days are told apart by the calendar, not by 24 hours', () {
    expect(dayLabel(DateTime(2027, 1, 2, 0, 5).toIso8601String(), now: now), 'Today');
    expect(dayLabel(DateTime(2027, 1, 1, 23, 55).toIso8601String(), now: now), 'Yesterday');
    expect(dayLabel(DateTime(2026, 12, 30).toIso8601String(), now: now), '30 Dec');
  });

  test('a period names the month once when it can', () {
    expect(formatPeriod('2026-11-08', '2026-11-15'), '8–15 Nov');
    expect(formatPeriod('2026-11-29', '2026-12-06'), '29 Nov – 6 Dec');
  });

  test('an email needs a name, an at sign and a domain', () {
    expect(validateEmail('someone@example.com'), isNull);
    expect(validateEmail(''), 'Enter your email');
    expect(validateEmail('someone@example'), isNotNull);
    expect(validateEmail('example.com'), isNotNull);
  });

  test('a new password has to meet every rule', () {
    expect(validateNewPassword('Abcdef1!'), isNull);
    for (final weak in ['Abc1!', 'abcdef1!', 'ABCDEF1!', 'Abcdefg!', 'Abcdefg1']) {
      expect(validateNewPassword(weak), isNotNull, reason: weak);
    }
  });
}
