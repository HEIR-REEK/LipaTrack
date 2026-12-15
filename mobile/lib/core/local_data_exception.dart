/// A validation or storage error that can be shown directly in the app.
class LocalDataException implements Exception {
  const LocalDataException(this.message);

  final String message;

  @override
  String toString() => message;
}
