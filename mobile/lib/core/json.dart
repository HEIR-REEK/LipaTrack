/// Small, defensive helpers for mapping data rows to screen models.
library;

Map<String, dynamic> jsonMap(dynamic value) =>
    value is Map<String, dynamic> ? value : const <String, dynamic>{};

List<dynamic> jsonList(dynamic value) => value is List ? value : const [];

int jsonInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? fallback;
}

num jsonNum(dynamic value, [num fallback = 0]) {
  if (value is num) return value;
  return num.tryParse('$value') ?? fallback;
}

bool jsonBool(dynamic value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    if (value.toLowerCase() == 'true') return true;
    if (value.toLowerCase() == 'false') return false;
  }
  return fallback;
}

String jsonString(dynamic value, [String fallback = '']) {
  if (value == null) return fallback;
  return '$value';
}

String? jsonNullableString(dynamic value) {
  if (value == null) return null;
  return '$value';
}
