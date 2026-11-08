import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../providers/provider_verifier.dart';

final _random = Random.secure();

String _randomToken(int bytes) => base64Url
    .encode(List.generate(bytes, (_) => _random.nextInt(256)))
    .replaceAll('=', '');

class UserRecord {
  UserRecord({
    required this.userId,
    required this.provider,
    required this.subject,
    required this.createdAt,
    required this.identity,
  }) : lastLoginAt = createdAt;

  final String userId;
  final String provider;
  final String subject;
  final DateTime createdAt;
  DateTime lastLoginAt;
  int loginCount = 0;
  VerifiedIdentity identity;
}

/// Users keyed by `(provider, subject)`.
///
/// Accounts are deliberately NOT merged by e-mail address: an attacker who
/// controls an unverified e-mail at one provider could otherwise take over
/// an account created via another provider. Linking must be an explicit,
/// authenticated user action.
abstract interface class UserStore {
  Future<(UserRecord, bool created)> upsert(VerifiedIdentity identity);
  Future<UserRecord?> byId(String userId);
}

class InMemoryUserStore implements UserStore {
  InMemoryUserStore({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Map<String, UserRecord> _byKey = {};
  final Map<String, UserRecord> _byId = {};

  @override
  Future<(UserRecord, bool)> upsert(VerifiedIdentity identity) async {
    final key = '${identity.provider}:${identity.subject}';
    final now = _clock().toUtc();
    final existing = _byKey[key];
    if (existing != null) {
      existing
        ..identity = _merge(existing.identity, identity)
        ..lastLoginAt = now
        ..loginCount += 1;
      return (existing, false);
    }
    final record = UserRecord(
      userId: 'usr_${_randomToken(12)}',
      provider: identity.provider,
      subject: identity.subject,
      createdAt: now,
      identity: identity,
    )..loginCount = 1;
    _byKey[key] = record;
    _byId[record.userId] = record;
    return (record, true);
  }

  /// Apple only sends the name on the first login - keep earlier values.
  static VerifiedIdentity _merge(
    VerifiedIdentity old,
    VerifiedIdentity fresh,
  ) => VerifiedIdentity(
    provider: fresh.provider,
    subject: fresh.subject,
    clientId: fresh.clientId,
    email: fresh.email ?? old.email,
    emailVerified: fresh.email != null
        ? fresh.emailVerified
        : old.emailVerified,
    givenName: fresh.givenName ?? old.givenName,
    familyName: fresh.familyName ?? old.familyName,
    name: fresh.name ?? old.name,
    picture: fresh.picture ?? old.picture,
    phoneNumber: fresh.phoneNumber ?? old.phoneNumber,
    phoneNumberVerified: fresh.phoneNumber != null
        ? fresh.phoneNumberVerified
        : old.phoneNumberVerified,
  );

  @override
  Future<UserRecord?> byId(String userId) async => _byId[userId];
}

class Session {
  Session({
    required this.userId,
    required this.provider,
    required this.expiresAt,
  });
  final String userId;
  final String provider;
  final DateTime expiresAt;
}

/// Opaque bearer sessions. Only the SHA-256 hash of a token is kept, so a
/// dump of the store (or a debug log of it) does not yield usable tokens.
abstract interface class SessionStore {
  Future<(String token, Session session)> create(
    String userId,
    String provider,
    Duration ttl,
  );
  Future<Session?> lookup(String token);
  Future<Session?> revoke(String token);
}

class InMemorySessionStore implements SessionStore {
  InMemorySessionStore({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Map<String, Session> _sessions = {};

  static String hash(String token) =>
      sha256.convert(utf8.encode(token)).toString();

  @override
  Future<(String, Session)> create(
    String userId,
    String provider,
    Duration ttl,
  ) async {
    final token = _randomToken(32);
    final session = Session(
      userId: userId,
      provider: provider,
      expiresAt: _clock().toUtc().add(ttl),
    );
    _sessions[hash(token)] = session;
    _sessions.removeWhere((_, s) => _clock().toUtc().isAfter(s.expiresAt));
    return (token, session);
  }

  @override
  Future<Session?> lookup(String token) async {
    final session = _sessions[hash(token)];
    if (session == null) return null;
    if (_clock().toUtc().isAfter(session.expiresAt)) {
      _sessions.remove(hash(token));
      return null;
    }
    return session;
  }

  @override
  Future<Session?> revoke(String token) async => _sessions.remove(hash(token));
}
