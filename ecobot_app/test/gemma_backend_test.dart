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
}
