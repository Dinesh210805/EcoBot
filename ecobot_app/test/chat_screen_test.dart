import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/inference_run.dart';
import 'package:ecobot_app/core/guides/guide.dart';
import 'package:ecobot_app/core/guides/guide_chat.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/ui/eco_icons.dart';
import 'package:ecobot_app/features/chat/chat_message.dart';
import 'package:ecobot_app/features/chat/chat_screen.dart';
import 'package:ecobot_app/features/engine/engine_screen.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/models/waste_classification.dart';
import 'package:ecobot_app/providers.dart';

import 'fakes.dart';

/// The chat inside the app's providers and strings.
Widget chatApp(
  FakeClassificationService service,
  FakeHistoryService history, {
  GuideChat? guideChat,
}) {
  return ProviderScope(
    overrides: [
      classificationServiceProvider.overrideWithValue(service),
      historyServiceProvider.overrideWithValue(history),
      modelManagerProvider.overrideWith(NoModelManager.new),
      guidesProvider.overrideWithValue(shippedGuides()),
      if (guideChat != null) guideChatProvider.overrideWithValue(guideChat),
    ],
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: ChatScreen()),
    ),
  );
}

Future<void> say(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.tap(find.byTooltip('Get answer'));
  await tester.pumpAndSettle();
}

/// A service whose answers wait for [gate], to see the chat while busy.
///
/// [early] is sent through `onEarly` before waiting, as the model's bin
/// arrives while it is still writing.
class SlowService extends FakeClassificationService {
  final gate = Completer<void>();
  ClassificationResult? early;

  @override
  Future<ClassificationResult> classify(
    String itemName, {
    List<String> replies = const [],
    String? earlierItem,
    void Function(ClassificationResult early)? onEarly,
  }) async {
    final first = early;
    if (first != null) onEarly?.call(first);
    await gate.future;
    return super.classify(itemName, replies: replies, earlierItem: earlierItem);
  }
}

/// A guide chat that writes [answer_] in two pieces, as the model does.
class ScriptedGuideChat extends GuideChat {
  ScriptedGuideChat(this.answer_) : super(GemmaService());

  final String? answer_;

  @override
  Future<String?> answer(
    String question,
    Guide guide, {
    void Function(String soFar)? onText,
    void Function(InferenceRun run)? onRun,
  }) async {
    final text = answer_;
    if (text != null) onText?.call(text.substring(0, 5));
    return text;
  }
}

ClassificationResult answerFor(String item, String category) {
  final spec = PromptContract.binTable[category]!;
  return ClassificationResult(
    classification: WasteClassification.fromContract(
      {
        'category': category,
        'bin_color': spec.color,
        'bin_label': spec.label,
        'confidence': 'high',
      },
      itemName: item,
      source: ClassificationSource.local,
    ),
    method: 'lookup',
    responseTimeMs: 1,
  );
}

void main() {
  group('how-to questions', () {
    testWidgets('without a model the guide itself answers', (tester) async {
      final service = FakeClassificationService();
      final history = FakeHistoryService();
      await tester.pumpWidget(chatApp(service, history));

      await say(tester, 'How do I start composting?');

      expect(service.calls, isEmpty, reason: 'not an item');
      expect(history.saved, isEmpty);
      expect(find.textContaining('turn kitchen scraps into'), findsOneWidget);
      expect(find.textContaining('Take a pot'), findsOneWidget);
      expect(find.text('Guide: Start composting at home'), findsOneWidget);
    });

    testWidgets("the model's list lines become numbered steps", (tester) async {
      await tester.pumpWidget(
        chatApp(
          FakeClassificationService(),
          FakeHistoryService(),
          guideChat: ScriptedGuideChat(
            'Start with a pot.\n- Add scraps.\n- Cover with leaves.',
          ),
        ),
      );

      await say(tester, 'How do I start composting?');

      expect(find.text('Start with a pot.'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Cover with leaves.'), findsOneWidget);
    });

    testWidgets("the model's words replace the guide's, once", (tester) async {
      await tester.pumpWidget(
        chatApp(
          FakeClassificationService(),
          FakeHistoryService(),
          guideChat: ScriptedGuideChat('Cover each layer with dry leaves.'),
        ),
      );

      await say(tester, 'How do I start composting?');

      expect(find.text('Cover each layer with dry leaves.'), findsOneWidget);
      expect(find.text('Cover'), findsNothing);
      expect(find.textContaining('Take a pot'), findsNothing);
    });

    testWidgets('the guide opens from the chat', (tester) async {
      await tester.pumpWidget(
        chatApp(FakeClassificationService(), FakeHistoryService()),
      );
      await say(tester, 'why is compost smelling');
      final link = find.text('Guide: Fix compost problems');
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();

      expect(find.text('Where this comes from'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Where this comes from'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Last checked 2026-12-27'), findsOneWidget);
    });

    testWidgets('an answer to a pending question is not a how-to', (
      tester,
    ) async {
      final service = FakeClassificationService();
      await tester.pumpWidget(chatApp(service, FakeHistoryService()));
      await say(tester, 'cell');
      await say(tester, 'is it safe, an old battery');

      expect(service.calls.last, 'cell: is it safe, an old battery');
    });

    testWidgets('an item answer offers its guide', (tester) async {
      await tester.pumpWidget(
        chatApp(FakeClassificationService(), FakeHistoryService()),
      );
      await say(tester, 'AA battery');

      expect(find.text('Guide: Batteries and power banks'), findsOneWidget);
    });
  });

  testWidgets('opens with a greeting and tap-able starters', (tester) async {
    await tester.pumpWidget(
      chatApp(FakeClassificationService(), FakeHistoryService()),
    );
    await tester.pump();

    expect(find.textContaining("Hi! I'm EcoBot"), findsOneWidget);
    for (final starter in ChatScreen.starters) {
      expect(find.widgetWithText(ActionChip, starter), findsOneWidget);
    }
  });

  testWidgets('a typed item shows the reply and the bin card', (tester) async {
    final history = FakeHistoryService();
    await tester.pumpWidget(chatApp(FakeClassificationService(), history));

    await say(tester, 'used AA battery');

    expect(
      find.text('used AA battery'),
      findsNWidgets(2),
      reason: 'my bubble, and the item on the bin card',
    );
    expect(
      find.text('Careful with that one, it is hazardous.'),
      findsOneWidget,
    );
    expect(find.text('Special care (hazardous)'), findsOneWidget);
    expect(find.text('Black bin'), findsOneWidget);
    expect(history.saved, hasLength(1));
  });

  testWidgets('sending closes the keyboard, so the bin is in view', (
    tester,
  ) async {
    await tester.pumpWidget(
      chatApp(FakeClassificationService(), FakeHistoryService()),
    );
    await say(tester, 'Banana Peel');

    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('a long answer starts at its top, where the bin is', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      chatApp(FakeClassificationService(), FakeHistoryService()),
    );
    await say(tester, 'used AA battery');

    final chat = tester.getRect(find.byType(ListView));
    final reply = tester.getRect(
      find.text('Careful with that one, it is hazardous.'),
    );
    expect(reply.top, greaterThanOrEqualTo(chat.top));
    expect(reply.bottom, lessThanOrEqualTo(chat.bottom));
  });

  testWidgets('a question offers quick replies; a tap answers it', (
    tester,
  ) async {
    final service = FakeClassificationService();
    final history = FakeHistoryService();
    await tester.pumpWidget(chatApp(service, history));

    await say(tester, 'cell');
    expect(find.text('Is it a battery?'), findsOneWidget);
    expect(history.saved, isEmpty, reason: 'a question is not saved');

    await tester.tap(find.widgetWithText(ActionChip, 'AA battery'));
    await tester.pumpAndSettle();

    expect(service.calls, ['cell', 'cell: AA battery']);
    expect(find.text('Black bin'), findsOneWidget);
    expect(
      find.widgetWithText(ActionChip, 'AA battery'),
      findsNothing,
      reason: 'chips belong to the latest message only',
    );
  });

  testWidgets('a follow-up carries the last item along', (tester) async {
    final service = FakeClassificationService();
    await tester.pumpWidget(chatApp(service, FakeHistoryService()));

    await say(tester, 'old phone battery');
    await say(tester, 'and its box?');

    expect(service.earlierItems, [null, 'old phone battery']);
  });

  testWidgets('a photo shows, then EcoBot asks before answering', (
    tester,
  ) async {
    ImagePickerPlatform.instance = FakeCamera();
    final service = FakeClassificationService()..photoName = 'AA battery';
    final history = FakeHistoryService();
    await tester.pumpWidget(chatApp(service, history));

    await tester.tap(find.byTooltip('Take a photo'));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Your photo'), findsOneWidget);
    expect(find.text('Looks like AA battery. Is that right?'), findsOneWidget);
    expect(service.calls, isEmpty, reason: 'no bin before the user confirms');

    await tester.tap(find.widgetWithText(ActionChip, 'Yes'));
    await tester.pumpAndSettle();

    expect(service.calls, ['AA battery']);
    expect(find.text('Black bin'), findsOneWidget);
    expect(history.inputKinds, ['photo']);
  });

  testWidgets('send is disabled while EcoBot is thinking', (tester) async {
    final service = SlowService();
    await tester.pumpWidget(chatApp(service, FakeHistoryService()));

    await tester.enterText(find.byType(TextField), 'cell');
    await tester.tap(find.byTooltip('Get answer'));
    await tester.pump();

    expect(find.text('EcoBot is thinking…'), findsOneWidget);
    final send = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, EcoIcons.send),
    );
    expect(send.onPressed, isNull);

    service.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('EcoBot is thinking…'), findsNothing);
  });

  testWidgets('an early card shows while EcoBot writes, then the final one '
      'takes its place', (tester) async {
    final history = FakeHistoryService();
    final service = SlowService()..early = answerFor('AA battery', 'dry_waste');
    await tester.pumpWidget(chatApp(service, history));

    await tester.enterText(find.byType(TextField), 'AA battery');
    await tester.tap(find.byTooltip('Get answer'));
    await tester.pump();

    expect(find.text('Blue bin'), findsOneWidget);
    expect(find.text('EcoBot is thinking…'), findsOneWidget);
    expect(history.saved, isEmpty, reason: 'only the finished answer is kept');

    service.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Blue bin'), findsNothing);
    expect(find.text('Black bin'), findsOneWidget);
    expect(history.saved, hasLength(1));
  });

  testWidgets('a tap on the strip opens Engine', (tester) async {
    await tester.pumpWidget(
      chatApp(FakeClassificationService(), FakeHistoryService()),
    );
    await tester.tap(find.text('CHECKING'));
    await tester.pumpAndSettle();

    expect(find.byType(EngineScreen), findsOneWidget);
  });

  group('replyWithoutQuestion', () {
    test('drops the question the reply repeats', () {
      expect(
        replyWithoutQuestion(
          'Hello! I am EcoBot. What waste item would you like to classify?',
          'What waste item would you like to classify?',
        ),
        'Hello! I am EcoBot.',
      );
    });

    test('a reply that is only the question becomes empty', () {
      expect(replyWithoutQuestion('Is it a battery?', 'Is it a battery?'), '');
    });

    test('keeps a reply that does not repeat the question', () {
      expect(replyWithoutQuestion('Hmm!', 'Is it a battery?'), 'Hmm!');
      expect(replyWithoutQuestion('Hmm!', null), 'Hmm!');
    });
  });

  group('planTurn', () {
    test('after a question, the message is a reply to the same item', () {
      final asked = BotAnswer(
        result: ClassificationResult(
          classification: WasteClassification.fromContract(
            PromptContract.unknownAnswer('Is it a battery?'),
            itemName: 'cell',
            source: ClassificationSource.local,
          ),
          method: 'on_device',
          responseTimeMs: 1,
        ),
        item: 'cell',
      );
      final turn = planTurn([const UserText('cell'), asked], 'AA');
      expect(turn.item, 'cell');
      expect(turn.replies, ['AA']);
    });

    test('after an answer, the message is new and remembers the item', () {
      final answered = BotAnswer(
        result: answerFor('pizza box', 'non_recyclable'),
        item: 'pizza box',
      );
      final turn = planTurn([answered], 'and the lid?');
      expect(turn.item, 'and the lid?');
      expect(turn.replies, isEmpty);
      expect(turn.earlierItem, 'pizza box');
    });

    test('a note in between starts afresh', () {
      final answered = BotAnswer(
        result: answerFor('pizza box', 'non_recyclable'),
        item: 'pizza box',
      );
      const note = BotNote(NoteKind.failed, 'Something went wrong.');
      expect(planTurn([answered, note], 'banana').earlierItem, isNull);
    });
  });
}
