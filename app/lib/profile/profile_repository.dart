import 'dart:convert';

import 'package:social_login/social_login.dart';

import 'user_profile.dart';

/// Persistence for [UserProfile].
///
/// In production the backend is the source of truth (and must keep the
/// consent records as proof, GDPR Art. 7(1)). This local implementation
/// keeps an encrypted copy so the app works offline and in the demo.
abstract interface class ProfileRepository {
  Future<UserProfile?> load(String accountKey);
  Future<void> save(UserProfile profile);
  Future<void> delete(String accountKey);
}

class LocalProfileRepository implements ProfileRepository {
  LocalProfileRepository(this._store);

  final SessionStore _store;

  static String _key(String accountKey) => 'profile.$accountKey';

  @override
  Future<UserProfile?> load(String accountKey) async {
    try {
      final raw = await _store.read(_key(accountKey));
      if (raw == null) return null;
      final profile = UserProfile.fromJson(json.decode(raw));
      // Guard against a record stored under a different account.
      return profile?.accountKey == accountKey ? profile : null;
    } on Object {
      await _store.delete(_key(accountKey));
      return null;
    }
  }

  @override
  Future<void> save(UserProfile profile) =>
      _store.write(_key(profile.accountKey), json.encode(profile.toJson()));

  @override
  Future<void> delete(String accountKey) => _store.delete(_key(accountKey));
}
