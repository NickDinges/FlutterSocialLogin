import 'package:flutter/foundation.dart';
import 'package:social_login/social_login.dart';

import 'consent.dart';

/// Shipping address entered or confirmed by the user.
@immutable
class PostalAddress {
  const PostalAddress({
    required this.recipient,
    required this.street,
    required this.postalCode,
    required this.city,
    required this.countryCode,
    this.addressLine2,
  });

  final String recipient;

  /// Street and house number.
  final String street;
  final String? addressLine2;
  final String postalCode;
  final String city;

  /// ISO 3166-1 alpha-2, e.g. `DE`.
  final String countryCode;

  List<String> get lines => [
    recipient,
    street,
    if (addressLine2 != null && addressLine2!.isNotEmpty) addressLine2!,
    '$postalCode $city',
    countryCode,
  ];

  Map<String, Object?> toJson() => {
    'recipient': recipient,
    'street': street,
    'addressLine2': addressLine2,
    'postalCode': postalCode,
    'city': city,
    'countryCode': countryCode,
  };

  static PostalAddress? fromJson(Object? json) {
    if (json is! Map) return null;
    String? read(String key) =>
        json[key] is String ? json[key] as String : null;
    final recipient = read('recipient');
    final street = read('street');
    final postalCode = read('postalCode');
    final city = read('city');
    final country = read('countryCode');
    if (recipient == null ||
        street == null ||
        postalCode == null ||
        city == null ||
        country == null) {
      return null;
    }
    return PostalAddress(
      recipient: recipient,
      street: street,
      addressLine2: read('addressLine2'),
      postalCode: postalCode,
      city: city,
      countryCode: country,
    );
  }

  @override
  String toString() => 'PostalAddress(<redacted>)';
}

/// The app's user profile: the data required for orders plus optional,
/// consent-based data.
@immutable
class UserProfile {
  const UserProfile({
    required this.accountKey,
    required this.providerId,
    this.givenName = '',
    this.familyName = '',
    this.email = '',
    this.emailVerified = false,
    this.phone = '',
    this.phoneVerified = false,
    this.address,
    this.consents = const {},
    this.optionalPromptsShown = false,
  });

  /// Pre-fills a new profile from what the identity provider delivered.
  ///
  /// A provider address is NOT copied: storing it requires the user's
  /// consent first ([ConsentPurpose.storeShippingAddress]).
  factory UserProfile.fromSocialUser({
    required String accountKey,
    required String providerId,
    SocialUser? user,
  }) {
    final (given, family) = _splitName(user);
    return UserProfile(
      accountKey: accountKey,
      providerId: providerId,
      givenName: given,
      familyName: family,
      email: user?.email ?? '',
      emailVerified: user?.emailVerified ?? false,
      phone: user?.phoneNumber ?? '',
      phoneVerified: user?.phoneNumberVerified ?? false,
    );
  }

  final String accountKey;
  final String providerId;
  final String givenName;
  final String familyName;
  final String email;

  /// `true` only if the identity provider confirmed this exact address.
  final bool emailVerified;

  /// E.164, e.g. `+491711234567`.
  final String phone;
  final bool phoneVerified;

  /// Only present while [ConsentPurpose.storeShippingAddress] is granted.
  final PostalAddress? address;
  final Map<ConsentPurpose, ConsentRecord> consents;

  /// Whether the user has already been asked about the optional data.
  final bool optionalPromptsShown;

  String get fullName => '$givenName $familyName'.trim();

  bool get isComplete =>
      givenName.isNotEmpty &&
      familyName.isNotEmpty &&
      email.isNotEmpty &&
      phone.isNotEmpty;

  bool hasConsent(ConsentPurpose purpose) =>
      consents[purpose]?.granted ?? false;

  UserProfile copyWith({
    String? givenName,
    String? familyName,
    String? email,
    bool? emailVerified,
    String? phone,
    bool? phoneVerified,
    PostalAddress? Function()? address,
    Map<ConsentPurpose, ConsentRecord>? consents,
    bool? optionalPromptsShown,
  }) => UserProfile(
    accountKey: accountKey,
    providerId: providerId,
    givenName: givenName ?? this.givenName,
    familyName: familyName ?? this.familyName,
    email: email ?? this.email,
    emailVerified: emailVerified ?? this.emailVerified,
    phone: phone ?? this.phone,
    phoneVerified: phoneVerified ?? this.phoneVerified,
    address: address == null ? this.address : address(),
    consents: consents ?? this.consents,
    optionalPromptsShown: optionalPromptsShown ?? this.optionalPromptsShown,
  );

  Map<String, Object?> toJson() => {
    'accountKey': accountKey,
    'providerId': providerId,
    'givenName': givenName,
    'familyName': familyName,
    'email': email,
    'emailVerified': emailVerified,
    'phone': phone,
    'phoneVerified': phoneVerified,
    'address': address?.toJson(),
    'consents': [for (final c in consents.values) c.toJson()],
    'optionalPromptsShown': optionalPromptsShown,
  };

  static UserProfile? fromJson(Object? json) {
    if (json is! Map) return null;
    final accountKey = json['accountKey'];
    final providerId = json['providerId'];
    if (accountKey is! String || providerId is! String) return null;
    String str(String key) => json[key] is String ? json[key] as String : '';
    bool flag(String key) => json[key] == true;

    final consents = <ConsentPurpose, ConsentRecord>{};
    final rawConsents = json['consents'];
    if (rawConsents is List) {
      for (final raw in rawConsents) {
        final record = ConsentRecord.fromJson(raw);
        if (record != null) consents[record.purpose] = record;
      }
    }
    final addressAllowed =
        consents[ConsentPurpose.storeShippingAddress]?.granted ?? false;

    return UserProfile(
      accountKey: accountKey,
      providerId: providerId,
      givenName: str('givenName'),
      familyName: str('familyName'),
      email: str('email'),
      emailVerified: flag('emailVerified'),
      phone: str('phone'),
      phoneVerified: flag('phoneVerified'),
      // Defensive: never resurrect an address without a valid consent.
      address: addressAllowed ? PostalAddress.fromJson(json['address']) : null,
      consents: Map.unmodifiable(consents),
      optionalPromptsShown: flag('optionalPromptsShown'),
    );
  }

  static (String, String) _splitName(SocialUser? user) {
    if (user == null) return ('', '');
    final given = user.givenName;
    final family = user.familyName;
    if (given != null || family != null) return (given ?? '', family ?? '');
    final name = user.name?.trim() ?? '';
    final index = name.lastIndexOf(' ');
    if (index <= 0) return (name, '');
    return (name.substring(0, index), name.substring(index + 1));
  }

  @override
  String toString() => 'UserProfile(provider: $providerId, <redacted>)';
}
