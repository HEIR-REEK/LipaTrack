import 'package:flutter_test/flutter_test.dart';
import 'package:lipatrack_mobile/core/request_key.dart';

void main() {
  test('generates UUID-shaped idempotency keys', () {
    final key = newRequestKey();
    expect(
      RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
          .hasMatch(key),
      isTrue,
    );
  });

  test('generates distinct keys for separate submissions', () {
    final keys = {for (var i = 0; i < 50; i++) newRequestKey()};
    expect(keys, hasLength(50));
  });
}
