import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Minimal key/value store for session secrets.
abstract interface class SessionStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Stores values in the iOS/macOS Keychain or in Android storage encrypted
/// with a key from the Android Keystore.
///
/// Items are bound to this device (`*_this_device`) so they are neither
/// synced to iCloud nor restored from backups onto other devices.
class SecureSessionStore implements SessionStore {
  SecureSessionStore({FlutterSecureStorage? storage, this.keyPrefix = 'sl.'})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
            mOptions: MacOsOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  final FlutterSecureStorage _storage;
  final String keyPrefix;

  @override
  Future<String?> read(String key) => _storage.read(key: '$keyPrefix$key');

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: '$keyPrefix$key', value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: '$keyPrefix$key');
}

/// Volatile store, e.g. for tests or "remember me" switched off.
class InMemorySessionStore implements SessionStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);
}
