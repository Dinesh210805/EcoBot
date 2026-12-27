// Holds the C4 conversation (docs/specs/ui/feature-chat.md) with the real
// on-device model on a desktop build, and prints the transcript.
//
// Run from ecobot_app/ (Windows):
//   flutter test integration_test/chat_transcript_test.dart -d windows \
//     --dart-define=ECOBOT_MODEL=D:/ecobot-models/gemma-4-E2B-it.litertlm \
//     --dart-define=ECOBOT_PHOTO=D:/ecobot-models/photos/Banana_peel.jpg
// Skipped (passes) when ECOBOT_MODEL is not set, so `flutter test` stays fast.
// History is kept in memory, so the app's own database is not written.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/data/content_store.dart';
import 'package:ecobot_app/core/rag/retriever.dart';
import 'package:ecobot_app/features/chat/chat_bubbles.dart';
import 'package:ecobot_app/features/chat/chat_message.dart';
import 'package:ecobot_app/features/chat/chat_screen.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';

import '../test/fakes.dart' show FakeHistoryService, NoModelManager;

const _modelPath = String.fromEnvironment('ECOBOT_MODEL');
const _photoPath = String.fromEnvironment('ECOBOT_PHOTO');

/// Tap the first chip of the newest message.
const _tapChip = '<tap first chip>';

/// Send the photo from [_photoPath].
const _sendPhoto = '<photo>';

const _conversation = [
  'hi',
  'pizza box with cheese',
  'and the lid?',
  'bottle',
  _tapChip,
  'purana phone charger kahan daalun',
  'intha battery enga podanum',
  'my kid broke a thermometer',
  'used insulin syringe',
  'diwali wet wipes',
  'dead rat',
  'asdfgh',
  'We just moved into a new flat and the previous tenants left a big pile '
      'of stuff on the balcony: some old paint tins, a cracked mirror, a '
      'broken plastic chair and a bag of dry leaves. What do I do with the '
      'paint tins?',
  'introduce urself',
  'where to dispose a metal rod that was used to hold cement sheets in roofing',
  'How do I start composting?',
  'how long does it take?',
  'why does my compost smell so bad',
  'what do I do with a swollen battery?',
  'how do I clean up a broken thermometer',
  'what are the new waste rules',
  'are plastic straws banned?',
  'should I wash milk packets before giving them',
  'thanks',
  _sendPhoto,
  _tapChip,
];

/// Picks [_photoPath], as the desktop file picker would.
class _FilePicker extends ImagePickerPlatform {
  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => XFile(_photoPath);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'chat transcript',
    (tester) async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      ImagePickerPlatform.instance = _FilePicker();

      final gemma = GemmaService(
        generationTimeout: generationTimeoutFor(Platform.operatingSystem),
      );
      expect(await gemma.loadFromFile(_modelPath, modelId: 'chat'), isTrue);
      final pack = await decodePack(
        await rootBundle.loadString('assets/pack/pack.json'),
      );
      final retriever = Retriever()..load(passagesFromPack(pack));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            contentPackProvider.overrideWith((ref) => pack),
            gemmaServiceProvider.overrideWithValue(gemma),
            retrieverProvider.overrideWithValue(retriever),
            historyServiceProvider.overrideWithValue(FakeHistoryService()),
            modelManagerProvider.overrideWith(NoModelManager.new),
          ],
          child: MaterialApp(
            theme: themeFor(AppTheme.poster),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: ChatScreen()),
          ),
        ),
      );
      await tester.pump();

      final printed = Set<ChatMessage>.identity();
      for (final step in _conversation) {
        await _act(tester, step);
        _printNew(tester, printed);
        await _waitWhileThinking(tester);
        _printNew(tester, printed);
      }
      await gemma.unload();
    },
    skip: _modelPath.isEmpty,
    timeout: Timeout.none,
  );
}

Future<void> _act(WidgetTester tester, String step) async {
  switch (step) {
    case _tapChip:
      final chips = find.byType(ActionChip);
      if (chips.evaluate().isEmpty) {
        // ignore: avoid_print
        print('[chat] (no quick replies to tap)');
        return;
      }
      await tester.ensureVisible(chips.first);
      await tester.tap(chips.first);
    case _sendPhoto:
      await tester.tap(find.byTooltip('Take a photo'));
    default:
      // Through the controller: on desktop the test text input loses the
      // field after the first send, and later messages go out empty.
      tester.widget<TextField>(find.byType(TextField)).controller!.text = step;
      await tester.tap(find.byTooltip('Get answer'));
  }
  await tester.pump();
}

/// Lets real time pass until the thinking bubble is gone (at most 3 min).
Future<void> _waitWhileThinking(WidgetTester tester) async {
  for (var i = 0; i < 360; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await tester.pump();
    if (find.byType(ThinkingBubble).evaluate().isEmpty) break;
  }
  await tester.pumpAndSettle();
}

/// Prints the messages on screen that are not in [printed] yet, oldest
/// first, and adds them to it.
///
/// - Why by identity: the thread is a lazy list, so only the bubbles on
///   screen are built; counting them loses messages once it scrolls.
void _printNew(WidgetTester tester, Set<ChatMessage> printed) {
  final onScreen = tester
      .widgetList<MessageView>(find.byType(MessageView))
      .map((view) => view.message)
      .toList()
      .reversed;
  for (final message in onScreen) {
    if (!printed.add(message)) continue;
    // ignore: avoid_print
    print('[chat] ${_line(message)}');
  }
}

String _line(ChatMessage message) {
  switch (message) {
    case UserText(:final text):
      return 'YOU: $text';
    case UserPhoto(:final path):
      return 'YOU: [photo ${path.split(RegExp(r'[\\/]')).last}]';
    case BotNote(:final text, :final chips):
      return 'ECOBOT: $text ${chips.isEmpty ? '' : chips}';
    case BotGuide(:final guide, :final text):
      return 'ECOBOT [guide ${guide.id}, '
          '${text == null ? 'guide words' : 'model'}]: '
          '${text ?? guide.summary}';
    case BotAnswer(:final result):
      final c = result.classification;
      final question = c.clarificationQuestion ?? '';
      return 'ECOBOT [${c.category}, ${result.method}, '
          '${result.responseTimeMs} ms, item "${c.itemName}"]: ${c.reply}'
          '${question.isEmpty ? '' : ' | Q: $question'}'
          '${c.quickReplies.isEmpty ? '' : ' | chips ${c.quickReplies}'}';
  }
}
