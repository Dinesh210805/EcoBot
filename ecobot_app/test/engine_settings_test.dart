import 'package:flutter_gemma/flutter_gemma.dart' show PreferredBackend;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ecobot_app/core/ai/engine_settings.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';

/// Tuning the engine without being able to break the app.
void main() {
  const store = EngineSettingsStore();
  final tuned = EngineSettings(
    backend: EngineBackend.cpu,
    speculative: true,
    contextTokens: 4096,
    notes: 5,
    temperature: 0.7,
    topK: 20,
    topP: 0.8,
  );

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('settings survive a save and a read', () async {
    await store.save(tuned);
    expect((await store.read()).toJson(), tuned.toJson());
  });

  test('values out of range, or unreadable, cannot reach the engine', () {
    final wild = EngineSettings(
      contextTokens: 99999,
      notes: 40,
      temperature: 9,
      topK: 0,
      topP: 0,
    );
    expect(wild.contextTokens, 4096);
    expect(wild.notes, 5);
    expect(wild.temperature, 1);
    expect(wild.topK, 1);
    expect(wild.topP, 0.1);
    final defaults = EngineSettings().toJson();
    expect(EngineSettings.fromJson('{"notes":"x"}').toJson(), defaults);
    expect(EngineSettings.fromJson('not json').toJson(), defaults);
    expect(EngineSettings.fromJson(null).toJson(), defaults);
  });

  test('a load that never came back resets the settings', () async {
    await store.save(tuned);
    // The app dies inside the load, so the mark is never taken off.
    store.guarded(tuned, () => Future<void>.delayed(const Duration(days: 1)));
    await pumpEventQueue();

    expect((await store.read()).toJson(), EngineSettings().toJson());
    expect((await store.read()).toJson(), EngineSettings().toJson());
  });

  test('a load that finishes leaves the settings alone', () async {
    await store.save(tuned);
    expect(await store.guarded(tuned, () async => 1), 1);
    expect((await store.read()).toJson(), tuned.toJson());
  });

  test('only backend, speculative and context reload the model', () {
    final base = EngineSettings();
    expect(base.reloadsFor(base.copyWith(temperature: 1, notes: 1)), isFalse);
    expect(base.reloadsFor(base.copyWith(contextTokens: 4096)), isTrue);
    expect(base.reloadsFor(base.copyWith(speculative: () => true)), isTrue);
    expect(base.reloadsFor(base.copyWith(backend: EngineBackend.cpu)), isTrue);
  });

  test('Windows stays on the CPU whatever is chosen', () {
    for (final wanted in EngineBackend.values) {
      expect(preferredBackendFor('windows', wanted), PreferredBackend.cpu);
    }
    expect(preferredBackendFor('android'), isNull);
    expect(
      preferredBackendFor('android', EngineBackend.gpu),
      PreferredBackend.gpu,
    );
  });
}
