/// Redaction of secrets and personal data before anything is logged.
///
/// Applied automatically by the log formatter to every structured field, so
/// a forgotten call site cannot leak a token. Call sites may still use it
/// explicitly (e.g. for upstream response bodies).
library;

import 'dart:convert';

/// Keys whose values are secrets and never logged, at any level.
const Set<String> secretKeys = {
  'code',
  'codeverifier',
  'code_verifier',
  'client_secret',
  'clientsecret',
  'access_token',
  'accesstoken',
  'refresh_token',
  'refreshtoken',
  'id_token',
  'idtoken',
  'identitytoken',
  'sessiontoken',
  'session_token',
  'token',
  'input_token',
  'nonce',
  'state',
  'password',
  'secret',
  'authorization',
  'cookie',
  'set-cookie',
  'client_assertion',
  'assertion',
};

/// Keys holding personal data that is masked outside the audit log.
const Set<String> personalKeys = {
  'email',
  'phone_number',
  'phonenumber',
  'given_name',
  'family_name',
  'givenname',
  'familyname',
  'name',
};

String redactValue(Object? value) {
  final length = value?.toString().length ?? 0;
  return '<redacted:$length>';
}

/// `ada.lovelace@example.com` -> `a***@example.com`
String maskEmail(String email) {
  final at = email.lastIndexOf('@');
  if (at <= 0) return '***';
  return '${email[0]}***${email.substring(at)}';
}

String maskPersonal(String key, Object? value) {
  if (value is! String || value.isEmpty) return '***';
  if (key == 'email') return maskEmail(value);
  if (value.length <= 2) return '***';
  return '${value[0]}***';
}

/// Recursively redacts secrets (always) and masks personal data (unless
/// [keepPersonalData]).
Object? redact(Object? value, {bool keepPersonalData = false}) {
  if (value is Map) {
    return {
      for (final entry in value.entries)
        '${entry.key}': _redactEntry(
          '${entry.key}',
          entry.value,
          keepPersonalData,
        ),
    };
  }
  if (value is List) {
    return [
      for (final v in value) redact(v, keepPersonalData: keepPersonalData),
    ];
  }
  return value;
}

Object? _redactEntry(String key, Object? value, bool keepPersonalData) {
  final k = key.toLowerCase();
  if (value == null) return null;
  if (secretKeys.contains(k)) return redactValue(value);
  if (!keepPersonalData && personalKeys.contains(k) && value is! Map) {
    return maskPersonal(k, value);
  }
  return redact(value, keepPersonalData: keepPersonalData);
}

/// Redacts secret query parameters of a URL (e.g. `?code=...`).
String redactUrl(Uri uri) {
  if (!uri.hasQuery) return uri.toString();
  final params = uri.queryParametersAll.map(
    (k, v) => MapEntry(
      k,
      secretKeys.contains(k.toLowerCase()) ? [redactValue(v.join())] : v,
    ),
  );
  return uri.replace(queryParameters: params).toString();
}

/// Redacts a `application/x-www-form-urlencoded` or JSON body for trace logs.
Object? redactBody(String body) {
  if (body.isEmpty) return '';
  final trimmed = body.trimLeft();
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    try {
      return redact(jsonDecode(body));
    } on FormatException {
      return '<unparseable json, ${body.length} chars>';
    }
  }
  if (body.contains('=')) {
    try {
      return redact(Uri.splitQueryString(body));
    } on Object {
      // fall through
    }
  }
  return '<${body.length} chars>';
}
