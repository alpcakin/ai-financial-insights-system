import 'package:flutter_test/flutter_test.dart';

import 'package:financial_insights/core/severity.dart';

void main() {
  test('labels the four levels', () {
    expect(severityLabel(1), 'Low');
    expect(severityLabel(2), 'Medium');
    expect(severityLabel(3), 'High');
    expect(severityLabel(4), 'Very high');
  });

  test('an unexpected value is not shown as a level', () {
    expect(severityLabel(7), 'Unknown');
  });
}
