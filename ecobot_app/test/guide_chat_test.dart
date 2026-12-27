import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/guides/guide_chat.dart';

import 'fakes.dart' show shippedGuides;

/// A model that writes [pieces], then stops; [finished] false is a cut-off.
class _Writer extends GemmaService {
  _Writer(this.pieces, {this.finished = true});

  final List<String> pieces;
  final bool finished;
  String? prompt;

  @override
  Future<({String text, bool finished})?> explain({
    required String systemPrompt,
    required String prompt,
    void Function(String soFar)? onText,
  }) async {
    this.prompt = prompt;
    var text = '';
    for (final piece in pieces) {
      text += piece;
      onText?.call(text);
    }
    return text.isEmpty ? null : (text: text, finished: finished);
  }
}

void main() {
  final guides = {for (final guide in shippedGuides()) guide.id: guide};
  final compost = guides['compost-start']!;
  final bins = guides['four-bins']!;

  test('the model answers from the guide, and the text streams', () async {
    final model = _Writer(['Use a pot. ', '**Add** dry leaves.']);
    final heard = <String>[];

    final answer = await GuideChat(
      model,
    ).answer(' how do I start? ', compost, onText: heard.add);

    expect(answer, 'Use a pot. Add dry leaves.');
    expect(heard, ['Use a pot.', answer]);
    expect(model.prompt, contains(compost.steps.first));
    expect(model.prompt, endsWith('Question: how do I start?'));
  });

  test('a cut-off answer keeps its whole sentences only', () async {
    final model = _Writer(['Use a pot. Add dry le'], finished: false);
    expect(await GuideChat(model).answer('how', compost), 'Use a pot.');
  });

  test('no whole sentence, or no model, is no answer', () async {
    final cut = _Writer(['Use a po'], finished: false);
    expect(await GuideChat(cut).answer('how', compost), isNull);
    expect(await GuideChat(GemmaService()).answer('how', compost), isNull);
  });

  test('a bin colour the guide does not name is refused', () {
    const text = 'Put it in the red bin.';
    expect(checkedAnswer('how', text, compost), isNull);
    expect(checkedAnswer('how', text, bins), text);
    expect(checkedAnswer('how', 'Use the grey dustbin.', bins), isNull);
  });

  test('a dangerous item never gets the everyday bin', () {
    const text = 'It goes in the blue bin.';
    expect(checkedAnswer('why segregate a used battery', text, bins), isNull);
    expect(checkedAnswer('why segregate paper', text, bins), text);
  });

  test('a reply in Indian script is refused', () {
    expect(checkedAnswer('how', 'सूखे पत्ते डालें।', compost), isNull);
  });
}
