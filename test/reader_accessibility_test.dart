import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_voice_assistant.dart';
import 'package:my_flutter_app/core/services/reader_voice_commands.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_zoom_viewport.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_surah_navigation_entry.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_flutter_app/core/storage/reader_preferences.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_audio_service.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_audio_practice.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_admin_config.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_growth_models.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_settings.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_ai_models.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_chapter_summary.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_reciter.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/controllers/quran_reader_controller.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/models/reader_audio_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'reader_scan_match_test.dart' as fixtures;
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:my_flutter_app/app/reader_localization.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_page.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_spread.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/quran_reader_screen.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_app_bar.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_audio_sheet.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/mushaf_page_widget.dart';


void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<void> mount(WidgetTester tester, Widget child, ReaderLanguage language,
      {bool assistive = true}) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => ReaderLocalization.instance.setLanguage(language));
    await tester.pumpWidget(ReaderLocalizationScope(localization: ReaderLocalization.instance,
      child: MaterialApp(locale: ReaderLocalization.instance.locale,
        supportedLocales: const [Locale('en'), Locale('ur'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(
          accessibleNavigation: assistive, textScaler: const TextScaler.linear(1.6)), child: child!),
        home: child)));
    await tester.pumpAndSettle();
  }
  testWidgets('shared microphone keeps its label and tap action within its own bounds', (tester) async {
    final semantics = tester.ensureSemantics();
    final previous = ReaderVoiceCommands.navigation.value;
    ReaderVoiceCommands.navigation.value = (_) async => true;
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator,
      builder: (context, child) => ReaderVoiceAssistant(navigatorKey: navigator, child: child!),
      home: Scaffold(appBar: AppBar(actions: const [ReaderVoiceControlButton()]), body: const Text('Page content'))));
    await tester.pumpAndSettle();
    final mic = find.byKey(const ValueKey('reader-voice-toggle'));
    final node = tester.getSemantics(mic);
    expect(node.getSemanticsData().label, 'Voice control');
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(node.rect.width, lessThanOrEqualTo(64));
    expect(node.rect.height, lessThanOrEqualTo(64));
    expect(find.text('Voice control'), findsNothing);
    expect(tester.getBottomLeft(mic).dy, lessThanOrEqualTo(tester.getTopLeft(find.text('Page content')).dy));
    await tester.pumpWidget(const SizedBox.shrink());
    ReaderVoiceCommands.navigation.value = previous;
    semantics.dispose();
  });
  for (final language in [ReaderLanguage.english, ReaderLanguage.urdu, ReaderLanguage.arabic]) {
    testWidgets('locked reader exposes Unlock and Stop without hidden page actions ${language.name}', (tester) async {
      final semantics = tester.ensureSemantics();
      var unlocked = false, stopped = false;
      await mount(tester, Scaffold(body: ReaderTouchGuard(locked: true, onUnlock: () => unlocked = true,
        audioControls: Builder(builder: (context) => TextButton(onPressed: () => stopped = true, child: Text(tr(context, 'Stop')))),
        child: TextButton(onPressed: () {}, child: const Text('Hidden page action')))), language);
      final context = tester.element(find.byType(ReaderTouchGuard));
      expect(find.bySemanticsLabel('Hidden page action'), findsNothing);
      final unlock = find.widgetWithText(FilledButton, tr(context, 'Unlock reading controls'));
      expect(tester.getSemantics(unlock).getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(tester.getSize(unlock).height, greaterThanOrEqualTo(56));
      await tester.tap(find.text(tr(context, 'Stop'))); expect(stopped, isTrue);
      await tester.tap(unlock); expect(unlocked, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      semantics.dispose();
    });
    for (final size in [const Size(390, 844), const Size(844, 390)]) {
      testWidgets('fullscreen keeps actionable TalkBack controls ${language.name} $size', (tester) async {
        final semantics = tester.ensureSemantics();
        tester.view.physicalSize = size; tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
        final controller = _AccessibleReaderController();
        await mount(tester, QuranReaderScreen(controller: controller), language);
        expect(find.byType(ReaderAppBar), findsOneWidget);
        final context = tester.element(find.byType(ReaderAppBar));
        expect(tester.getSemantics(find.byTooltip(tr(context, 'Search'))).getSemanticsData().flagsCollection.isButton, isTrue);
        final next = find.byTooltip(tr(context, 'Next page'));
        final previous = find.byTooltip(tr(context, 'Previous page'));
        expect(next, findsOneWidget); expect(previous, findsOneWidget);
        final node = tester.getSemantics(next).getSemanticsData();
        expect(node.hasAction(SemanticsAction.tap), isTrue);
        final nextNode = tester.getSemantics(next);
        nextNode.owner!.performAction(nextNode.id, SemanticsAction.tap);
        await tester.pump(); expect(controller.nextCalls, 1);
        final listen = find.widgetWithText(FilledButton, tr(context, 'Listen'));
        expect(listen, findsOneWidget);
        final listenRect = tester.getRect(listen);
        for (final arrow in [previous, next]) {
          final arrowRect = tester.getRect(arrow);
          expect(arrowRect.width, greaterThanOrEqualTo(56));
          expect(arrowRect.height, greaterThanOrEqualTo(56));
          expect((arrowRect.center.dy - listenRect.center.dy).abs(), lessThanOrEqualTo(1));
          expect(arrowRect.overlaps(listenRect), isFalse);
        }
        expect(tester.getSemantics(listen).getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        final page = find.byType(MushafPageWidget).first;
        expect(tester.getBottomLeft(page).dy, lessThanOrEqualTo(tester.getTopLeft(listen).dy));
        await tester.tap(listen); await tester.pumpAndSettle();
        expect(find.byType(ReaderAudioContent), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox()); await tester.pump(); controller.dispose(); semantics.dispose();
      });
    }
    testWidgets('scans have honest localized page labels ${language.name}', (tester) async {
      final semantics = tester.ensureSemantics();
      final bytes = (await tester.runAsync(fixtures.image))!;
      await mount(tester, DefaultAssetBundle(bundle: _ScanAssets(bytes), child: const Scaffold(body: MushafPageWidget(
        page: QuranPage(number: 20, isLeftPage: false, contentType: QuranPageContentType.image,
          assetPath: 'assets/asset_packs/taj_16_line/images/20.png'),
        settings: ReaderSettings.defaults(), showPageNumbers: true))), language);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pumpAndSettle();
      final image = tester.widget<Image>(find.byType(Image).first);
      expect(image.excludeFromSemantics, isFalse);
      final context = tester.element(find.byType(MushafPageWidget));
      expect(image.semanticLabel, tr(context, 'Scanned Quran page {page}. Use Listen for recitation; scan text is not available to the screen reader.', args: {'page': '20'}));
      expect(tester.getSemantics(find.byType(Image).first).getSemanticsData().label, contains(image.semanticLabel!));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox()); semantics.dispose();
    });
  }
  testWidgets('screen reader actions work without automatic TalkBack detection', (tester) async {
    final semantics = tester.ensureSemantics();
    final controller = _AccessibleReaderController();
    await mount(tester, QuranReaderScreen(controller: controller), ReaderLanguage.english, assistive: false);
    final body = find.byWidgetPredicate((widget) => widget is Semantics && widget.properties.label == 'Quran reader');
    final widget = tester.widget<Semantics>(body);
    final next = widget.properties.customSemanticsActions!.keys.firstWhere((action) => action.label == 'Next page');
    final node = tester.getSemantics(body);
    node.owner!.performAction(node.id, SemanticsAction.customAction, CustomSemanticsAction.getIdentifier(next));
    await tester.pump(); expect(controller.nextCalls, 1);
    await tester.pumpWidget(const SizedBox()); await tester.pump(); controller.dispose(); semantics.dispose();
  });
  testWidgets('audio slider announces minutes and seconds', (tester) async {
    final semantics = tester.ensureSemantics();
    final controller = _AccessibilityController();
    controller._audio.value = const ReaderAudioState.idle().copyWith(durationMillis: 120000, positionMillis: 30000);
    await mount(tester, Scaffold(body: ReaderAudioContent(controller: controller, showHandle: false)), ReaderLanguage.english);
    final slider = tester.widget<Slider>(find.byType(Slider).first);
    expect(slider.semanticFormatterCallback!(.25), '0 minutes 30 seconds of 2 minutes 0 seconds');
    final skip = find.byIcon(Icons.forward_10_rounded); await tester.ensureVisible(skip); await tester.pump();
    expect(find.byTooltip('Forward 10 seconds'), findsOneWidget);
    final button = find.ancestor(of: skip, matching: find.byType(IconButton));
    expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
    final data = tester.getSemantics(button).getSemanticsData();
    expect(data.label, 'Forward 10 seconds');
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    await tester.pumpWidget(const SizedBox()); controller.dispose(); semantics.dispose();
  });
}

class _AccessibilityController extends ChangeNotifier implements QuranReaderController {
  @override
  int navigationPageForSurahEntry(QuranSurahNavigationEntry entry) => entry.standardStartPage;
  int restoreCalls = 0;
  int revisionSaves = 0;
  final List<ReaderSurahRevision> _surahRevisions = [];
  @override
  Map<String, int> get readingTime => {};
  @override
  List<String> get customBookmarkFolders => [];
  @override
  List<ReaderSurahRevision> get surahRevisions => List.unmodifiable(_surahRevisions);
  @override
  List<QuranSurahNavigationEntry> get surahEntries => const [
    QuranSurahNavigationEntry(id: 1, nameSimple: 'Al-Fatihah', nameComplex: 'Al-Fatihah',
      nameArabic: 'الفاتحة', translatedName: 'The Opening', standardStartPage: 1, tajScanStartPage: 1),
    QuranSurahNavigationEntry(id: 2, nameSimple: 'Al-Baqarah', nameComplex: 'Al-Baqarah',
      nameArabic: 'البقرة', translatedName: 'The Cow', standardStartPage: 2, tajScanStartPage: 2),
  ];
  @override
  Future<void> setEasyMode(bool enabled) async {
    _experience.value = _experience.value.copyWith(easyMode: enabled);
  }
  @override
  Future<void> scheduleSurahRevision(int chapterId, int intervalDays, {DateTime? now}) async {
    revisionSaves++;
    final today = now ?? DateTime.now();
    _surahRevisions.removeWhere((entry) => entry.chapterId == chapterId);
    _surahRevisions.add(ReaderSurahRevision(chapterId: chapterId, intervalDays: intervalDays,
      dueDate: DateTime(today.year, today.month, today.day + intervalDays)));
    _page.value++;
  }

  final _settings =
      ValueNotifier<ReaderSettings>(const ReaderSettings.defaults());
  final _experience = ValueNotifier<ReaderExperienceSettings>(
      const ReaderExperienceSettings.defaults());
  final _page = ValueNotifier<int>(1);
  final _loading = ValueNotifier<bool>(false);
  final _audio = ValueNotifier<ReaderAudioState>(const ReaderAudioState.idle());
  final _ai =
      ValueNotifier<ReaderAiSettings>(const ReaderAiSettings.defaults());
  final _service = _AccessibilityAudio();
  @override
  ReaderSettings get settings => _settings.value;
  @override
  ReaderExperienceSettings get experienceSettings => _experience.value;
  @override
  ValueListenable<ReaderSettings> get settingsListenable => _settings;
  @override
  ValueListenable<ReaderExperienceSettings> get experienceListenable =>
      _experience;
  @override
  ValueListenable<int> get pageListenable => _page;
  @override
  ValueListenable<int> get contentListenable => _page;
  @override
  ValueListenable<bool> get loadingListenable => _loading;
  @override
  ValueListenable<ReaderAudioState> get audioListenable => _audio;
  @override
  ValueListenable<ReaderAiSettings> get aiSettingsListenable => _ai;
  @override
  ReaderAudioState get audioState => _audio.value;
  @override
  List<MushafEdition> get availableImageEditions => [MushafEdition.lines16];
  @override
  List<ReaderAdminAnnouncement> get adminAnnouncements => [];
  @override
  List<QuranChapterSummary> get chapters => [];
  @override
  List<QuranReciter> get reciters => [];
  @override
  QuranAudioService get audioPracticeService => _service;
  @override
  ReaderPreferences get readerPreferences => ReaderPreferences();
  @override
  ReaderReadingPlan get readingPlan => const ReaderReadingPlan.defaults();
  @override
  List<ReaderHifzReviewEntry> get hifzRevisionQueue => [];
  @override
  List<ReaderHifzReviewEntry> get hifzReviewEntries => [];
  @override
  int get remainingPages => 547;
  @override
  int get totalPages => 548;
  @override
  String get pageProgressLabel => 'Page 1 / 1439';
  @override
  String get spreadProgressLabel => 'Spread 1 / 720';
  @override
  int get dailyTargetPages => 8;
  @override
  String buildCurrentPageReference() => 'Page 1';
  @override
  String get readerSyncStatusLabel => 'Local data';
  @override
  Future<void> restoreStateBackupJson(String payload) async {
    restoreCalls++;
  }

  @override
  void dispose() {
    _settings.dispose();
    _experience.dispose();
    _page.dispose();
    _loading.dispose();
    _audio.dispose();
    _ai.dispose();
    _service.practice.dispose();
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation call) {
    final name = call.memberName;
    if (const [
      #currentChapterSummary,
      #selectedAudioChapter,
      #currentAudioVerse,
      #currentRecitationVerseKey,
      #chapterForId
    ].contains(name)) { return null; }
    if (const [#chapters, #reciters].contains(name)) { return []; }
    if (const [#isPlansPacksEnabled, #isAudioEnabled].contains(name)) {
      return true;
    }
    if (const [#currentPageNumber].contains(name)) { return 1; }
    if (const [#audioResumePositionMillis, #readingStreakCount, #totalPagesRead]
        .contains(name)) { return 0; }
    if (const [#recitationFollowStatus, #adminSyncBaseUrl].contains(name)) {
      return '';
    }
    if (call.isGetter &&
        (name.toString().startsWith('Symbol("is') ||
            name.toString().startsWith('Symbol("has'))) {
      return false;
    }
    if (call.isMethod) { return Future<void>.value(); }
    return super.noSuchMethod(call);
  }
}

class _AccessibilityAudio implements QuranAudioService {
  @override
  double get playbackSpeed => 1.0;

  @override
  final practice = ReaderAudioPractice(
      positions: const Stream.empty(),
      duration: () => null,
      source: () => null,
      playing: () => false,
      pause: () async {},
      seek: (_) async {},
      play: () {},
      loop: (_) async {},
      repeatChapter: () => false);
  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);
}


class _AccessibleReaderController extends _AccessibilityController {
  int nextCalls = 0, previousCalls = 0;
  @override
  Future<void> nextPage() async { nextCalls++; }
  @override
  Future<void> previousPage() async { previousCalls++; }
  @override
  Future<void> nextSpread() async { nextCalls++; }
  @override
  Future<void> previousSpread() async { previousCalls++; }
  final _viewport = ValueNotifier<int>(0);
  final _controls = ValueNotifier<bool>(false);
  static const _testPage = QuranPage(number: 1, isLeftPage: false,
      contentType: QuranPageContentType.placeholder);
  _AccessibleReaderController() {
    _settings.value = settings.copyWith(fullscreenReading: true);
  }
  @override
  dynamic noSuchMethod(Invocation call) {
    final name = call.memberName;
    if ([#currentSpreadIndex, #currentPageViewIndex].contains(name)) return 0;
    if (name == #viewportListenable) return _viewport;
    if (name == #controlsListenable) return _controls;
    if (name == #controlsVisible) return _controls.value;
    if (name == #currentPage || name == #pageForNumber) return _testPage;
    if (name == #totalSpreads) return 2;
    if (name == #currentSpread || name == #spreadAt) { return const QuranSpread(index: 0,
      rightPage: _testPage, leftPage: QuranPage(number: 2, isLeftPage: true, contentType: QuranPageContentType.placeholder)); }
    if (name == #smartHifzHiddenLinesForPage) return <int>{};
    if (name == #smartHifzManualMaskAnchorsForPage) return <double>[];
    if ([#smartHifzEditionForPage, #smartHifzLineCountForPage].contains(name)) return null;
    if ([#smartHifzRevealedForPage, #smartHifzAppliesToPage].contains(name)) return false;
    if (name == #isMushafEditionStoredOffline) return true;
    if (name == #isBundledPackForEdition) return false;
    if (name == #showControls || name == #toggleControlsVisibility) {
      _controls.value = true;
      return null;
    }
    return super.noSuchMethod(call);
  }
  @override
  void dispose() { _viewport.dispose(); _controls.dispose(); super.dispose(); }
}


class _ScanAssets extends CachingAssetBundle {
  _ScanAssets(this.bytes);
  final Uint8List bytes;
  @override
  Future<ByteData> load(String key) => key.endsWith('/20.png')
      ? Future.value(ByteData.sublistView(bytes)) : rootBundle.load(key);
}
