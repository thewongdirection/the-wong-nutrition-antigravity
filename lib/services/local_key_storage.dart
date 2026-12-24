import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Abstraction over encrypted device storage for optional user-owned API keys.
/// Keys stored here stay strictly local to this device and are never uploaded to Firestore.
abstract class LocalSecretStore {
  Future<String> readGeminiKey();
  Future<void> writeGeminiKey(String value);
  Future<void> deleteGeminiKey();
}

/// Production hardware-backed / encrypted local storage:
/// - Android: Android Keystore
/// - iOS: Keychain
/// - Web: Web Crypto AES-GCM encrypted browser storage
class SecureLocalSecretStore implements LocalSecretStore {
  SecureLocalSecretStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  static const String _geminiKeyName = 'wong_nutrition_gemini_vision_key';
  final FlutterSecureStorage _storage;

  @override
  Future<String> readGeminiKey() async {
    try {
      return (await _storage.read(key: _geminiKeyName))?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  @override
  Future<void> writeGeminiKey(String value) async {
    try {
      await _storage.write(key: _geminiKeyName, value: value.trim());
    } catch (_) {
      // Fail gracefully if platform storage is unavailable (e.g., restricted iframe).
    }
  }

  @override
  Future<void> deleteGeminiKey() async {
    try {
      await _storage.delete(key: _geminiKeyName);
    } catch (_) {}
  }
}

/// Lightweight in-memory secret store for deterministic unit & widget tests.
class MemorySecretStore implements LocalSecretStore {
  MemorySecretStore([this._value = '']);
  String _value;

  @override
  Future<String> readGeminiKey() async => _value;

  @override
  Future<void> writeGeminiKey(String value) async {
    _value = value.trim();
  }

  @override
  Future<void> deleteGeminiKey() async {
    _value = '';
  }
}
