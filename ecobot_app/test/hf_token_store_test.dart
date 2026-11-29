import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ecobot_app/core/ai/hf_token_store.dart';

void main() {
  test('hf_token moves from prefs to keystore once', () async {
    SharedPreferences.setMockInitialValues({'hf_token': 'hf_old'});
    FlutterSecureStorage.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const store = HfTokenStore();

    await store.migrateFromPrefs(prefs);
    expect(await store.read(), 'hf_old');
    expect(prefs.containsKey('hf_token'), isFalse);

    // A token saved since then survives a second run.
    await store.save('hf_new');
    await store.migrateFromPrefs(prefs);
    expect(await store.read(), 'hf_new');
  });

  test('an empty prefs token is dropped, not stored', () async {
    SharedPreferences.setMockInitialValues({'hf_token': ''});
    FlutterSecureStorage.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const store = HfTokenStore();

    await store.migrateFromPrefs(prefs);
    expect(await store.read(), isNull);
    expect(prefs.containsKey('hf_token'), isFalse);
  });
}
