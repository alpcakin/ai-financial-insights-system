const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "14 Nov", with the year once the date is more than half a year away.
String formatDay(DateTime date, {DateTime? now}) {
  final day = '${date.day} ${_months[date.month - 1]}';
  return (now ?? DateTime.now()).difference(date).inDays.abs() > 180 ? '$day ${date.year}' : day;
}

/// "8–15 Nov", or "29 Nov – 6 Dec" across two months.
String formatPeriod(String start, String end) {
  final s = DateTime.tryParse(start);
  final e = DateTime.tryParse(end);
  if (s == null || e == null) return '$start – $end';
  if (s.month == e.month && s.year == e.year) return '${s.day}–${e.day} ${_months[e.month - 1]}';
  return '${s.day} ${_months[s.month - 1]} – ${e.day} ${_months[e.month - 1]}';
}

/// How long ago something happened; older than a week reads as a date.
String timeAgo(String? iso, {DateTime? now}) {
  final date = DateTime.tryParse(iso ?? '')?.toLocal();
  if (date == null) return '';
  final diff = (now ?? DateTime.now()).difference(date);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inHours < 1) return '${diff.inMinutes} min ago';
  if (diff.inDays < 1) return '${diff.inHours} h ago';
  if (diff.inDays < 7) return diff.inDays == 1 ? '1 day ago' : '${diff.inDays} days ago';
  return formatDay(date, now: now);
}

/// The heading a dated row falls under: "Today", "Yesterday" or the day.
String dayLabel(String? iso, {DateTime? now}) {
  final date = DateTime.tryParse(iso ?? '')?.toLocal();
  if (date == null) return 'Earlier';
  final today = now ?? DateTime.now();
  final days = DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(date.year, date.month, date.day))
      .inDays;
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  return formatDay(date, now: now);
}

/// An outlet's name without the feed's tagline and HTML escapes.
String cleanSource(String source) => source
    .split('|')
    .first
    .trim()
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&amp;', '&');

String capitalize(String text) => text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

String assetTypeLabel(String type) => switch (type.toLowerCase()) {
      'stock' => 'Stock',
      'etf' => 'ETF',
      'crypto' => 'Crypto',
      'bond' => 'Bond',
      'commodity' => 'Commodity',
      _ => type,
    };
