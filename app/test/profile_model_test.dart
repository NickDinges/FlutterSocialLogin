import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:social_login/social_login.dart';
import 'package:social_login_demo/profile/consent.dart';
import 'package:social_login_demo/profile/profile_controller.dart';
import 'package:social_login_demo/profile/profile_repository.dart';
import 'package:social_login_demo/profile/user_profile.dart';
import 'package:social_login_demo/profile/validators.dart';

import 'support.dart';

void main() {
  group('Validators', () {
    test('phone numbers are normalised to E.164', () {
      expect(Validators.normalizePhone('+49 (171) 123-4567'), '+491711234567');
      expect(Validators.normalizePhone('0043 664 1234567'), '+436641234567');
      expect(Validators.normalizePhone('0171 1234567'), isNull);
      expect(Validators.normalizePhone('+12'), isNull);
      expect(Validators.phone('0171 1234567'), contains('Ländervorwahl'));
    });

    test('names, e-mail and postal codes', () {
      expect(Validators.name('Anna-Lena O\'Brien'), isNull);
      expect(Validators.name('Zoë Müller'), isNull);
      expect(Validators.name('<script>'), isNotNull);
      expect(Validators.email('a@b.de'), isNull);
      expect(Validators.email('a@b'), isNotNull);
      expect(Validators.postalCode('10115', 'DE'), isNull);
      expect(Validators.postalCode('1011', 'DE'), isNotNull);
      expect(Validators.postalCode('8001', 'CH'), isNull);
      expect(Validators.postalCode('1234 AB', 'NL'), isNull);
    });
  });

  group('UserProfile', () {
    test('prefill splits a full name and never copies the address', () {
      final p = UserProfile.fromSocialUser(
        accountKey: 'k',
        providerId: 'apple',
        user: const SocialUser(
          providerId: 'apple',
          id: '1',
          name: 'Ada King Lovelace',
          address: SocialAddress(locality: 'London'),
        ),
      );
      expect(p.givenName, 'Ada King');
      expect(p.familyName, 'Lovelace');
      expect(p.address, isNull);
      expect(p.isComplete, isFalse);
    });

    test('json round trip; address without consent is dropped', () {
      const address = PostalAddress(
        recipient: 'Ada',
        street: 'Hauptstr. 1',
        postalCode: '10115',
        city: 'Berlin',
        countryCode: 'DE',
      );
      final withConsent = UserProfile(
        accountKey: 'k',
        providerId: 'google',
        givenName: 'Ada',
        address: address,
        consents: {
          ConsentPurpose.storeShippingAddress: ConsentRecord(
            purpose: ConsentPurpose.storeShippingAddress,
            granted: true,
            decidedAt: DateTime.utc(2026, 11, 8),
          ),
        },
      );
      final restored = UserProfile.fromJson(
        json.decode(json.encode(withConsent.toJson())),
      )!;
      expect(restored.address!.city, 'Berlin');
      expect(restored.consents.values.single.textVersion, consentTextVersion);

      final tampered = withConsent.toJson()..['consents'] = <Object?>[];
      expect(UserProfile.fromJson(tampered)!.address, isNull);
    });
  });

  group('ProfileController', () {
    test('persists per account and erases on request', () async {
      final store = InMemorySessionStore();
      final controller = ProfileController(
        repository: LocalProfileRepository(store),
        clock: () => DateTime.utc(2026, 11, 8, 10),
      );
      await controller.load(
        accountKey: 'google:sub-1',
        providerId: 'google',
        user: googleUser,
      );
      await controller.updatePersonalData(
        givenName: 'Ada',
        familyName: 'Lovelace',
        email: 'ada@example.com',
        phone: '+491711234567',
      );
      expect(controller.profile!.emailVerified, isTrue);
      await controller.setConsent(
        ConsentPurpose.shippingUpdatesEmail,
        granted: true,
      );

      final other = ProfileController(
        repository: LocalProfileRepository(store),
      );
      await other.load(accountKey: 'google:sub-1', providerId: 'google');
      expect(other.profile!.phone, '+491711234567');
      expect(
        other.profile!.consents[ConsentPurpose.shippingUpdatesEmail]!.decidedAt,
        DateTime.utc(2026, 11, 8, 10),
      );

      final stranger = ProfileController(
        repository: LocalProfileRepository(store),
      );
      await stranger.load(accountKey: 'google:sub-2', providerId: 'google');
      expect(stranger.profile!.phone, isEmpty);

      await other.deleteAllData();
      expect(await store.read('profile.google:sub-1'), isNull);
    });
  });
}
