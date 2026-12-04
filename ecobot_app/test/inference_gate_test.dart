import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/ai/inference_gate.dart';

void main() {
  test('two actions started together never overlap', () async {
    final gate = InferenceGate(timeout: const Duration(seconds: 5));
    final events = <String>[];

    Future<String?> work(String name) async {
      events.add('$name start');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      events.add('$name end');
      return name;
    }

    final results = await Future.wait([
      gate.run(() => work('a')),
      gate.run(() => work('b')),
    ]);

    expect(results, ['a', 'b']);
    expect(events, ['a start', 'a end', 'b start', 'b end']);
  });

  test('a slow action times out to null, and the next waits for it', () async {
    final gate = InferenceGate(timeout: const Duration(milliseconds: 30));
    final slowDone = Completer<void>();
    var stopAsked = false;
    var slowFinished = false;

    final slow = gate.run<String>(() async {
      await slowDone.future;
      slowFinished = true;
      return 'late';
    }, onTimeout: () => stopAsked = true);

    expect(await slow, isNull);
    expect(stopAsked, isTrue);

    var nextStartedWhileSlowRan = false;
    final next = gate.run<String>(() async {
      nextStartedWhileSlowRan = !slowFinished;
      return 'next';
    });
    // Let the slow action finish (as stopGeneration would make it).
    slowDone.complete();

    expect(await next, 'next');
    expect(nextStartedWhileSlowRan, isFalse);
  });

  test('an action that throws does not block the next one', () async {
    final gate = InferenceGate(timeout: const Duration(seconds: 5));

    await expectLater(
      gate.run<String>(() async => throw Exception('native error')),
      throwsException,
    );
    expect(await gate.run(() async => 'ok'), 'ok');
  });
}
