/// A message that can be shown as it is. [code] is set for replies of the
/// local or campus service: denied, auth, expired, stale, closed, storage...
class AppError implements Exception {
  const AppError(this.message, [this.code]);
  final String message;
  final String? code;
  @override
  String toString() => message;
}

String messageOf(Object e) => e is AppError ? e.message : e.toString();
