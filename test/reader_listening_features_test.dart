import 'package:my_flutter_app/features/quran_reader/data/services/quran_juz_audio.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_juz_navigation_entry.dart';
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
import 'package:my_flutter_app/features/quran_reader/presentation/screens/quran_home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_flutter_app/core/services/reader_voice_commands.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:my_flutter_app/app/reader_localization.dart';
import 'package:my_flutter_app/core/services/reader_spoken_guide.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_listening_store.dart';
import 'package:my_flutter_app/features/quran_reader/data/repositories/quran_reader_repository.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_reader_sync_service.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/reader_listening_tools_screen.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_audio_sheet.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_searchable_dropdown.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_audio_practice_panel.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
  test(
      'audio bookmarks preserve exact time, Qari and profile without losing concurrent writes',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final first =
        ReaderListeningStore(profileId: 'default', preferences: prefs);
    final other =
        ReaderListeningStore(profileId: 'default', preferences: prefs);
    await Future.wait([
      first.addBookmark(
          name: 'Morning', chapterId: 1, reciterId: 7, positionMillis: 12345),
      other.addBookmark(
          name: 'Evening', chapterId: 36, reciterId: 7, positionMillis: 98765)
    ]);
    await first.setAudioFirst(true);
    await first.markGuideSeen();
    await other.load();
    expect(other.bookmarks.map((m) => m.positionMillis), [12345, 98765]);
    expect(other.audioFirst, isTrue);
    expect(other.guideSeen, isTrue);
    final id = 'p_${'a' * 24}';
    final separate = ReaderListeningStore(
        profileId: id, preferences: prefs, activeProfileId: () => id);
    await separate.load();
    expect(separate.bookmarks, isEmpty);
    expect(separate.audioFirst, isNull);
    await other.removeBookmark(other.bookmarks.first.id);
    await first.load();
    expect(first.bookmarks.single.name, 'Evening');
    first.dispose();
    other.dispose();
    separate.dispose();
  });
  test('invalid bookmarks and profile changes cannot overwrite saved data',
      () async {
    final prefs = await SharedPreferences.getInstance();
    var active = 'default';
    final store = ReaderListeningStore(
        profileId: 'default',
        preferences: prefs,
        activeProfileId: () => active);
    await store.addBookmark(
        name: 'Valid', chapterId: 1, reciterId: 7, positionMillis: 3000);
    await expectLater(
        store.addBookmark(
            name: '', chapterId: 1, reciterId: 7, positionMillis: 0),
        throwsFormatException);
    await expectLater(
        store.addBookmark(
            name: 'Invalid', chapterId: 115, reciterId: 7, positionMillis: 0),
        throwsFormatException);
    await expectLater(
        store.addBookmark(
            name: 'Invalid', chapterId: 1, reciterId: 0, positionMillis: -1),
        throwsFormatException);
    active = 'p_${'b' * 24}';
    await expectLater(store.setAudioFirst(true), throwsStateError);
    await store.load();
    expect(store.bookmarks.single.name, 'Valid');
    expect(store.audioFirst, isNull);
    await prefs.setString(store.storageKey, '{broken');
    await expectLater(store.load(), throwsFormatException);
    expect(prefs.getString(store.storageKey), '{broken');
    store.dispose();
  });
  test('guide ownership cancels stale speech and background playback',
      () async {
    final pending = Completer<void>();
    var firstCalls = 0, stops = 0;
    final first = ReaderSpokenGuide(speakPlatform: (_, __) {
      firstCalls++;
      return pending.future;
    }, stopPlatform: () async {
      stops++;
      if (!pending.isCompleted) pending.complete();
    });
    final second = ReaderSpokenGuide(
        speakPlatform: (_, __) async {}, stopPlatform: () async {});
    expect(firstCalls, 0);
    final old = first.speak('Guide', 'en-US');
    await Future<void>.delayed(Duration.zero);
    expect(first.active, isTrue);
    expect(await second.speak('رہنمائی', 'ur-PK'), isTrue);
    expect(await old, isFalse);
    expect(stops, 1);
    expect(first.active, isFalse);
    final waiting = Completer<void>();
    final background = ReaderSpokenGuide(
        speakPlatform: (_, __) => waiting.future,
        stopPlatform: () async {
          if (!waiting.isCompleted) waiting.complete();
        });
    final running = background.speak('دليل', 'ar-SA');
    await Future<void>.delayed(Duration.zero);
    background.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(await running, isFalse);
    await expectLater(first.speak('Guide', 'xx'), throwsFormatException);
    first.dispose();
    second.dispose();
    background.dispose();
  });
  test(
      'timestamp playback supplies the original position before playback starts and Stop cancels pending resume',
      () async {
    final audio = _TestAudio();
    final controller = _RealBookmarkController(audio);
    await controller.playAudioBookmark(
        chapterId: 1, reciterId: 7, positionMillis: 12345);
    expect(audio.initialPosition, const Duration(milliseconds: 12345));
    expect(audio.plays, 1);
    await expectLater(
        controller.playAudioBookmark(
            chapterId: 999, reciterId: 7, positionMillis: 1),
        throwsFormatException);
    final gate = Completer<void>();
    audio.pauseGate = gate;
    final resume = controller.playAudioBookmark(
        chapterId: 1, reciterId: 7, positionMillis: 20000);
    await Future<void>.delayed(Duration.zero);
    final stopped = controller.stopAudio();
    gate.complete();
    await resume;
    await stopped;
    expect(audio.plays, 1);
    controller.dispose();
    await Future<void>.delayed(Duration.zero);
  });
  test('only the latest overlapping guide request starts speech', () async {
    var oldCalls = 0, newCalls = 0;
    final first = ReaderSpokenGuide(
        speakPlatform: (_, __) async {
          oldCalls++;
        },
        stopPlatform: () async {});
    final second = ReaderSpokenGuide(
        speakPlatform: (_, __) async {
          newCalls++;
        },
        stopPlatform: () async {});
    final old = first.speak('Old guide', 'en-US');
    final current = second.speak('New guide', 'en-US');
    expect(await old, isFalse);
    expect(await current, isTrue);
    expect(oldCalls, 0);
    expect(newCalls, 1);
    first.dispose();
    second.dispose();
  });
  test('a failed guide releases device speech and does not stay active',
      () async {
    var stops = 0;
    final guide = ReaderSpokenGuide(speakPlatform: (_, __) async {
      throw StateError('Voice missing');
    }, stopPlatform: () async {
      stops++;
    });
    await expectLater(guide.speak('Guide', 'en-US'), throwsStateError);
    expect(guide.active, isFalse);
    expect(stops, 1);
    guide.dispose();
  });
  Future<void> mount(
      WidgetTester tester, Widget child, ReaderLanguage language) async {
    await tester
        .runAsync(() => ReaderLocalization.instance.setLanguage(language));
    await tester.pumpWidget(ReaderLocalizationScope(
        localization: ReaderLocalization.instance,
        child: MaterialApp(
            locale: ReaderLocalization.instance.locale,
            supportedLocales: const [Locale('en'), Locale('ur'), Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!),
            home: child)));
    await tester.pumpAndSettle();
  }

  for (final language in [
    ReaderLanguage.english,
    ReaderLanguage.urdu,
    ReaderLanguage.arabic
  ]) {
    testWidgets('guide is opt-in and listening tools fit ${language.name}',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var spoken = 0;
      String? locale;
      final guide = ReaderSpokenGuide(
          speakPlatform: (_, code) async {
            spoken++;
            locale = code;
          },
          stopPlatform: () async {});
      final controller = _ToolsController();
      await mount(
          tester,
          ReaderListeningToolsScreen(controller: controller, guide: guide),
          language);
      expect(spoken, 0);
      final context = tester.element(find.byType(ReaderListeningToolsScreen));
      final listen = find.text(tr(context, 'Listen to guide'));
      await tester.scrollUntilVisible(listen, 200,
          scrollable: find
              .descendant(
                  of: find.byType(ListView), matching: find.byType(Scrollable))
              .first);
      await tester.tap(listen);
      await tester.pumpAndSettle();
      expect(spoken, 1);
      expect(
          locale,
          switch (language) {
            ReaderLanguage.urdu => 'ur-PK',
            ReaderLanguage.arabic => 'ar-SA',
            _ => 'en-US'
          });
      for (final tab in ['Audio bookmarks', 'Offline', 'Checks']) {
        final target = find.widgetWithText(Tab, tr(context, tab));
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      expect(
          find.text(tr(context,
              'These checks need your confirmation; they do not certify your screen reader or microphone automatically.')),
          findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      guide.dispose();
      controller.dispose();
    });
  }
  for (final language in ReaderLanguage.values.where((v)=>v==ReaderLanguage.english || v==ReaderLanguage.urdu || v==ReaderLanguage.arabic)) {
    testWidgets('Sipara selector is searchable and fits ${language.name}', (tester) async {
      tester.view.physicalSize=const Size(360,800); tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
      final controller=_ToolsController();
      await mount(tester,Scaffold(body:ReaderAudioContent(controller:controller,showHandle:false)),language);
      final context=tester.element(find.byType(ReaderAudioContent));
      await tester.tap(find.text(tr(context,'Sipara / Juz')).first); await tester.pumpAndSettle();
      final selector=find.byType(ReaderSearchableDropdown<int>).first;
      await tester.ensureVisible(selector); await tester.tap(selector); await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField),'Sipara30'); await tester.pump();
      final options=find.descendant(of:find.byType(Dialog),matching:find.byType(ListTile));
      expect(options,findsOneWidget);
      await tester.tap(options); await tester.pumpAndSettle();
      final play=find.byTooltip(tr(context,'Play'));
      await tester.ensureVisible(play); await tester.tap(play); await tester.pump();
      expect(controller.playedJuz,30); expect(controller.plays,0);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());controller.dispose();
    });
  }
  testWidgets('Sipara bookmarks preserve original recording offset', (tester) async {
    final controller=_ToolsController();
    QuranJuzPlayback.set(controller.testAudio,const QuranJuzPlayback(juz:2,chapterId:1,originalOffset:Duration(seconds:142)));
    await mount(tester,ReaderListeningToolsScreen(controller:controller,initialTab:1),ReaderLanguage.english);
    await tester.tap(find.text('Save audio bookmark')); await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'Juz bookmark');
    await tester.tap(find.widgetWithText(FilledButton,'Save')); await tester.pumpAndSettle();
    final store=ReaderListeningStore(profileId:'default');await store.load();
    addTearDown(store.dispose);
    expect(store.bookmarks.single.positionMillis,169000);
    await tester.pumpWidget(const SizedBox());controller.dispose();
  });
  testWidgets(
      'named audio bookmark resumes the frozen Surah Qari and timestamp',
      (tester) async {
    final controller = _ToolsController();
    await mount(
        tester,
        ReaderListeningToolsScreen(controller: controller, initialTab: 1),
        ReaderLanguage.english);
    await tester.tap(find.text('Save audio bookmark'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Morning recitation');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Morning recitation'), findsOneWidget);
    final resume = find.text('Resume listening');
    await tester.scrollUntilVisible(resume, 150,
        scrollable: find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first);
    await tester.tap(resume);
    await tester.pumpAndSettle();
    expect(controller.resumed, (1, 7, 27000));
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
  testWidgets('offline check counts available files rather than metadata alone',
      (tester) async {
    final controller = _ToolsController();
    await mount(
        tester,
        ReaderListeningToolsScreen(controller: controller, initialTab: 2),
        ReaderLanguage.english);
    final check = find.text('Check saved audio');
    await tester.ensureVisible(check);
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(find.text('Saved audio files: 1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
  test('a failed microphone start never executes early speech', () async {
    final commands = <ReaderVoiceCommand>[];
    final voice = ReaderVoiceCommands(startPlatform: (_, result, __) async {
      result('next page');
      throw StateError('Start failed');
    }, stopPlatform: () async {});
    await voice.start('en-US', commands.add);
    expect(commands, isEmpty);
    expect(voice.listening, isFalse);
    voice.dispose();
  });

  test('previous Qari survives reopening preferences with translation selected', () async {
    final prefs = ReaderPreferences();
    await prefs.savePreviousQariId(7);
    await prefs.savePreferredReciterId(QuranAudioService.kanzulIman.id);
    expect(await ReaderPreferences().loadPreviousQariId(), 7);
    expect(await ReaderPreferences().loadPreferredReciterId(), QuranAudioService.kanzulIman.id);
  });

  testWidgets('microphone diagnostic recognises a command without navigating',
      (tester) async {
    final controller = _ToolsController();
    var navigated = 0;
    ReaderVoiceCommands.navigation.value = (_) async {
      navigated++;
      return true;
    };
    final voice = ReaderVoiceCommands(
        startPlatform: (_, result, __) async {
          result('next page');
        },
        stopPlatform: () async {});
    await mount(
        tester,
        ReaderListeningToolsScreen(
            controller: controller, initialTab: 3, voice: voice),
        ReaderLanguage.english);
    final check = find.text('Test microphone');
    await tester.scrollUntilVisible(check, 150,
        scrollable: find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first);
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(find.text('Supported command heard. No navigation was performed.'),
        findsOneWidget);
    expect(navigated, 0);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    voice.dispose();
    ReaderVoiceCommands.navigation.value = null;
  });
  testWidgets('recitation startup stops an active guide', (tester) async {
    final controller = _ToolsController();
    await mount(tester, QuranHomeScreen(controller: controller),
        ReaderLanguage.english);
    final pending = Completer<void>();
    final guide = ReaderSpokenGuide(
        speakPlatform: (_, __) => pending.future,
        stopPlatform: () async {
          if (!pending.isCompleted) pending.complete();
        });
    final speaking = guide.speak('Guide', 'en-US');
    await tester.pump();
    expect(guide.active, isTrue);
    controller._audio.value = controller._audio.value.copyWith(isLoading: true);
    await tester.pump();
    expect(await speaking, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    guide.dispose();
    controller.dispose();
  });
  testWidgets('audio-first Home is opt-in and keeps reading available',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'reader.listening.v1': jsonEncode({
        'version': 1,
        'audioFirst': true,
        'guideSeen': false,
        'bookmarks': []
      })
    });
    final controller = _ToolsController();
    await mount(tester, QuranHomeScreen(controller: controller),
        ReaderLanguage.english);
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pumpAndSettle();
    expect(find.text('Listening home'), findsOneWidget);
    expect(find.text('Resume listening'), findsOneWidget);
    expect(find.text('Continue reading'), findsOneWidget);
    expect(controller.plays, 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    controller.dispose();
  });
  for (final language in [ReaderLanguage.english, ReaderLanguage.urdu, ReaderLanguage.arabic]) {
    testWidgets('audio icons, slider and time order agree in ${language.name}', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = _ToolsController();
      await mount(tester, Scaffold(body: ReaderAudioContent(controller: controller, showHandle: false)), language);
      final back = find.byIcon(Icons.replay_10_rounded);
      final forward = find.byIcon(Icons.forward_10_rounded);
      await tester.ensureVisible(back);
      await tester.pumpAndSettle();
      final slider = find.byType(Slider).first;
      expect(tester.getCenter(back).dx, lessThan(tester.getCenter(forward).dx));
      for (final icon in [back, forward, find.byIcon(Icons.bookmarks_outlined), find.byIcon(Icons.stop_rounded)]) {
        final hit = find.ancestor(of: icon, matching: find.byWidgetPredicate((widget) => widget is IconButton)).first;
        expect(tester.getSize(hit).shortestSide, greaterThanOrEqualTo(48));
      }
      if (language != ReaderLanguage.english) {
        for (final label in ['Back 10 seconds', 'Forward 10 seconds', 'Audio bookmarks',
            'Lock reading controls', 'Unlock reading controls', 'Audio position',
            'Sipara / Juz', 'Choose offline audio']) {
          expect(ReaderLocalization.instance.translate(label), isNot(label), reason: label);
        }
      }
      expect(Directionality.of(tester.element(slider)), TextDirection.ltr);
      controller._audio.value = controller._audio.value.copyWith(isBuffering: true);
      await tester.pump();
      expect(tester.widget<Slider>(slider).onChanged, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    });
  }

  testWidgets(
      '10 second controls clamp to real duration without starting playback',
      (tester) async {
    final controller = _ToolsController();
    controller._audio.value =
        controller._audio.value.copyWith(positionMillis: 5000);
    await mount(
        tester,
        Scaffold(
            body:
                ReaderAudioContent(controller: controller, showHandle: false)),
        ReaderLanguage.english);
    final back = find.byTooltip('Back 10 seconds');
    await tester.ensureVisible(back);
    await tester.tap(back);
    await tester.pump();
    expect(controller.seekPosition, 0);
    controller._audio.value =
        controller._audio.value.copyWith(positionMillis: 59000);
    await tester.pump();
    final forward = find.byTooltip('Forward 10 seconds');
    await tester.ensureVisible(forward);
    await tester.tap(forward);
    await tester.pump();
    expect(controller.seekPosition, 1);
    expect(controller.plays, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
  testWidgets(
      'one-tap Ayah repeat requires verified range and retains the selected gap',
      (tester) async {
    final controller = _ToolsController();
    await mount(
        tester,
        Scaffold(
            body: SingleChildScrollView(
                child: ReaderAudioPracticePanel(
                    service: controller.audioPracticeService,
                    audio: controller.audioState,
                    verseKey: '1:1'))),
        ReaderLanguage.english);
    final repeat = find.text('Repeat current Ayah');
    await tester.ensureVisible(repeat);
    await tester.tap(repeat);
    await tester.pumpAndSettle();
    expect(controller.testAudio.practice.active, isTrue);
    expect(controller.testAudio.practice.start, const Duration(seconds: 10));
    expect(controller.testAudio.practice.end, const Duration(seconds: 20));
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}

const _chapter = QuranChapterSummary(
    id: 1,
    nameSimple: 'Al-Fatihah',
    nameArabic: 'الفاتحة',
    translatedName: 'The Opening',
    revelationPlace: 'makkah',
    versesCount: 7,
    pages: [1]);
const _reciter = QuranReciter(id: 7, name: 'Test reciter', style: null);

class _ToolsController extends _ListeningFixture {
  final testAudio = _TestAudio();
  double? seekPosition;
  int plays = 0;
  int? playedJuz;
  @override List<QuranJuzNavigationEntry> get juzEntries => [];
  @override Future<void> stopAudio() async {}
  @override Future<void> playSelectedJuz(int juz) async { playedJuz=juz; }
  (int, int, int)? resumed;
  @override
  Future<void> playAudioBookmark(
      {required int chapterId,
      required int reciterId,
      required int positionMillis}) async {
    resumed = (chapterId, reciterId, positionMillis);
  }

  _ToolsController() {
    _audio.value = const ReaderAudioState.idle().copyWith(
        currentChapterId: 1,
        selectedReciter: _reciter,
        durationMillis: 60000,
        positionMillis: 27000);
  }
  @override
  QuranAudioService get audioPracticeService => testAudio;
  @override
  List<QuranChapterSummary> get chapters => [_chapter];
  @override
  List<QuranReciter> get reciters => [_reciter];
  @override
  QuranChapterSummary? chapterForId(int? id) => id == 1 ? _chapter : null;
  @override
  QuranChapterSummary? get selectedAudioChapter => _chapter;
  @override
  Future<void> seekAudio(double value) async {
    seekPosition = value;
  }

  @override
  Future<void> playSelectedSurah({bool forceReload = false}) async {
    plays++;
  }

  @override
  bool get isSelectedAudioDownloaded => false;
  @override
  void dispose() {
    testAudio.dispose();
    super.dispose();
  }
}

class _TestAudio implements QuranAudioService {
  @override
  int? loadedChapterId = 1;
  @override
  int? loadedReciterId = 7;
  @override
  bool get isPlaying => false;
  @override
  double get playbackSpeed => 1;
  Duration? initialPosition;
  int plays = 0;
  Completer<void>? pauseGate;
  @override
  late final practice = ReaderAudioPractice(
      positions: const Stream.empty(),
      duration: () => const Duration(minutes: 1),
      source: () => '7:1',
      playing: () => false,
      pause: () async {},
      seek: (_) async {},
      play: () {},
      loop: (_) async {},
      repeatChapter: () => false);
  @override
  ({Duration start, Duration end})? practiceRangeForAyah(String key) =>
      key == '1:1'
          ? (
              start: const Duration(seconds: 10),
              end: const Duration(seconds: 20)
            )
          : null;
  @override
  Future<void> pause() async {
    await pauseGate?.future;
  }

  @override
  Future<void> resetPlayback() async {
    loadedChapterId = null;
    loadedReciterId = null;
  }

  @override
  void cancelPendingLoad() {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> playChapter(
      {required int reciterId,
      required int chapterId,
      required String chapterName,
      required String reciterName,
      Duration? initialPosition}) async {
    plays++;
    this.initialPosition = initialPosition;
    loadedChapterId = chapterId;
    loadedReciterId = reciterId;
  }

  @override
  Future<Set<String>> downloadedChapterKeys() async => {'7-1', '7-36'};
  @override
  Future<bool> isChapterDownloaded(
          {required int reciterId, required int chapterId}) async =>
      chapterId == 1;
  @override
  void dispose() {
    practice.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RealBookmarkController extends QuranReaderController {
  _RealBookmarkController(_TestAudio audio)
      : super(
            repository: _Repo(),
            audioService: audio,
            readerSyncService: _Sync(),
            preferences: ReaderPreferences());
  @override
  List<QuranChapterSummary> get chapters => [_chapter];
  @override
  List<QuranReciter> get reciters => [_reciter];
  @override
  QuranChapterSummary? chapterForId(int? id) => id == 1 ? _chapter : null;
}

class _Repo implements QuranReaderRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName.toString().startsWith('Symbol("save')) {
      return Future<void>.value();
    }
    if (invocation.memberName == #dispose) return null;
    return super.noSuchMethod(invocation);
  }
}

class _Sync implements QuranReaderSyncService {
  @override
  void cancelPending() {}
  @override
  void dispose() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ListeningFixture extends ChangeNotifier
    implements QuranReaderController {
  @override
  int navigationPageForSurahEntry(QuranSurahNavigationEntry entry) =>
      entry.standardStartPage;
  int restoreCalls = 0;
  int revisionSaves = 0;
  final List<ReaderSurahRevision> _surahRevisions = [];
  @override
  Map<String, int> get readingTime => {};
  @override
  List<String> get customBookmarkFolders => [];
  @override
  List<ReaderSurahRevision> get surahRevisions =>
      List.unmodifiable(_surahRevisions);
  @override
  List<QuranSurahNavigationEntry> get surahEntries => const [
        QuranSurahNavigationEntry(
            id: 1,
            nameSimple: 'Al-Fatihah',
            nameComplex: 'Al-Fatihah',
            nameArabic: 'الفاتحة',
            translatedName: 'The Opening',
            standardStartPage: 1,
            tajScanStartPage: 1),
        QuranSurahNavigationEntry(
            id: 2,
            nameSimple: 'Al-Baqarah',
            nameComplex: 'Al-Baqarah',
            nameArabic: 'البقرة',
            translatedName: 'The Cow',
            standardStartPage: 2,
            tajScanStartPage: 2),
      ];
  @override
  Future<void> setEasyMode(bool enabled) async {
    _experience.value = _experience.value.copyWith(easyMode: enabled);
  }

  @override
  Future<void> scheduleSurahRevision(int chapterId, int intervalDays,
      {DateTime? now}) async {
    revisionSaves++;
    final today = now ?? DateTime.now();
    _surahRevisions.removeWhere((entry) => entry.chapterId == chapterId);
    _surahRevisions.add(ReaderSurahRevision(
        chapterId: chapterId,
        intervalDays: intervalDays,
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
  final _service = _UnusedAudio();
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
    ].contains(name)) {
      return null;
    }
    if (const [#chapters, #reciters].contains(name)) {
      return [];
    }
    if (const [#isPlansPacksEnabled, #isAudioEnabled].contains(name)) {
      return true;
    }
    if (const [#currentPageNumber].contains(name)) {
      return 1;
    }
    if (const [#audioResumePositionMillis, #readingStreakCount, #totalPagesRead]
        .contains(name)) {
      return 0;
    }
    if (const [#recitationFollowStatus, #adminSyncBaseUrl].contains(name)) {
      return '';
    }
    if (call.isGetter &&
        (name.toString().startsWith('Symbol("is') ||
            name.toString().startsWith('Symbol("has'))) {
      return false;
    }
    if (call.isMethod) {
      return Future<void>.value();
    }
    return super.noSuchMethod(call);
  }
}

class _UnusedAudio implements QuranAudioService {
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
