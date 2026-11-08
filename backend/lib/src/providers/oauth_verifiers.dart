import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../auth/auth_failure.dart';
import 'provider_verifier.dart';

/// Shared token request for the non-OIDC providers.
Map<String, String> _codeFields(SignInRequest r, {String? secret}) => {
  'grant_type': 'authorization_code',
  'code': r.code,
  'redirect_uri': r.redirectUri!,
  'client_id': r.clientId,
  'code_verifier': r.codeVerifier!,
  'client_secret': ?secret,
};

abstract class _SecretVerifier extends ProviderVerifier {
  _SecretVerifier(super.config, super.client);

  @override
  List<String> configurationWarnings() => [
    ...super.configurationWarnings(),
    if (!config.hasSecret)
      '${config.id}: ${config.id.toUpperCase()}_CLIENT_SECRET missing - code exchange will fail',
  ];

  String get secret {
    if (!config.hasSecret) {
      throw AuthFailure(
        'server_misconfigured',
        '${config.id} secret missing',
        status: 500,
      );
    }
    return config.clientSecret!;
  }
}

/// Facebook Login: code exchange, `debug_token` check that the token was
/// issued to OUR app, then the Graph API profile.
class FacebookVerifier extends _SecretVerifier {
  FacebookVerifier(super.config, super.client);

  String get _version => config.options['GRAPH_VERSION'] ?? 'v24.0';

  @override
  Future<VerifiedIdentity> verifyRequest(SignInRequest request) async {
    final base = 'https://graph.facebook.com/$_version';
    final tokens = await exchangeCode(
      Uri.parse('$base/oauth/access_token'),
      _codeFields(request, secret: secret)..remove('grant_type'),
    );
    final accessToken = tokens['access_token']! as String;

    final debug = await getJson(
      Uri.parse('https://graph.facebook.com/debug_token').replace(
        queryParameters: {
          'input_token': accessToken,
          'access_token': '${request.clientId}|$secret',
        },
      ),
      failureReason: 'token_validation_failed',
    );
    final data = debug['data'];
    if (data is! Map ||
        data['is_valid'] != true ||
        data['app_id'] != request.clientId) {
      throw const AuthFailure(
        'token_validation_failed',
        'token not valid for this app',
      );
    }
    log.debug('facebook token valid for app', {'appId': data['app_id']});

    // appsecret_proof binds Graph calls to our app secret.
    final proof = Hmac(
      sha256,
      utf8.encode(secret),
    ).convert(utf8.encode(accessToken));
    final me = await getJson(
      Uri.parse('$base/me').replace(
        queryParameters: {
          'fields': 'id,first_name,last_name,name,email,picture.type(large)',
          'access_token': accessToken,
          'appsecret_proof': '$proof',
        },
      ),
    );
    final id = me['id'];
    if (id is! String || id != data['user_id']) {
      throw const AuthFailure(
        'subject_mismatch',
        'profile id differs from token user',
      );
    }
    final picture = me['picture'];
    return VerifiedIdentity(
      provider: 'facebook',
      subject: id,
      clientId: request.clientId,
      email: me['email'] as String?,
      emailVerified: false,
      givenName: me['first_name'] as String?,
      familyName: me['last_name'] as String?,
      name: me['name'] as String?,
      picture: picture is Map && picture['data'] is Map
          ? (picture['data'] as Map)['url'] as String?
          : null,
    );
  }
}

/// GitHub: code exchange, `/user` and the primary verified e-mail.
class GitHubVerifier extends _SecretVerifier {
  GitHubVerifier(super.config, super.client);

  static const _apiHeaders = {
    'x-github-api-version': '2022-11-28',
    'user-agent': 'social-login-backend',
  };

  @override
  Future<VerifiedIdentity> verifyRequest(SignInRequest request) async {
    final tokens = await exchangeCode(
      Uri.parse('https://github.com/login/oauth/access_token'),
      _codeFields(request, secret: secret),
    );
    final token = tokens['access_token']! as String;
    final user = await getJson(
      Uri.parse('https://api.github.com/user'),
      bearer: token,
      headers: _apiHeaders,
    );
    final id = user['id'];
    if (id is! int)
      throw const AuthFailure('profile_fetch_failed', 'no user id');

    String? email;
    bool? verified;
    try {
      final response = await client.get(
        Uri.parse('https://api.github.com/user/emails'),
        headers: {
          ..._apiHeaders,
          'authorization': 'Bearer $token',
          'accept': 'application/json',
        },
      );
      final emails = jsonDecode(response.body);
      if (response.statusCode == 200 && emails is List) {
        final primary = emails
            .whereType<Map<String, Object?>>()
            .where((e) => e['primary'] == true)
            .firstOrNull;
        email = primary?['email'] as String?;
        verified = primary?['verified'] == true;
      } else {
        log.debug('github e-mails unavailable', {
          'status': response.statusCode,
        });
      }
    } on FormatException {
      log.debug('github e-mails not parseable');
    }

    final name = user['name'] as String? ?? user['login'] as String?;
    return VerifiedIdentity(
      provider: 'github',
      subject: '$id',
      clientId: request.clientId,
      email: email,
      emailVerified: verified,
      name: name,
      picture: user['avatar_url'] as String?,
    );
  }
}

/// Login with Amazon: code exchange, `tokeninfo` audience check, profile.
class AmazonVerifier extends _SecretVerifier {
  AmazonVerifier(super.config, super.client);

  String get _apiHost => switch (config.options['REGION']?.toLowerCase()) {
    'eu' || 'europe' => 'api.amazon.co.uk',
    'fe' || 'fareast' => 'api.amazon.co.jp',
    _ => 'api.amazon.com',
  };

  @override
  Future<VerifiedIdentity> verifyRequest(SignInRequest request) async {
    final tokens = await exchangeCode(
      Uri.https(_apiHost, '/auth/o2/token'),
      _codeFields(request, secret: secret),
    );
    final token = tokens['access_token']! as String;
    final info = await getJson(
      Uri.https(_apiHost, '/auth/o2/tokeninfo', {'access_token': token}),
      failureReason: 'token_validation_failed',
    );
    if (info['aud'] != request.clientId) {
      throw const AuthFailure(
        'invalid_audience',
        'amazon token issued to another client',
      );
    }
    final profile = await getJson(
      Uri.https(_apiHost, '/user/profile'),
      bearer: token,
    );
    final id = profile['user_id'];
    if (id is! String || id != info['user_id']) {
      throw const AuthFailure(
        'subject_mismatch',
        'profile id differs from token user',
      );
    }
    return VerifiedIdentity(
      provider: 'amazon',
      subject: id,
      clientId: request.clientId,
      email: profile['email'] as String?,
      emailVerified: false,
      name: profile['name'] as String?,
    );
  }
}

/// X (Twitter) OAuth 2.0: code exchange (public or confidential client),
/// then `/2/users/me`. X provides no e-mail by default.
class XVerifier extends ProviderVerifier {
  XVerifier(super.config, super.client);

  @override
  Future<VerifiedIdentity> verifyRequest(SignInRequest request) async {
    final headers = <String, String>{
      if (config.hasSecret)
        'authorization':
            'Basic ${base64.encode(utf8.encode('${request.clientId}:${config.clientSecret}'))}',
    };
    final tokens = await exchangeCode(
      Uri.parse('https://api.x.com/2/oauth2/token'),
      _codeFields(request),
      headers: headers,
    );
    final me = await getJson(
      Uri.parse('https://api.x.com/2/users/me'),
      bearer: tokens['access_token']! as String,
    );
    final data = me['data'];
    if (data is! Map || data['id'] is! String) {
      throw const AuthFailure('profile_fetch_failed', 'no user id');
    }
    return VerifiedIdentity(
      provider: 'x',
      subject: data['id'] as String,
      clientId: request.clientId,
      name: data['name'] as String?,
    );
  }
}
