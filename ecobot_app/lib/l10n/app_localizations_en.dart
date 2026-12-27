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
  String get scanHint => 'e.g. old charger, or how to compost';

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
  String get more => 'More';

  @override
  String get classifyFailed => 'Something went wrong. Please try again.';

  @override
  String get modelMissingBanner =>
      'Offline model not downloaded. Answers come from the built-in list.';

  @override
  String get modelBusyBanner =>
      'The offline model is getting ready. Answers come from the built-in list until then.';

  @override
  String get getModel => 'Get it';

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
  String get why => 'Why?';

  @override
  String get wrong => 'Wrong?';

  @override
  String answeredBy(String source) {
    return 'Answered by: $source';
  }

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
  String get searchPlaces => 'Search a town, area or pincode';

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
      'poster': 'Poster',
      'pixel': 'Pixel',
      'seventies': '70s',
      'typewriter': 'Typewriter',
      'modern': 'Modern',
      'night': 'Night',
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
  String get modelId => 'Model';

  @override
  String get none => 'None';
}
