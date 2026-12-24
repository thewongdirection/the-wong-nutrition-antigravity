// Local storage of the optional Gemini key (docs/SECURITY.md section 6).
// No key in this file is real.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/local_key_storage.dart';
import 'package:the_wong_nutrition/services/meal_photo_analyzer.dart';

import 'support.dart';

const _channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

/// A store whose device storage always fails.
class _BrokenStore implements LocalSecretStore {
  int writes = 0;
  int deletes = 0;

  @override
  Future<String> readGeminiKey() async => '';

  @override
  Future<void> writeGeminiKey(String value) async => writes++;

  @override
  Future<void> deleteGeminiKey() async => deletes++;
}

MealPhotoAnalyzerService _analyzer(LocalSecretStore store) => MealPhotoAnalyzerService(
  client: forbiddenClient(),
  apiBaseUrl: fakeBaseUrl,
  secretStore: store,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MemorySecretStore', () {
    test('starts empty', () async {
      expect(await MemorySecretStore().readGeminiKey(), '');
    });

    test('write then read, trimmed', () async {
      final store = MemorySecretStore();
      await store.writeGeminiKey('  $fakeKey \n');
      expect(await store.readGeminiKey(), fakeKey);
    });

    test('a second write replaces the first', () async {
      final store = MemorySecretStore('first-not-real');
      await store.writeGeminiKey('second-not-real');
      expect(await store.readGeminiKey(), 'second-not-real');
    });

    test('delete empties it, and deleting twice is harmless', () async {
      final store = MemorySecretStore(fakeKey);
      await store.deleteGeminiKey();
      await store.deleteGeminiKey();
      expect(await store.readGeminiKey(), '');
    });
  });

  group('SecureLocalSecretStore on a device', () {
    final calls = <MethodCall>[];
    final device = <String, String>{};

    setUp(() {
      calls.clear();
      device.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
            calls.add(call);
            final args = (call.arguments as Map?) ?? const {};
            final key = args['key'] as String?;
            switch (call.method) {
              case 'read':
                return device[key];
              case 'write':
                device[key!] = args['value'] as String;
                return null;
              case 'delete':
                device.remove(key);
                return null;
              default:
                return null;
            }
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, null);
    });

    test('uses the one documented storage name', () async {
      final store = SecureLocalSecretStore();
      await store.writeGeminiKey(fakeKey);
      expect(device.keys, ['wong_nutrition_gemini_vision_key']);
      expect(device.values.single, fakeKey);
    });

    test('write, read and delete round trip', () async {
      final store = SecureLocalSecretStore();
      await store.writeGeminiKey('  $fakeKey  ');
      expect(await store.readGeminiKey(), fakeKey);
      await store.deleteGeminiKey();
      expect(await store.readGeminiKey(), '');
      expect(device, isEmpty);
    });

    test('nothing stored reads as empty', () async {
      expect(await SecureLocalSecretStore().readGeminiKey(), '');
    });

    test('a stored value with stray whitespace is trimmed on read', () async {
      device['wong_nutrition_gemini_vision_key'] = ' $fakeKey\n';
      expect(await SecureLocalSecretStore().readGeminiKey(), fakeKey);
    });

    test('on iOS the key is kept on this device only and is not synchronised', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await SecureLocalSecretStore().writeGeminiKey(fakeKey);
      final write = calls.firstWhere((c) => c.method == 'write');
      final options = ((write.arguments as Map)['options'] as Map).cast<String, Object?>();
      expect(options['accessibility'], 'first_unlock_this_device');
      expect('${options['synchronizable']}', 'false');
    });
  });

  group('SecureLocalSecretStore when device storage is unavailable', () {
    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
            throw PlatformException(code: 'unavailable', message: 'storage locked');
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, null);
    });

    test('read gives empty; write and delete do not throw', () async {
      final store = SecureLocalSecretStore();
      expect(await store.readGeminiKey(), '');
      await store.writeGeminiKey(fakeKey);
      await store.deleteGeminiKey();
    });

    test('the analyzer still starts, saves in memory and clears', () async {
      final analyzer = _analyzer(SecureLocalSecretStore());
      await analyzer.loadSavedGeminiKey();
      expect(analyzer.hasUserGeminiKey, isFalse);
      expect(await analyzer.saveUserGeminiApiKey(fakeKey), isTrue);
      expect(analyzer.hasUserGeminiKey, isTrue);
      await analyzer.clearSavedGeminiKey();
      expect(analyzer.hasUserGeminiKey, isFalse);
    });
  });

  group('the analyzer and the store together', () {
    test('saving a valid key writes it once', () async {
      final store = MemorySecretStore();
      final analyzer = _analyzer(store);
      expect(await analyzer.saveUserGeminiApiKey(' $fakeKey '), isTrue);
      expect(await store.readGeminiKey(), fakeKey);
      expect(analyzer.userGeminiApiKey, fakeKey);
    });

    test('a malformed key is refused and nothing is written or deleted', () async {
      final store = _BrokenStore();
      final analyzer = _analyzer(store);
      for (final bad in ['two words', 'tab\tinside', 'line\nbreak', 'k' * 129]) {
        expect(await analyzer.saveUserGeminiApiKey(bad), isFalse, reason: bad);
      }
      expect(store.writes, 0);
      expect(store.deletes, 0);
    });

    test('a malformed key does not overwrite a good saved one', () async {
      final store = MemorySecretStore();
      final analyzer = _analyzer(store);
      await analyzer.saveUserGeminiApiKey(fakeKey);
      expect(await analyzer.saveUserGeminiApiKey('bad key'), isFalse);
      expect(await store.readGeminiKey(), fakeKey);
      expect(analyzer.userGeminiApiKey, fakeKey);
    });

    test('saving an empty key deletes the stored one', () async {
      final store = MemorySecretStore(fakeKey);
      final analyzer = _analyzer(store);
      await analyzer.loadSavedGeminiKey();
      expect(await analyzer.saveUserGeminiApiKey(''), isTrue);
      expect(await store.readGeminiKey(), '');
      expect(analyzer.hasUserGeminiKey, isFalse);
    });

    test('a key saved by one run is loaded by the next', () async {
      final store = MemorySecretStore();
      await _analyzer(store).saveUserGeminiApiKey(fakeKey);
      final next = _analyzer(store);
      expect(next.hasUserGeminiKey, isFalse);
      await next.loadSavedGeminiKey();
      expect(next.userGeminiApiKey, fakeKey);
    });

    test('a stored value that is malformed is not loaded', () async {
      final analyzer = _analyzer(MemorySecretStore('not a\tvalid key'));
      await analyzer.loadSavedGeminiKey();
      expect(analyzer.hasUserGeminiKey, isFalse);
    });

    test('clear wipes memory and storage', () async {
      final store = MemorySecretStore(fakeKey);
      final analyzer = _analyzer(store);
      await analyzer.loadSavedGeminiKey();
      await analyzer.clearSavedGeminiKey();
      expect(analyzer.hasUserGeminiKey, isFalse);
      expect(await store.readGeminiKey(), '');
    });
  });
}
