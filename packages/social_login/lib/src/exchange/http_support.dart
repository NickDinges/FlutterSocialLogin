import 'dart:async';
import 'dart:convert';
import 'dart:io' show HandshakeException, SocketException;

import 'package:http/http.dart' as http;

import '../core/social_login_exception.dart';

/// Upper bound for response bodies; token responses are a few KB at most.
const int maxResponseBytes = 64 * 1024;

/// Sends [request] without following redirects, with a timeout and a body
/// size limit. Returns the decoded JSON object and the status code.
Future<(int, Map<String, Object?>?)> sendJsonRequest(
  http.Client client,
  http.BaseRequest request, {
  required Duration timeout,
  String? providerId,
}) async {
  // A redirect of a POST carrying secrets must never be followed blindly.
  request.followRedirects = false;
  try {
    final response = await client.send(request).timeout(timeout);
    final bytes = <int>[];
    await for (final chunk in response.stream.timeout(timeout)) {
      bytes.addAll(chunk);
      if (bytes.length > maxResponseBytes) {
        throw SocialLoginException(
          SocialLoginErrorCode.invalidResponse,
          'Response too large',
          providerId: providerId,
        );
      }
    }
    Map<String, Object?>? body;
    final contentType = response.headers['content-type'] ?? '';
    // Some providers (GitHub, older Facebook versions) use text/plain or omit
    // the header, so JSON is attempted when the body looks like an object.
    if (contentType.contains('json') ||
        (bytes.isNotEmpty && bytes.first == 0x7B /* { */ )) {
      try {
        final decoded = json.decode(utf8.decode(bytes));
        if (decoded is Map<String, Object?>) body = decoded;
      } on FormatException {
        body = null;
      }
    }
    return (response.statusCode, body);
  } on SocialLoginException {
    rethrow;
  } on TimeoutException {
    throw SocialLoginException(
      SocialLoginErrorCode.network,
      'Request timed out',
      providerId: providerId,
    );
  } on HandshakeException {
    throw SocialLoginException(
      SocialLoginErrorCode.network,
      'TLS handshake failed',
      providerId: providerId,
    );
  } on SocketException {
    throw SocialLoginException(
      SocialLoginErrorCode.network,
      'Network unavailable',
      providerId: providerId,
    );
  } on http.ClientException {
    throw SocialLoginException(
      SocialLoginErrorCode.network,
      'HTTP request failed',
      providerId: providerId,
    );
  }
}
