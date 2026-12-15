import 'package:flutter_test/flutter_test.dart';
import 'package:lipatrack_mobile/core/formatting.dart';

void main() {
  test('formats Kenyan Shillings without floating point drift', () {
    expect(formatKsh('3310.00'), 'KSh 3,310.00');
    expect(formatKsh('0'), 'KSh 0.00');
    expect(formatKsh('2450.50'), 'KSh 2,450.50');
    expect(formatKsh('-1500.5'), '-KSh 1,500.50');
    expect(formatKsh(null), 'KSh 0.00');
    expect(formatKsh('500000000000000000000.02'),
        'KSh 500,000,000,000,000,000,000.02');
  });

  test('trims trailing zeros from quantities', () {
    expect(formatQuantity('48.500000'), '48.5');
    expect(formatQuantity('3.000000'), '3');
    expect(formatQuantity('0.250000'), '0.25');
  });

  test('keeps unknown dates readable', () {
    expect(formatDay(''), '');
    expect(formatDate('not-a-date'), 'not-a-date');
  });
}
