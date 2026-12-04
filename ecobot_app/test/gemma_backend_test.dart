import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/ai/gemma_service.dart';

void main() {
  test('Windows asks for the CPU backend, so a GPU crash never happens', () {
    expect(preferredBackendFor('windows'), PreferredBackend.cpu);
  });

  test('phones let the plugin try the GPU first', () {
    expect(preferredBackendFor('android'), isNull);
  });

  test('Windows waits p95 x 2 for the slower CPU; phones keep 20 s', () {
    expect(generationTimeoutFor('windows'), const Duration(seconds: 72));
    expect(
      generationTimeoutFor('android'),
      GemmaService.defaultGenerationTimeout,
    );
  });
}
