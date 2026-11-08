/// A sign-in was rejected. [reason] is a stable machine-readable code that
/// goes to the audit log and (for client errors) to the response; [detail]
/// is only logged at debug level.
class AuthFailure implements Exception {
  const AuthFailure(this.reason, this.detail, {this.status = 401});

  final String reason;
  final String detail;
  final int status;

  @override
  String toString() => 'AuthFailure($reason): $detail';
}
