import 'package:flutter/foundation.dart';
import 'package:social_login/social_login.dart';

import 'consent.dart';
import 'profile_repository.dart';
import 'user_profile.dart';

/// Holds the profile of the signed-in account and applies all changes
/// (including consent bookkeeping) in one place.
class ProfileController extends ChangeNotifier {
  ProfileController({
    required ProfileRepository repository,
    DateTime Function()? clock,
  }) : _repository = repository,
       _clock = clock ?? DateTime.now;

  final ProfileRepository _repository;
  final DateTime Function() _clock;

  UserProfile? _profile;
  UserProfile? get profile => _profile;

  /// Address delivered by the identity provider (OIDC `address` claim or
  /// backend). Kept in memory only and offered as a suggestion once the
  /// user agreed to store an address.
  SocialAddress? _providerAddress;
  SocialAddress? get providerAddress => _providerAddress;

  String? _loadedKey;
  bool get isLoaded => _profile != null;

  /// Loads the stored profile or creates one from the provider data.
  Future<void> load({
    required String accountKey,
    required String providerId,
    SocialUser? user,
  }) async {
    if (_loadedKey == accountKey && _profile != null) return;
    _loadedKey = accountKey;
    _providerAddress = user?.address;
    final stored = await _repository.load(accountKey);
    _profile =
        stored ??
        UserProfile.fromSocialUser(
          accountKey: accountKey,
          providerId: providerId,
          user: user,
        );
    notifyListeners();
  }

  /// Saves the required personal data. A changed e-mail address or phone
  /// number loses its "verified" state.
  Future<void> updatePersonalData({
    required String givenName,
    required String familyName,
    required String email,
    required String phone,
  }) async {
    final current = _require();
    await _save(
      current.copyWith(
        givenName: givenName.trim(),
        familyName: familyName.trim(),
        email: email.trim(),
        emailVerified: current.emailVerified && current.email == email.trim(),
        phone: phone,
        phoneVerified: current.phoneVerified && current.phone == phone,
      ),
    );
  }

  /// Records an explicit consent decision. Withdrawing the address consent
  /// deletes the stored address immediately (data minimisation).
  Future<void> setConsent(ConsentPurpose purpose, {required bool granted}) {
    final current = _require();
    final consents = Map.of(current.consents)
      ..[purpose] = ConsentRecord(
        purpose: purpose,
        granted: granted,
        decidedAt: _clock(),
      );
    final dropAddress =
        purpose == ConsentPurpose.storeShippingAddress && !granted;
    return _save(
      current.copyWith(
        consents: Map.unmodifiable(consents),
        address: dropAddress ? () => null : null,
      ),
    );
  }

  /// Stores an address together with the consent to do so.
  Future<void> saveAddress(PostalAddress address) async {
    final current = _require();
    if (!current.hasConsent(ConsentPurpose.storeShippingAddress)) {
      await setConsent(ConsentPurpose.storeShippingAddress, granted: true);
    }
    _providerAddress = null;
    await _save(_require().copyWith(address: () => address));
  }

  Future<void> markOptionalPromptsShown() =>
      _save(_require().copyWith(optionalPromptsShown: true));

  /// Right to erasure (GDPR Art. 17) for the locally stored copy.
  Future<void> deleteAllData() async {
    final current = _profile;
    if (current == null) return;
    await _repository.delete(current.accountKey);
    _profile = null;
    _loadedKey = null;
    notifyListeners();
  }

  void reset() {
    _profile = null;
    _loadedKey = null;
    _providerAddress = null;
    notifyListeners();
  }

  UserProfile _require() {
    final profile = _profile;
    if (profile == null) throw StateError('No profile loaded');
    return profile;
  }

  Future<void> _save(UserProfile profile) async {
    await _repository.save(profile);
    _profile = profile;
    notifyListeners();
  }
}
