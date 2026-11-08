import 'package:flutter_test/flutter_test.dart';
import 'package:social_login/social_login.dart';

import 'support/fakes.dart';

void main() {
  final now = DateTime.utc(2026, 1, 1, 12);

  Map<String, Object?> claims({Map<String, Object?> overrides = const {}}) => {
    'iss': 'https://issuer.example',
    'sub': 'user-1',
    'aud': 'client-1',
    'exp': epoch(now.add(const Duration(minutes: 10))),
    'iat': epoch(now.subtract(const Duration(minutes: 1))),
    'nonce': 'n-1',
    ...overrides,
  };

  final validator = IdTokenValidator(
    clientIds: {'client-1'},
    issuerValidator: IdTokenValidator.exactIssuer({'https://issuer.example'}),
    clock: () => now,
  );

  Matcher violation() => throwsA(
    isA<SocialLoginException>().having(
      (e) => e.code,
      'code',
      SocialLoginErrorCode.securityViolation,
    ),
  );

  test('accepts a valid token', () {
    final token = IdToken.parse(fakeJwt(claims()));
    validator.validate(token, expectedNonce: 'n-1');
    expect(token.subject, 'user-1');
    expect(token.toString(), isNot(contains('user-1')));
  });

  test('rejects alg none and malformed tokens', () {
    expect(() => IdToken.parse(fakeJwt(claims(), alg: 'none')), violation());
    expect(() => IdToken.parse('a.b'), throwsA(isA<SocialLoginException>()));
    expect(
      () => IdToken.parse('${fakeJwt(claims()).split('.').take(2).join('.')}.'),
      throwsA(isA<SocialLoginException>()),
    );
    expect(
      () => IdToken.parse('!!.??.xx'),
      throwsA(isA<SocialLoginException>()),
    );
    expect(
      () => IdToken.parse('a' * (IdToken.maxLength + 1)),
      throwsA(isA<SocialLoginException>()),
    );
  });

  final cases = <String, Map<String, Object?>>{
    'wrong issuer': {'iss': 'https://evil.example'},
    'missing subject': {'sub': null},
    'wrong audience': {'aud': 'other-client'},
    'multiple audiences without azp': {
      'aud': ['client-1', 'other'],
    },
    'foreign azp': {'azp': 'other'},
    'expired': {'exp': epoch(now.subtract(const Duration(minutes: 6)))},
    'missing exp': {'exp': null},
    'issued in the future': {'iat': epoch(now.add(const Duration(minutes: 6)))},
    'too old': {'iat': epoch(now.subtract(const Duration(hours: 2)))},
    'nonce mismatch': {'nonce': 'other'},
    'missing nonce': {'nonce': null},
  };
  cases.forEach((name, overrides) {
    test('rejects: $name', () {
      final token = IdToken.parse(fakeJwt(claims(overrides: overrides)));
      expect(
        () => validator.validate(token, expectedNonce: 'n-1'),
        violation(),
      );
    });
  });

  test('accepts multiple audiences with matching azp', () {
    final token = IdToken.parse(
      fakeJwt(
        claims(
          overrides: {
            'aud': ['client-1', 'other'],
            'azp': 'client-1',
          },
        ),
      ),
    );
    validator.validate(token, expectedNonce: 'n-1');
  });

  test('tolerates small clock skew', () {
    final token = IdToken.parse(
      fakeJwt(
        claims(
          overrides: {'exp': epoch(now.subtract(const Duration(minutes: 2)))},
        ),
      ),
    );
    validator.validate(token, expectedNonce: 'n-1');
  });

  test('parses string booleans (Apple)', () {
    final token = IdToken.parse(
      fakeJwt(claims(overrides: {'email_verified': 'true'})),
    );
    expect(token.emailVerified, isTrue);
  });

  group('Microsoft issuer validation', () {
    const tid = '72f988bf-86f1-41af-91ab-2d7cd011db47';
    IdToken msToken(String iss, String tid) =>
        IdToken.parse(fakeJwt(claims(overrides: {'iss': iss, 'tid': tid})));

    test('common accepts the token tenant', () {
      final v = MicrosoftProvider.microsoftIssuerValidator('common');
      expect(
        v(
          'https://login.microsoftonline.com/$tid/v2.0',
          msToken('https://login.microsoftonline.com/$tid/v2.0', tid),
        ),
        isTrue,
      );
    });

    test('issuer must match tid claim', () {
      final v = MicrosoftProvider.microsoftIssuerValidator('common');
      const other = '00000000-0000-0000-0000-000000000001';
      expect(
        v(
          'https://login.microsoftonline.com/$other/v2.0',
          msToken('https://login.microsoftonline.com/$other/v2.0', tid),
        ),
        isFalse,
      );
    });

    test('consumers / organizations / tenant id restrictions', () {
      const consumers = MicrosoftProvider.consumersTenantId;
      final consumerIss = 'https://login.microsoftonline.com/$consumers/v2.0';
      final orgIss = 'https://login.microsoftonline.com/$tid/v2.0';
      expect(
        MicrosoftProvider.microsoftIssuerValidator('consumers')(
          orgIss,
          msToken(orgIss, tid),
        ),
        isFalse,
      );
      expect(
        MicrosoftProvider.microsoftIssuerValidator('organizations')(
          consumerIss,
          msToken(consumerIss, consumers),
        ),
        isFalse,
      );
      expect(
        MicrosoftProvider.microsoftIssuerValidator(tid)(
          orgIss,
          msToken(orgIss, tid),
        ),
        isTrue,
      );
      expect(
        MicrosoftProvider.microsoftIssuerValidator(tid)(
          consumerIss,
          msToken(consumerIss, consumers),
        ),
        isFalse,
      );
    });
  });
}
