import 'package:flutter_test/flutter_test.dart';
import 'package:social_login/social_login.dart';
import 'package:social_login/src/oauth/secure_random.dart';

void main() {
  group('Pkce', () {
    test(
      'computes the S256 challenge (reference value from Python hashlib)',
      () {
        final pkce = Pkce.fromVerifier(
          'dBjftJeZ4CVP-mJ92K9JKaNLmeZp0V9PRD8P_mJoNtg',
        );
        expect(
          pkce.codeChallenge,
          '84ewaTrfC2ZNQVPDVVDz9XsZ1-cG6vS9X3jblwL3flU',
        );
        expect(Pkce.method, 'S256');
      },
    );

    test('generates RFC 7636 compliant, unique verifiers', () {
      final seen = <String>{};
      for (var i = 0; i < 200; i++) {
        final pkce = Pkce.generate();
        expect(
          pkce.codeVerifier,
          matches(RegExp(r'^[A-Za-z0-9\-._~]{43,128}$')),
        );
        expect(pkce.codeChallenge, isNot(contains('=')));
        expect(seen.add(pkce.codeVerifier), isTrue);
      }
    });

    test('rejects invalid verifiers', () {
      expect(() => Pkce.fromVerifier('short'), throwsArgumentError);
      expect(() => Pkce.fromVerifier('a' * 129), throwsArgumentError);
      expect(() => Pkce.fromVerifier('${'a' * 43}+'), throwsArgumentError);
    });

    test('does not leak secrets via toString', () {
      final pkce = Pkce.generate();
      expect(pkce.toString(), isNot(contains(pkce.codeVerifier)));
    });
  });

  group('secure random helpers', () {
    test('random strings are url safe and long enough', () {
      final s = secureRandomString();
      expect(s.length, greaterThanOrEqualTo(43));
      expect(s, matches(RegExp(r'^[A-Za-z0-9\-_]+$')));
    });

    test('constantTimeEquals', () {
      expect(constantTimeEquals('abc', 'abc'), isTrue);
      expect(constantTimeEquals('abc', 'abd'), isFalse);
      expect(constantTimeEquals('abc', 'abcd'), isFalse);
      expect(constantTimeEquals('', ''), isTrue);
    });
  });
}
