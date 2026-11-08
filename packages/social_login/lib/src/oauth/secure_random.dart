import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

final Random _secureRandom = Random.secure();

/// Returns [byteLength] bytes from the platform CSPRNG.
Uint8List secureRandomBytes(int byteLength) {
  if (byteLength <= 0) {
    throw ArgumentError.value(byteLength, 'byteLength', 'must be positive');
  }
  final bytes = Uint8List(byteLength);
  for (var i = 0; i < byteLength; i++) {
    bytes[i] = _secureRandom.nextInt(256);
  }
  return bytes;
}

/// Base64url (RFC 4648 §5) encoding without padding.
String base64UrlNoPadding(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

/// URL-safe random string with [byteLength] bytes of entropy.
///
/// The default of 32 bytes (256 bit) exceeds the 128 bit minimum recommended
/// by RFC 9700 (OAuth 2.0 Security BCP) for `state` and `nonce`.
String secureRandomString([int byteLength = 32]) =>
    base64UrlNoPadding(secureRandomBytes(byteLength));

/// Compares two strings in time independent of the position of the first
/// difference, to avoid leaking secret values through timing side channels.
bool constantTimeEquals(String a, String b) {
  final aBytes = utf8.encode(a);
  final bBytes = utf8.encode(b);
  var diff = aBytes.length ^ bBytes.length;
  final length = min(aBytes.length, bBytes.length);
  for (var i = 0; i < length; i++) {
    diff |= aBytes[i] ^ bBytes[i];
  }
  return diff == 0;
}
