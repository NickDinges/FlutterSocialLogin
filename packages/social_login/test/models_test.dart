import 'package:flutter_test/flutter_test.dart';
import 'package:social_login/social_login.dart';

import 'support/fakes.dart';

void main() {
  test('reads OIDC phone and address claims from the ID token', () {
    final token = IdToken.parse(
      fakeJwt({
        'sub': 's1',
        'given_name': 'Ada',
        'family_name': 'Lovelace',
        'email': 'ada@example.com',
        'email_verified': true,
        'phone_number': '+491711234567',
        'phone_number_verified': 'true',
        'address': {
          'street_address': 'Hauptstr. 1',
          'postal_code': '10115',
          'locality': 'Berlin',
          'country': 'DE',
          'unknown': 'ignored',
        },
      }),
    );
    final user = SocialUser.fromIdToken('oidc', token);
    expect(user.phoneNumber, '+491711234567');
    expect(user.phoneNumberVerified, isTrue);
    expect(user.address!.streetAddress, 'Hauptstr. 1');
    expect(user.address!.country, 'DE');
    expect(user.name, 'Ada Lovelace');
    expect(user.address.toString(), isNot(contains('Hauptstr')));
  });

  test('parses a backend profile defensively', () {
    expect(SocialUser.fromJson('google', {'email': 'x@y.z'}), isNull);
    expect(SocialUser.fromJson('google', 'nope'), isNull);
    final user = SocialUser.fromJson('google', {
      'sub': 's1',
      'given_name': 'A' * 600,
      'phone_number': 42,
      'picture': 'http://insecure.example/p.png',
      'address': {'locality': '   '},
    })!;
    expect(user.givenName, isNull);
    expect(user.phoneNumber, isNull);
    expect(user.pictureUrl, isNull);
    expect(user.address, isNull);
  });

  test('mergeWith only fills gaps and only for the same subject', () {
    const backend = SocialUser(
      providerId: 'apple',
      id: 's1',
      phoneNumber: '+4930123456',
    );
    const device = SocialUser(
      providerId: 'apple',
      id: 's1',
      givenName: 'Ada',
      phoneNumber: '+1555',
      email: 'a@b.c',
      emailVerified: true,
    );
    final merged = backend.mergeWith(device);
    expect(merged.phoneNumber, '+4930123456');
    expect(merged.givenName, 'Ada');
    expect(merged.emailVerified, isTrue);

    const other = SocialUser(providerId: 'apple', id: 's2', givenName: 'Eve');
    expect(backend.mergeWith(other).givenName, isNull);
  });
}
