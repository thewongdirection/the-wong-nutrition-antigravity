import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Small key/value storage for settings that belong to this device only.
/// Nothing stored here is uploaded to Firestore or included in a backup.
abstract class LocalSettingsStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Production storage, on the same encrypted device storage as the optional
/// Gemini key (Android Keystore, iOS Keychain, Web Crypto).
class SecureLocalSettingsStore implements LocalSettingsStore {
  SecureLocalSettingsStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  static const String _prefix = 'wong_nutrition_setting_';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: '$_prefix$key');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: '$_prefix$key', value: value);
    } catch (_) {
      // Storage can be unavailable (a restricted iframe, a test host); the
      // setting then lasts for this run of the app only.
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: '$_prefix$key');
    } catch (_) {}
  }
}

/// In-memory settings for deterministic unit and widget tests.
class MemorySettingsStore implements LocalSettingsStore {
  MemorySettingsStore([Map<String, String>? initial]) : values = {...?initial};

  final Map<String, String> values;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}
