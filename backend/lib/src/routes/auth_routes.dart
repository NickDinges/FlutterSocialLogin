import 'dart:async';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../auth/auth_failure.dart';
import '../auth/stores.dart';
import '../config.dart';
import '../http/middleware.dart';
import '../logging/audit_log.dart';
import '../logging/log.dart';
import '../providers/provider_verifier.dart';

/// `POST /auth/social`, `GET /me`, `POST /auth/logout`.
class AuthRoutes {
  AuthRoutes({
    required this.config,
    required this.verifiers,
    required this.users,
    required this.sessions,
    required this.audit,
  });

  final BackendConfig config;
  final Map<String, ProviderVerifier> verifiers;
  final UserStore users;
  final SessionStore sessions;
  final AuditLog audit;
  final Log _log = Log('auth');

  Router get router => Router()
    ..post('/auth/social', _signIn)
    ..get('/me', _me)
    ..post('/auth/logout', _logout);

  Future<Response> _signIn(Request request) async {
    final watch = Stopwatch()..start();
    String? provider;
    try {
      final SignInRequest signIn;
      try {
        signIn = SignInRequest.fromJson(await readJsonBody(request));
      } on FormatException catch (e) {
        throw AuthFailure('invalid_request', e.message, status: 400);
      }
      provider = signIn.provider;
      _log.debug('sign-in started', {'provider': provider});

      final verifier = verifiers[provider];
      if (verifier == null) {
        throw AuthFailure(
          'unsupported_provider',
          'provider $provider not configured',
          status: 400,
        );
      }

      final identity = await verifier.verify(signIn);
      _log.debug('identity verified', {
        'provider': provider,
        'email': identity.email,
        'emailVerified': identity.emailVerified,
        'claims': identity.toClaims().keys.toList(),
      });

      final (user, created) = await users.upsert(identity);
      final (token, session) = await sessions.create(
        user.userId,
        provider,
        config.sessionTtl,
      );
      _log.debug('session created', {
        'userId': user.userId,
        'newUser': created,
        'loginCount': user.loginCount,
        'expiresAt': session.expiresAt.toIso8601String(),
      });

      audit.loginSucceeded(
        provider: provider,
        subject: identity.subject,
        userId: user.userId,
        email: identity.email,
        emailVerified: identity.emailVerified,
        clientIp: request.clientIp,
        clientId: identity.clientId,
        newUser: created,
        userAgent: request.userAgent,
        requestId: request.requestId,
        durationMs: watch.elapsedMilliseconds,
      );

      return jsonResponse(200, {
        'sessionToken': token,
        'expiresAt': session.expiresAt.toIso8601String(),
        'userId': user.userId,
        'newUser': created,
        'user': user.identity.toClaims(),
      });
    } on AuthFailure catch (e) {
      return _reject(request, provider, e);
    } on TimeoutException {
      return _reject(
        request,
        provider,
        const AuthFailure(
          'provider_unavailable',
          'upstream timeout',
          status: 504,
        ),
      );
    }
  }

  Response _reject(Request request, String? provider, AuthFailure failure) {
    // The detail may help an attacker - it goes to the log only.
    _log.debug('sign-in rejected', {
      'provider': provider,
      'reason': failure.reason,
      'detail': failure.detail,
    });
    if (failure.status >= 500) {
      _log.warn('sign-in failed (server side)', {
        'provider': provider,
        'reason': failure.reason,
        'detail': failure.detail,
      });
    }
    audit.loginFailed(
      provider: provider,
      reason: failure.reason,
      clientIp: request.clientIp,
      userAgent: request.userAgent,
      requestId: request.requestId,
    );
    return jsonResponse(failure.status, {
      'error': failure.reason,
      'requestId': request.requestId,
    });
  }

  String? _bearer(Request request) {
    final header = request.headers['authorization'];
    if (header == null || !header.startsWith('Bearer ')) return null;
    final token = header.substring(7).trim();
    return token.isEmpty || token.length > 256 ? null : token;
  }

  Future<Response> _me(Request request) async {
    final token = _bearer(request);
    final session = token == null ? null : await sessions.lookup(token);
    final user = session == null ? null : await users.byId(session.userId);
    if (user == null) {
      _log.debug('session rejected', {'hasToken': token != null});
      return jsonResponse(401, {
        'error': 'invalid_session',
        'requestId': request.requestId,
      });
    }
    _log.trace('session valid', {'userId': user.userId});
    return jsonResponse(200, {
      'userId': user.userId,
      'provider': user.provider,
      'createdAt': user.createdAt.toIso8601String(),
      'lastLoginAt': user.lastLoginAt.toIso8601String(),
      'expiresAt': session!.expiresAt.toIso8601String(),
      'user': user.identity.toClaims(),
    });
  }

  Future<Response> _logout(Request request) async {
    final token = _bearer(request);
    final session = token == null ? null : await sessions.revoke(token);
    if (session != null) {
      final user = await users.byId(session.userId);
      audit.logout(
        userId: session.userId,
        provider: session.provider,
        email: user?.identity.email,
        clientIp: request.clientIp,
        requestId: request.requestId,
      );
    }
    // Idempotent: unknown sessions are not revealed.
    return Response(204);
  }
}
