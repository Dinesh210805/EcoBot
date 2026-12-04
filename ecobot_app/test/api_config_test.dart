import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/providers.dart';

void main() {
  const storage = FlutterSecureStorage();

  test('old prefs keys move to the keystore and leave prefs', () async {
    SharedPreferences.setMockInitialValues({
      'groq_api_key': 'gsk_old',
      'exa_api_key': '',
      'groq_model': 'some-model',
    });
    FlutterSecureStorage.setMockInitialValues({});

    final config = await ApiConfig.load();

    final prefs = await SharedPreferences.getInstance();
    expect(config.groqApiKey, 'gsk_old');
    expect(await storage.read(key: 'groq_api_key'), 'gsk_old');
    expect(prefs.containsKey('groq_api_key'), isFalse);
    expect(prefs.containsKey('exa_api_key'), isFalse);
    // Settings that aren't secret stay in prefs.
    expect(prefs.getString('groq_model'), 'some-model');
  });

  test('a stored key of the removed web search is deleted', () async {
    SharedPreferences.setMockInitialValues({'exa_api_key': 'exa_old'});
    FlutterSecureStorage.setMockInitialValues({'exa_api_key': 'exa_old'});
    final prefs = await SharedPreferences.getInstance();

    await ApiConfig.migrateSecrets(prefs, storage);

    expect(prefs.containsKey('exa_api_key'), isFalse);
    expect(await storage.read(key: 'exa_api_key'), isNull);
  });

  test('running the migration twice changes nothing', () async {
    SharedPreferences.setMockInitialValues({'gemini_api_key': 'AIza_old'});
    FlutterSecureStorage.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await ApiConfig.migrateSecrets(prefs, storage);
    await storage.write(key: 'gemini_api_key', value: 'AIza_new');
    await ApiConfig.migrateSecrets(prefs, storage);

    expect(await storage.read(key: 'gemini_api_key'), 'AIza_new');
  });

  test('save writes secrets to the keystore only', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});

    await ApiConfig(openaiApiKey: 'sk_x').save();

    final prefs = await SharedPreferences.getInstance();
    expect(await storage.read(key: 'openai_api_key'), 'sk_x');
    expect(prefs.containsKey('openai_api_key'), isFalse);
  });

  test('no client is built without a key', () async {
    final classifier = CloudClassifier();
    await ApiConfig(groqApiKey: 'gsk_x').applyTo(classifier);
    expect(classifier.sourceName, isNot('none'));

    await ApiConfig().applyTo(classifier);
    expect(classifier.isAvailable, isFalse);
    expect(classifier.sourceName, 'none');
  });
}
