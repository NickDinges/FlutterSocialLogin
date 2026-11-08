/// Form validators. They return a German error message or `null`.
///
/// Client-side validation only improves UX; the backend must validate again.
class Validators {
  const Validators._();

  static final RegExp _name = RegExp(r"^[\p{L}\p{M}' .\-]+$", unicode: true);
  static final RegExp _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');
  static final RegExp _e164 = RegExp(r'^\+[1-9]\d{6,14}$');
  static final RegExp _control = RegExp(r'[\u0000-\u001F\u007F]');

  static String? name(String? value, {String label = 'Name'}) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return '$label ist erforderlich';
    if (v.length > 100) return '$label ist zu lang';
    if (!_name.hasMatch(v)) return '$label enthält ungültige Zeichen';
    return null;
  }

  static String? email(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'E-Mail ist erforderlich';
    if (v.length > 254 || !_email.hasMatch(v)) {
      return 'Ungültige E-Mail-Adresse';
    }
    return null;
  }

  /// Normalises a phone number to E.164 (`+491711234567`) or returns
  /// `null` if that is not possible.
  static String? normalizePhone(String? value) {
    var v = (value ?? '').replaceAll(RegExp(r'[\s\-/().]'), '');
    if (v.startsWith('00')) v = '+${v.substring(2)}';
    return _e164.hasMatch(v) ? v : null;
  }

  static String? phone(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Telefonnummer ist erforderlich';
    if (normalizePhone(v) != null) return null;
    if (v.startsWith('0')) {
      return 'Bitte mit Ländervorwahl, z. B. +49 171 1234567';
    }
    return 'Ungültige Telefonnummer';
  }

  static String? requiredText(
    String? value, {
    required String label,
    int maxLength = 100,
  }) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return '$label ist erforderlich';
    return optionalText(v, label: label, maxLength: maxLength);
  }

  static String? optionalText(
    String? value, {
    required String label,
    int maxLength = 100,
  }) {
    final v = value?.trim() ?? '';
    if (v.length > maxLength) return '$label ist zu lang';
    if (_control.hasMatch(v)) return '$label enthält ungültige Zeichen';
    return null;
  }

  static final Map<String, RegExp> _postalCodes = {
    'DE': RegExp(r'^\d{5}$'),
    'AT': RegExp(r'^\d{4}$'),
    'CH': RegExp(r'^\d{4}$'),
    'LI': RegExp(r'^\d{4}$'),
    'LU': RegExp(r'^\d{4}$'),
    'BE': RegExp(r'^\d{4}$'),
    'DK': RegExp(r'^\d{4}$'),
    'NL': RegExp(r'^\d{4} ?[A-Za-z]{2}$'),
    'PL': RegExp(r'^\d{2}-\d{3}$'),
    'CZ': RegExp(r'^\d{3} ?\d{2}$'),
    'FR': RegExp(r'^\d{5}$'),
    'IT': RegExp(r'^\d{5}$'),
    'ES': RegExp(r'^\d{5}$'),
  };

  static String? postalCode(String? value, String countryCode) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'PLZ ist erforderlich';
    final pattern = _postalCodes[countryCode];
    if (pattern != null && !pattern.hasMatch(v)) return 'Ungültige PLZ';
    if (v.length > 12) return 'Ungültige PLZ';
    return null;
  }
}

/// Supported shipping countries (ISO 3166-1 alpha-2 → display name).
const Map<String, String> shippingCountries = {
  'DE': 'Deutschland',
  'AT': 'Österreich',
  'CH': 'Schweiz',
  'LI': 'Liechtenstein',
  'LU': 'Luxemburg',
  'BE': 'Belgien',
  'NL': 'Niederlande',
  'FR': 'Frankreich',
  'IT': 'Italien',
  'ES': 'Spanien',
  'PL': 'Polen',
  'CZ': 'Tschechien',
  'DK': 'Dänemark',
};
