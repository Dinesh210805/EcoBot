import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'EcoBot'**
  String get appTitle;

  /// No description provided for @tabAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask'**
  String get tabAsk;

  /// No description provided for @tabGuides.
  ///
  /// In en, this message translates to:
  /// **'Guides'**
  String get tabGuides;

  /// No description provided for @tabHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get tabHistory;

  /// No description provided for @tabNearby.
  ///
  /// In en, this message translates to:
  /// **'Nearby'**
  String get tabNearby;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @scanHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. old charger, or how to compost'**
  String get scanHint;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Get answer'**
  String get send;

  /// No description provided for @takePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get takePhoto;

  /// No description provided for @photoUnknown.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t tell what that is. Type its name instead.'**
  String get photoUnknown;

  /// No description provided for @chatGreeting.
  ///
  /// In en, this message translates to:
  /// **'Hi! I\'m EcoBot. Tell me what you\'re throwing away and I\'ll tell you which bin it goes in. You can also ask me things like \"how do I start composting?\"'**
  String get chatGreeting;

  /// No description provided for @chatThinking.
  ///
  /// In en, this message translates to:
  /// **'EcoBot is thinking…'**
  String get chatThinking;

  /// No description provided for @chatPhotoConfirm.
  ///
  /// In en, this message translates to:
  /// **'Looks like {name}. Is that right?'**
  String chatPhotoConfirm(String name);

  /// No description provided for @chatYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get chatYes;

  /// No description provided for @chatNotIt.
  ///
  /// In en, this message translates to:
  /// **'No, it\'s something else'**
  String get chatNotIt;

  /// No description provided for @chatTypeIt.
  ///
  /// In en, this message translates to:
  /// **'No problem. Type what it is and I\'ll take it from there.'**
  String get chatTypeIt;

  /// No description provided for @yourPhoto.
  ///
  /// In en, this message translates to:
  /// **'Your photo'**
  String get yourPhoto;

  /// No description provided for @more.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get more;

  /// No description provided for @classifyFailed.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get classifyFailed;

  /// No description provided for @modelMissingBanner.
  ///
  /// In en, this message translates to:
  /// **'Offline model not downloaded. Answers come from the built-in list.'**
  String get modelMissingBanner;

  /// No description provided for @modelBusyBanner.
  ///
  /// In en, this message translates to:
  /// **'The offline model is getting ready. Answers come from the built-in list until then.'**
  String get modelBusyBanner;

  /// No description provided for @getModel.
  ///
  /// In en, this message translates to:
  /// **'Get it'**
  String get getModel;

  /// No description provided for @binName.
  ///
  /// In en, this message translates to:
  /// **'{category, select, wet_waste{Wet waste (kitchen)} dry_waste{Dry waste (recyclable)} hazardous{Special care (hazardous)} e_waste{E-waste} sanitary{Sanitary} construction{Building waste} non_recyclable{Dry waste (not recyclable)} other{Not sure yet}}'**
  String binName(String category);

  /// No description provided for @binColourName.
  ///
  /// In en, this message translates to:
  /// **'{colour, select, green{Green bin} blue{Blue bin} red{Red bin} black{Black bin} grey{Keep separate} other{No bin yet}}'**
  String binColourName(String colour);

  /// No description provided for @binColourNote.
  ///
  /// In en, this message translates to:
  /// **'Bin colours can differ by city. If your local body uses other colours, follow those.'**
  String get binColourNote;

  /// No description provided for @confidenceWords.
  ///
  /// In en, this message translates to:
  /// **'{confidence, select, high{Sure} medium{Fairly sure} other{Not sure}}'**
  String confidenceWords(String confidence);

  /// No description provided for @sourceWords.
  ///
  /// In en, this message translates to:
  /// **'{method, select, lookup{built-in list} lookup_keyword{built-in list (best guess)} on_device{offline model} on_device_rag{offline model} cloud{your cloud provider} correction{your correction} other{EcoBot}}'**
  String sourceWords(String method);

  /// No description provided for @safetyNoteTitle.
  ///
  /// In en, this message translates to:
  /// **'Be careful'**
  String get safetyNoteTitle;

  /// No description provided for @stepsTitle.
  ///
  /// In en, this message translates to:
  /// **'How to throw it away'**
  String get stepsTitle;

  /// No description provided for @findDropOff.
  ///
  /// In en, this message translates to:
  /// **'Find a drop-off point'**
  String get findDropOff;

  /// No description provided for @why.
  ///
  /// In en, this message translates to:
  /// **'Why?'**
  String get why;

  /// No description provided for @wrong.
  ///
  /// In en, this message translates to:
  /// **'Wrong?'**
  String get wrong;

  /// No description provided for @answeredBy.
  ///
  /// In en, this message translates to:
  /// **'Answered by: {source}'**
  String answeredBy(String source);

  /// No description provided for @safetyChanged.
  ///
  /// In en, this message translates to:
  /// **'EcoBot\'s safety check moved this to a safer bin, because the item looks dangerous.'**
  String get safetyChanged;

  /// No description provided for @notesUsed.
  ///
  /// In en, this message translates to:
  /// **'What EcoBot read'**
  String get notesUsed;

  /// No description provided for @noNotes.
  ///
  /// In en, this message translates to:
  /// **'No notes were used.'**
  String get noNotes;

  /// No description provided for @pickRightBin.
  ///
  /// In en, this message translates to:
  /// **'Which bin is right?'**
  String get pickRightBin;

  /// No description provided for @correctionSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved. EcoBot will use this next time.'**
  String get correctionSaved;

  /// No description provided for @correctionRefused.
  ///
  /// In en, this message translates to:
  /// **'EcoBot kept this as {bin}'**
  String correctionRefused(String bin);

  /// No description provided for @ok.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @searchHistory.
  ///
  /// In en, this message translates to:
  /// **'Search history'**
  String get searchHistory;

  /// No description provided for @historyEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet. Items you check appear here.'**
  String get historyEmpty;

  /// No description provided for @clearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get clearAll;

  /// No description provided for @clearAllConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete all history? This cannot be undone.'**
  String get clearAllConfirm;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @deleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get deleted;

  /// No description provided for @filterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filterAll;

  /// No description provided for @turnOnLocation.
  ///
  /// In en, this message translates to:
  /// **'Turn on location to sort by distance'**
  String get turnOnLocation;

  /// No description provided for @useMyLocation.
  ///
  /// In en, this message translates to:
  /// **'Update my location'**
  String get useMyLocation;

  /// No description provided for @directions.
  ///
  /// In en, this message translates to:
  /// **'Directions'**
  String get directions;

  /// No description provided for @call.
  ///
  /// In en, this message translates to:
  /// **'Call'**
  String get call;

  /// No description provided for @showMap.
  ///
  /// In en, this message translates to:
  /// **'Map'**
  String get showMap;

  /// No description provided for @showList.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get showList;

  /// No description provided for @distanceKm.
  ///
  /// In en, this message translates to:
  /// **'About {km} km away'**
  String distanceKm(String km);

  /// No description provided for @sourceLine.
  ///
  /// In en, this message translates to:
  /// **'Source: {source}, {date}'**
  String sourceLine(String source, String date);

  /// No description provided for @noFacilities.
  ///
  /// In en, this message translates to:
  /// **'No places found. Try another town, or search in Maps.'**
  String get noFacilities;

  /// No description provided for @searchPlaces.
  ///
  /// In en, this message translates to:
  /// **'Search a town, area or pincode'**
  String get searchPlaces;

  /// No description provided for @checkBeforeYouGo.
  ///
  /// In en, this message translates to:
  /// **'Not every place takes waste from the public. Check before you go.'**
  String get checkBeforeYouGo;

  /// No description provided for @searchInMaps.
  ///
  /// In en, this message translates to:
  /// **'Search in Maps'**
  String get searchInMaps;

  /// No description provided for @searchGuides.
  ///
  /// In en, this message translates to:
  /// **'Search guides'**
  String get searchGuides;

  /// No description provided for @noGuides.
  ///
  /// In en, this message translates to:
  /// **'No guide found. Try asking in the chat.'**
  String get noGuides;

  /// No description provided for @guideSteps.
  ///
  /// In en, this message translates to:
  /// **'What to do'**
  String get guideSteps;

  /// No description provided for @guideAvoid.
  ///
  /// In en, this message translates to:
  /// **'What not to do'**
  String get guideAvoid;

  /// No description provided for @guideQuestions.
  ///
  /// In en, this message translates to:
  /// **'Good to know'**
  String get guideQuestions;

  /// No description provided for @guideSources.
  ///
  /// In en, this message translates to:
  /// **'Where this comes from'**
  String get guideSources;

  /// No description provided for @guideChecked.
  ///
  /// In en, this message translates to:
  /// **'Last checked {date}'**
  String guideChecked(String date);

  /// No description provided for @guideReadMore.
  ///
  /// In en, this message translates to:
  /// **'Guide: {title}'**
  String guideReadMore(String title);

  /// No description provided for @guideFromModel.
  ///
  /// In en, this message translates to:
  /// **'Written by the offline model from this guide.'**
  String get guideFromModel;

  /// No description provided for @checkContent.
  ///
  /// In en, this message translates to:
  /// **'Check for new content'**
  String get checkContent;

  /// No description provided for @checkContentExplain.
  ///
  /// In en, this message translates to:
  /// **'Guides, items and places, without updating the app'**
  String get checkContentExplain;

  /// No description provided for @contentChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get contentChecking;

  /// No description provided for @contentUpdated.
  ///
  /// In en, this message translates to:
  /// **'New content is ready.'**
  String get contentUpdated;

  /// No description provided for @contentUpToDate.
  ///
  /// In en, this message translates to:
  /// **'You already have the newest content.'**
  String get contentUpToDate;

  /// No description provided for @contentFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t get new content. Check your internet and try again.'**
  String get contentFailed;

  /// No description provided for @settingsModel.
  ///
  /// In en, this message translates to:
  /// **'Offline model'**
  String get settingsModel;

  /// No description provided for @settingsCloud.
  ///
  /// In en, this message translates to:
  /// **'Cloud provider'**
  String get settingsCloud;

  /// No description provided for @cloudOff.
  ///
  /// In en, this message translates to:
  /// **'Off. Nothing leaves your phone.'**
  String get cloudOff;

  /// No description provided for @cloudExplain.
  ///
  /// In en, this message translates to:
  /// **'Optional. With a key, EcoBot asks this provider when the offline answer is missing. Your item name is sent to it.'**
  String get cloudExplain;

  /// No description provided for @provider.
  ///
  /// In en, this message translates to:
  /// **'Provider'**
  String get provider;

  /// No description provided for @apiKey.
  ///
  /// In en, this message translates to:
  /// **'API key'**
  String get apiKey;

  /// No description provided for @modelName.
  ///
  /// In en, this message translates to:
  /// **'Model name'**
  String get modelName;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @saved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get saved;

  /// No description provided for @diagnostics.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get diagnostics;

  /// No description provided for @diagnosticsExplain.
  ///
  /// In en, this message translates to:
  /// **'Run the test set on this phone'**
  String get diagnosticsExplain;

  /// No description provided for @modelChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get modelChecking;

  /// No description provided for @modelNotDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Not downloaded'**
  String get modelNotDownloaded;

  /// No description provided for @modelDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading {percent}%'**
  String modelDownloading(int percent);

  /// No description provided for @modelNeedsToken.
  ///
  /// In en, this message translates to:
  /// **'Needs a Hugging Face token'**
  String get modelNeedsToken;

  /// No description provided for @modelReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get modelReady;

  /// No description provided for @modelProblem.
  ///
  /// In en, this message translates to:
  /// **'Problem. Tap to see.'**
  String get modelProblem;

  /// No description provided for @showKey.
  ///
  /// In en, this message translates to:
  /// **'Show or hide the key'**
  String get showKey;

  /// No description provided for @baseUrl.
  ///
  /// In en, this message translates to:
  /// **'Base URL'**
  String get baseUrl;

  /// No description provided for @themeSection.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get themeSection;

  /// No description provided for @themeName.
  ///
  /// In en, this message translates to:
  /// **'{theme, select, poster{Poster} pixel{Pixel} seventies{70s} typewriter{Typewriter} modern{Modern} night{Night} other{Theme}}'**
  String themeName(String theme);

  /// No description provided for @about.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// No description provided for @licences.
  ///
  /// In en, this message translates to:
  /// **'Licences'**
  String get licences;

  /// No description provided for @appVersion.
  ///
  /// In en, this message translates to:
  /// **'App version'**
  String get appVersion;

  /// No description provided for @dataVersion.
  ///
  /// In en, this message translates to:
  /// **'Data version'**
  String get dataVersion;

  /// No description provided for @modelId.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get modelId;

  /// No description provided for @none.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get none;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
