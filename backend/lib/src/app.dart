import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'auth/stores.dart';
import 'config.dart';
import 'http/logging_client.dart';
import 'http/middleware.dart';
import 'jwt/jwks.dart';
import 'logging/audit_log.dart';
import 'logging/log.dart';
import 'providers/apple_verifier.dart';
import 'providers/oauth_verifiers.dart';
import 'providers/oidc_verifier.dart';
import 'providers/provider_verifier.dart';
import 'routes/auth_routes.dart';
import 'routes/bridge_routes.dart';

const backendVersion = '0.1.0';

/// Creates the verifiers for all configured providers.
Map<String, ProviderVerifier> createVerifiers(
  BackendConfig config,
  http.Client client, {
  JwtVerifier? jwtVerifier,
}) {
  final jwt = jwtVerifier ?? JwtVerifier();
  return {
    for (final p in config.providers.values)
      p.id: switch (p.id) {
        'google' => OidcVerifier.google(p, client, jwt),
        'microsoft' => OidcVerifier.microsoft(p, client, jwt),
        'linkedin' => OidcVerifier.linkedIn(p, client, jwt),
        'apple' => AppleVerifier(p, client, jwt),
        'facebook' => FacebookVerifier(p, client),
        'github' => GitHubVerifier(p, client),
        'amazon' => AmazonVerifier(p, client),
        'x' => XVerifier(p, client),
        _ => throw ArgumentError('unknown provider ${p.id}'),
      },
  };
}

/// Builds the complete request handler. All collaborators are injectable
/// for tests.
Handler buildHandler({
  required BackendConfig config,
  required AuditLog audit,
  http.Client? httpClient,
  Map<String, ProviderVerifier>? verifiers,
  UserStore? users,
  SessionStore? sessions,
  DateTime Function()? clock,
}) {
  final log = Log('startup');
  final client = LoggingClient(httpClient ?? http.Client());
  final active = verifiers ?? createVerifiers(config, client);
  for (final verifier in active.values) {
    for (final warning in verifier.configurationWarnings()) {
      log.warn(warning);
    }
  }
  if (active.isEmpty)
    log.warn('no provider configured - every sign-in will fail');

  final started = DateTime.now();
  final auth = AuthRoutes(
    config: config,
    verifiers: active,
    users: users ?? InMemoryUserStore(clock: clock),
    sessions: sessions ?? InMemorySessionStore(clock: clock),
    audit: audit,
  );
  final router = Router()
    ..get(
      '/healthz',
      (Request _) => jsonResponse(200, {
        'status': 'ok',
        'version': backendVersion,
        'uptimeSeconds': DateTime.now().difference(started).inSeconds,
        'providers': active.keys.toList(),
      }),
    )
    ..mount('/', auth.router.call)
    ..mount('/', BridgeRoutes(config.providers).router.call);

  return const Pipeline()
      .addMiddleware(requestContext(config.trustedProxies))
      .addMiddleware(securityHeaders())
      .addMiddleware(accessLog())
      .addMiddleware(errorHandler())
      .addMiddleware(
        rateLimit(
          perMinute: config.rateLimitPerMinute,
          audit: audit,
          applies: (r) => r.url.path.startsWith('auth/'),
          clock: clock,
        ),
      )
      .addHandler(router.call);
}
