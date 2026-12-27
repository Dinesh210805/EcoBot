// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'EcoBot';

  @override
  String get tabAsk => 'Ask';

  @override
  String get tabGuides => 'Guides';

  @override
  String get tabHistory => 'History';

  @override
  String get tabNearby => 'Nearby';

  @override
  String get settings => 'Settings';

  @override
  String get scanHint => 'Item, or a question';

  @override
  String get send => 'Get answer';

  @override
  String get takePhoto => 'Take a photo';

  @override
  String get photoUnknown =>
      'Couldn\'t tell what that is. Type its name instead.';

  @override
  String get chatGreeting =>
      'Hi! I\'m EcoBot. Tell me what you\'re throwing away and I\'ll tell you which bin it goes in. You can also ask me things like \"how do I start composting?\"';

  @override
  String get smallTalkFallback =>
      'Hi! Tell me what you\'re throwing away, or ask me something like \"how do I start composting?\"';

  @override
  String get chatThinking => 'EcoBot is thinking…';

  @override
  String chatPhotoConfirm(String name) {
    return 'Looks like $name. Is that right?';
  }

  @override
  String get chatYes => 'Yes';

  @override
  String get chatNotIt => 'No, it\'s something else';

  @override
  String get chatTypeIt =>
      'No problem. Type what it is and I\'ll take it from there.';

  @override
  String get yourPhoto => 'Your photo';

  @override
  String get classifyFailed => 'Something went wrong. Please try again.';

  @override
  String get loadingFirst => 'Loading the model first…';

  @override
  String get engine => 'Engine';

  @override
  String get engineExplain =>
      'Speed, memory and settings of the offline model.';

  @override
  String get engineChecking => 'CHECKING';

  @override
  String get engineDownloading => 'DOWNLOADING';

  @override
  String get engineNoModel => 'NO MODEL';

  @override
  String get engineNoModelDetail => 'built-in list only · tap to get it';

  @override
  String get engineOff => 'OFF';

  @override
  String get engineLoading => 'LOADING';

  @override
  String get engineWarming => 'WARMING UP';

  @override
  String get engineReady => 'READY';

  @override
  String engineLoadedIn(String time) {
    return 'load $time';
  }

  @override
  String get engineFailed => 'FAILED TO LOAD';

  @override
  String get engineReading => 'READING';

  @override
  String get engineWriting => 'WRITING';

  @override
  String get engineRuns => 'Last runs';

  @override
  String get engineNoRuns => 'Ask something, or run the speed test.';

  @override
  String get engineSpeedTest => 'Run speed test';

  @override
  String get engineModelFiles => 'Model files';

  @override
  String get factLoad => 'Load time';

  @override
  String get factFirstWord => 'First word';

  @override
  String get factMemory => 'App memory';

  @override
  String get factChip => 'Runs on';

  @override
  String get factModelSize => 'Model size';

  @override
  String get factContext => 'Context';

  @override
  String runFirstWord(String time) {
    return 'first word $time';
  }

  @override
  String get runCutOff => 'stopped at the time limit';

  @override
  String runRead(String count) {
    return '$count tok read';
  }

  @override
  String runKind(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'bin': 'Bin answer',
      'guide': 'How-to answer',
      'chat': 'Small talk',
      'photo': 'Photo',
      'speedTest': 'Speed test',
      'other': 'Run',
    });
    return '$_temp0';
  }

  @override
  String get tune => 'Tune';

  @override
  String get tuneReset => 'Reset';

  @override
  String get tuneBinsNote =>
      'Bin answers always take the likeliest word, so the same item gets the same bin.';

  @override
  String get tuneAuto => 'Auto';

  @override
  String get tuneOn => 'On';

  @override
  String get tuneOff => 'Off';

  @override
  String get tuneChip => 'Chip';

  @override
  String get tuneReloads => 'Loads the model again.';

  @override
  String get tuneSpeculative => 'Speculative decoding';

  @override
  String get tuneSpeculativeNote =>
      'Guesses several words at once and checks them. Loads the model again.';

  @override
  String get tuneContext => 'Context (tokens)';

  @override
  String get tuneContextNote =>
      'Room for the question, notes and answer. More uses more memory. Loads the model again.';

  @override
  String get tuneNotes => 'Notes to read';

  @override
  String get tuneNotesNote =>
      'Facts given to the model per item. Fewer is faster, more is safer.';

  @override
  String get tuneTemperature => 'Temperature';

  @override
  String get tuneTemperatureNote =>
      'For how-to answers and small talk. 0 is the same answer every time.';

  @override
  String get tuneTopKNote => 'Picks from this many likeliest words.';

  @override
  String get tuneTopPNote =>
      'Picks from the words that make up this share of the chance.';

  @override
  String get trace => 'Trace';

  @override
  String get traceSource => 'Answered by';

  @override
  String get traceSearch => 'Search';

  @override
  String traceSearchDetail(int count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count notes',
      one: '1 note',
      zero: 'no notes',
    );
    return '$_temp0 · $time';
  }

  @override
  String get traceRead => 'Read';

  @override
  String get traceWrite => 'Write';

  @override
  String get traceGuard => 'Safety check';

  @override
  String get traceGuardPassed => 'passed';

  @override
  String get traceGuardMoved => 'moved to a safer bin';

  @override
  String get traceTotal => 'Total';

  @override
  String binName(String category) {
    String _temp0 = intl.Intl.selectLogic(category, {
      'wet_waste': 'Wet waste (kitchen)',
      'dry_waste': 'Dry waste (recyclable)',
      'hazardous': 'Special care (hazardous)',
      'e_waste': 'E-waste',
      'sanitary': 'Sanitary',
      'construction': 'Building waste',
      'non_recyclable': 'Dry waste (not recyclable)',
      'other': 'Not sure yet',
    });
    return '$_temp0';
  }

  @override
  String binColourName(String colour) {
    String _temp0 = intl.Intl.selectLogic(colour, {
      'green': 'Green bin',
      'blue': 'Blue bin',
      'red': 'Red bin',
      'black': 'Black bin',
      'grey': 'Keep separate',
      'other': 'No bin yet',
    });
    return '$_temp0';
  }

  @override
  String get binColourNote =>
      'Bin colours can differ by city. If your local body uses other colours, follow those.';

  @override
  String confidenceWords(String confidence) {
    String _temp0 = intl.Intl.selectLogic(confidence, {
      'high': 'Sure',
      'medium': 'Fairly sure',
      'other': 'Not sure',
    });
    return '$_temp0';
  }

  @override
  String sourceWords(String method) {
    String _temp0 = intl.Intl.selectLogic(method, {
      'lookup': 'built-in list',
      'lookup_keyword': 'built-in list (best guess)',
      'on_device': 'offline model',
      'on_device_rag': 'offline model',
      'cloud': 'your cloud provider',
      'correction': 'your correction',
      'other': 'EcoBot',
    });
    return '$_temp0';
  }

  @override
  String get safetyNoteTitle => 'Be careful';

  @override
  String get stepsTitle => 'How to throw it away';

  @override
  String get findDropOff => 'Find a drop-off point';

  @override
  String get wrong => 'Wrong?';

  @override
  String get safetyChanged =>
      'EcoBot\'s safety check moved this to a safer bin, because the item looks dangerous.';

  @override
  String get notesUsed => 'What EcoBot read';

  @override
  String get noNotes => 'No notes were used.';

  @override
  String get pickRightBin => 'Which bin is right?';

  @override
  String get correctionSaved => 'Saved. EcoBot will use this next time.';

  @override
  String correctionRefused(String bin) {
    return 'EcoBot kept this as $bin';
  }

  @override
  String get ok => 'OK';

  @override
  String get cancel => 'Cancel';

  @override
  String get searchHistory => 'Search history';

  @override
  String get historyEmpty => 'Nothing here yet. Items you check appear here.';

  @override
  String get clearAll => 'Clear all';

  @override
  String get clearAllConfirm => 'Delete all history? This cannot be undone.';

  @override
  String get delete => 'Delete';

  @override
  String get deleted => 'Deleted';

  @override
  String get filterAll => 'All';

  @override
  String get turnOnLocation => 'Turn on location to sort by distance';

  @override
  String get useMyLocation => 'Update my location';

  @override
  String get directions => 'Directions';

  @override
  String get call => 'Call';

  @override
  String get showMap => 'Map';

  @override
  String get showList => 'List';

  @override
  String distanceKm(String km) {
    return 'About $km km away';
  }

  @override
  String sourceLine(String source, String date) {
    return 'Source: $source, $date';
  }

  @override
  String get noFacilities =>
      'No places found. Try another town, or search in Maps.';

  @override
  String get searchPlaces => 'Search a town or area';

  @override
  String get checkBeforeYouGo =>
      'Not every place takes waste from the public. Check before you go.';

  @override
  String get searchInMaps => 'Search in Maps';

  @override
  String get searchGuides => 'Search guides';

  @override
  String get noGuides => 'No guide found. Try asking in the chat.';

  @override
  String get guideSteps => 'What to do';

  @override
  String get guideAvoid => 'What not to do';

  @override
  String get guideQuestions => 'Good to know';

  @override
  String get guideSources => 'Where this comes from';

  @override
  String guideChecked(String date) {
    return 'Last checked $date';
  }

  @override
  String guideReadMore(String title) {
    return 'Guide: $title';
  }

  @override
  String get guideFromModel => 'Written by the offline model from this guide.';

  @override
  String get checkContent => 'Check for new content';

  @override
  String get checkContentExplain =>
      'Guides, items and places, without updating the app';

  @override
  String get contentChecking => 'Checking…';

  @override
  String get contentUpdated => 'New content is ready.';

  @override
  String get contentUpToDate => 'You already have the newest content.';

  @override
  String get contentFailed =>
      'Couldn\'t get new content. Check your internet and try again.';

  @override
  String get settingsModel => 'Offline model';

  @override
  String get settingsCloud => 'Cloud provider';

  @override
  String get cloudOff => 'Off. Nothing leaves your phone.';

  @override
  String get cloudOn =>
      'On. Item names go to your provider when the offline answer is missing.';

  @override
  String get cloudExplain =>
      'Optional. With a key, EcoBot asks this provider when the offline answer is missing. Your item name is sent to it.';

  @override
  String get provider => 'Provider';

  @override
  String get apiKey => 'API key';

  @override
  String get modelName => 'Model name';

  @override
  String get save => 'Save';

  @override
  String get saved => 'Saved';

  @override
  String get diagnostics => 'Diagnostics';

  @override
  String get diagnosticsExplain => 'Run the test set on this phone';

  @override
  String get modelChecking => 'Checking…';

  @override
  String get modelNotDownloaded => 'Not downloaded';

  @override
  String modelDownloading(int percent) {
    return 'Downloading $percent%';
  }

  @override
  String get modelNeedsToken => 'Needs a Hugging Face token';

  @override
  String get modelReady => 'Ready';

  @override
  String get modelProblem => 'Problem. Tap to see.';

  @override
  String get showKey => 'Show or hide the key';

  @override
  String get baseUrl => 'Base URL';

  @override
  String get themeSection => 'Theme';

  @override
  String themeName(String theme) {
    String _temp0 = intl.Intl.selectLogic(theme, {
      'black': 'Black',
      'white': 'White',
      'other': 'Theme',
    });
    return '$_temp0';
  }

  @override
  String get about => 'About';

  @override
  String get licences => 'Licences';

  @override
  String get appVersion => 'App version';

  @override
  String get dataVersion => 'Data version';

  @override
  String get none => 'None';
}
