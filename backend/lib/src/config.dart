import 'dart:io';

import 'logging/log.dart';

/// Identifiers of the supported providers (same as in the Flutter package).
const supportedProviders = [
  'google',
  'apple',
  'microsoft',
  'facebook',
  'amazon',
  'github',
  'linkedin',
  'x',
];

/// Configuration of one identity provider. Everything comes from the
/// environment; secrets never live in the repository.
class ProviderConfig {
  const ProviderConfig({
    required this.id,
    required this.clientIds,
    this.clientSecret,
    this.redirectUris = const {},
    this.appCallback,
    this.androidPackage,
    this.options = const {},
  });

  final String id;

  /// Accepted client ids (`aud`). Apple: bundle id and/or Services ID.
  final Set<String> clientIds;
  final String? clientSecret;

  /// Allow-list of `redirect_uri` values the app may send.
  final Set<String> redirectUris;

  /// Where the HTTPS bridge forwards the authorization response to
  /// (e.g. `com.example.app:/facebook`). Fixed by configuration - never
  /// taken from the request (no open redirect).
  final Uri? appCallback;

  /// Android package for `intent://` redirects from the bridge.
  final String? androidPackage;

  /// Provider specific settings (tenant, region, Apple key, ...).
  final Map<String, String> options;

  bool get hasSecret => clientSecret != null && clientSecret!.isNotEmpty;
}

class BackendConfig {
  BackendConfig({
    this.host = '0.0.0.0',
    this.port = 8080,
    this.logLevel = LogLevel.info,
    this.logFormat = LogFormat.json,
    this.auditLogFile,
    this.trustedProxies = const {},
    this.sessionTtl = const Duration(hours: 12),
    this.rateLimitPerMinute = 30,
    this.providers = const {},
  });

  /// Reads `PORT`, `LOG_LEVEL`, `GOOGLE_CLIENT_IDS`, ... (see README).
  factory BackendConfig.fromEnvironment([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    String? read(String key) {
      final value = env[key]?.trim();
      return value == null || value.isEmpty ? null : value;
    }

    Set<String> list(String key) => (read(key) ?? '')
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet();

    String? readSecret(String key) {
      // `<KEY>_FILE` allows Docker/Kubernetes secrets mounted as files.
      final file = read('${key}_FILE');
      if (file != null) return File(file).readAsStringSync().trim();
      return read(key);
    }

    final providers = <String, ProviderConfig>{};
    for (final id in supportedProviders) {
      final p = id.toUpperCase();
      final clientIds = {...list('${p}_CLIENT_IDS'), ...list('${p}_CLIENT_ID')};
      if (clientIds.isEmpty) continue;
      final callback = read('${p}_APP_CALLBACK');
      providers[id] = ProviderConfig(
        id: id,
        clientIds: clientIds,
        clientSecret: readSecret('${p}_CLIENT_SECRET'),
        redirectUris: list('${p}_REDIRECT_URIS'),
        appCallback: callback == null ? null : Uri.parse(callback),
        androidPackage: read('${p}_ANDROID_PACKAGE'),
        options: {
          for (final key in const [
            'TENANT',
            'REGION',
            'GRAPH_VERSION',
            'TEAM_ID',
            'KEY_ID',
          ])
            if (read('${p}_$key') case final v?) key: v,
          if (readSecret('${p}_PRIVATE_KEY') case final v?) 'PRIVATE_KEY': v,
        },
      );
    }

    return BackendConfig(
      host: read('HOST') ?? '0.0.0.0',
      port: int.tryParse(read('PORT') ?? '') ?? 8080,
      logLevel: LogLevel.parse(read('LOG_LEVEL')),
      logFormat: read('LOG_FORMAT') == 'text' ? LogFormat.text : LogFormat.json,
      auditLogFile: read('AUDIT_LOG_FILE') ?? 'logs/audit.jsonl',
      trustedProxies: list('TRUSTED_PROXIES'),
      sessionTtl: Duration(
        minutes: int.tryParse(read('SESSION_TTL_MINUTES') ?? '') ?? 720,
      ),
      rateLimitPerMinute:
          int.tryParse(read('RATE_LIMIT_PER_MINUTE') ?? '') ?? 30,
      providers: providers,
    );
  }

  final String host;
  final int port;
  final LogLevel logLevel;
  final LogFormat logFormat;
  final String? auditLogFile;

  /// Reverse proxies whose `X-Forwarded-For` header is trusted.
  final Set<String> trustedProxies;
  final Duration sessionTtl;
  final int rateLimitPerMinute;
  final Map<String, ProviderConfig> providers;

  /// Startup summary for the log: which providers are active and which
  /// settings are present - without any secret values.
  Map<String, Object?> describe() => {
    'host': host,
    'port': port,
    'logLevel': logLevel.name,
    'logFormat': logFormat.name,
    'auditLogFile': auditLogFile,
    'trustedProxies': trustedProxies.toList(),
    'sessionTtlMinutes': sessionTtl.inMinutes,
    'rateLimitPerMinute': rateLimitPerMinute,
    'providers': {
      for (final p in providers.values)
        p.id: {
          'clientIds': p.clientIds.toList(),
          'clientSecretConfigured': p.hasSecret,
          'redirectUris': p.redirectUris.toList(),
          'appCallback': p.appCallback?.toString(),
          'options': {
            for (final e in p.options.entries)
              e.key: e.key == 'PRIVATE_KEY' ? 'configured' : e.value,
          },
        },
    },
  };
}
