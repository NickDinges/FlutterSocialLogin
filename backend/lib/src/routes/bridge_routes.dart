import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../config.dart';
import '../http/middleware.dart';
import '../logging/log.dart';

/// HTTPS bridge for providers that only allow HTTPS redirects (Facebook,
/// Amazon, LinkedIn) or post the response (Sign in with Apple web flow).
///
/// It forwards only `code`, `state`, `iss`, `error` (and Apple's `user`)
/// unchanged to the app callback taken from the CONFIGURATION, never from
/// the request - so it cannot be abused as an open redirect. It does not
/// redeem anything; validation happens in the app (state) and in
/// `POST /auth/social`.
class BridgeRoutes {
  BridgeRoutes(this.providers);

  final Map<String, ProviderConfig> providers;
  final Log _log = Log('bridge');

  static const _forwarded = ['code', 'state', 'iss', 'error', 'user'];
  static final _control = RegExp(r'[\u0000-\u001F\u007F]');

  Router get router => Router()
    ..get('/auth/bridge/<provider>', _handle)
    ..post('/auth/bridge/<provider>', _handle);

  Future<Response> _handle(Request request, String provider) async {
    final config = providers[provider];
    final callback = config?.appCallback;
    if (config == null || callback == null) {
      _log.warn('bridge for unconfigured provider', {'provider': provider});
      return jsonResponse(404, {
        'error': 'not_found',
        'requestId': request.requestId,
      });
    }

    Map<String, String> params;
    if (request.method == 'POST') {
      if (request.mimeType != 'application/x-www-form-urlencoded') {
        return jsonResponse(415, {'error': 'unsupported_media_type'});
      }
      final body = await request.readAsString();
      if (body.length > 16 * 1024)
        return jsonResponse(413, {'error': 'too_large'});
      params = Uri.splitQueryString(body);
    } else {
      params = request.url.queryParameters;
    }

    final forwarded = <String, String>{};
    for (final key in _forwarded) {
      final value = params[key];
      if (value == null) continue;
      if (value.length > 4096 || _control.hasMatch(value)) {
        _log.warn('bridge rejected parameter', {
          'provider': provider,
          'param': key,
        });
        return jsonResponse(400, {
          'error': 'invalid_request',
          'requestId': request.requestId,
        });
      }
      if (key == 'user' && !_isJsonObject(value)) continue;
      forwarded[key] = value;
    }
    _log.debug('bridge forwarding', {
      'provider': provider,
      'params': forwarded.keys.toList(),
      'error': forwarded['error'],
    });

    final target = callback.replace(
      queryParameters: forwarded.isEmpty ? null : forwarded,
    );
    final android = config.androidPackage;
    final isAndroid =
        request.headers['user-agent']?.contains('Android') ?? false;
    final location = android != null && isAndroid
        ? _intentUrl(target, android)
        : target.toString();
    return Response.found(location);
  }

  /// Chrome may block a redirect to a custom scheme after a cross-site POST;
  /// an `intent://` URL for the exact package is always delivered.
  static String _intentUrl(Uri target, String package) {
    final rest =
        '${target.host}${target.path}${target.hasQuery ? '?${target.query}' : ''}';
    return 'intent://$rest#Intent;scheme=${target.scheme};package=$package;end';
  }

  static bool _isJsonObject(String value) {
    try {
      return jsonDecode(value) is Map;
    } on FormatException {
      return false;
    }
  }
}
