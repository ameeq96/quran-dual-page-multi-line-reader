import 'package:my_flutter_app/features/quran_reader/data/services/reader_offline_audit_service.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_flutter_app/app/reader_localization.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_companion_store.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_study_data_source.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/quran_study_screen.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_audio_service.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_chapter_summary.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_reciter.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_growth_models.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_settings.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/controllers/quran_reader_controller.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/models/reader_audio_state.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/reader_companion_screen.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/reader_mushaf_tools_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const other = 'p_bbbbbbbbbbbbbbbbbbbbbbbb';
  var active = 'default';
  ReaderCompanionStore store([String profile = 'default']) => ReaderCompanionStore(profileId: profile, activeProfileId: () => active);
  setUp(() { active = 'default'; SharedPreferences.setMockInitialValues({}); });

  test('offline translation checks read only local bytes and require every selected Ayah', () async {
    var reads = 0;
    final source = Uint8List.fromList(utf8.encode(jsonEncode({'pages': [{'verses': [
      {'chapterId': 1, 'verseKey': '1:1', 'translationEn': 'One', 'translationUr': 'ایک'},
      {'chapterId': 1, 'verseKey': '1:2', 'translationEn': 'Two', 'translationUr': ''},
    ]}]})));
    final audit = ReaderOfflineAuditService(readBytes: (path, limit) async {
      expect(path, 'assets/quran_pages/quran_page_insights.json'); reads++; return source;
    });
    final complete = await audit.checkTranslations({1: 1});
    expect(complete.every((row) => row.ready), isTrue);
    final partial = await audit.checkTranslations({1: 2});
    expect(partial.singleWhere((row) => row.label == 'translation-en:1').ready, isTrue);
    expect(partial.singleWhere((row) => row.label == 'translation-ur:1').ready, isFalse);
    expect(reads, 2);
    final missing = await ReaderOfflineAuditService(readBytes: (_, __) async => null).checkTranslations({1: 7});
    expect(missing.every((row) => row.status == 'missing'), isTrue);
    await expectLater(audit.checkTranslations({115: 1}), throwsArgumentError);
  });

  test('practice counts and family assignments survive reload and stay local to one profile', () async {
    final a = store();
    await Future.wait([a.recordReplay('55:1'), a.recordReplay('55:1')]);
    await a.assignJuz(30, 'Reader', done: true);
    final saved = store();
    await saved.load();
    expect(saved.replays['55:1'], 2);
    expect(saved.familyJuz['30']['done'], isTrue);
    await expectLater(saved.recordReplay('55:999'), throwsFormatException);
    await expectLater(saved.assignJuz(31, 'Reader'), throwsFormatException);
    await saved.clearReplay('55:1');
    await saved.assignJuz(30, '');
    expect(saved.replays, isEmpty);
    expect(saved.familyJuz, isEmpty);
    await saved.recordReplay('1:1');
    await saved.assignJuz(1, 'Reader');
    active = other;
    final b = store(other);
    await b.load();
    expect(b.familyJuz, isEmpty);
    expect(b.replays, isEmpty);
    a.dispose(); b.dispose(); saved.dispose();
  });

  test('collections validate real verse bounds, deduplicate references and stay profile scoped', () async {
    final a = store(); await a.load(); await a.createCollection('Sabr');
    await Future.wait([a.addVerse('Sabr', '2:153'), store().addVerse('Sabr', '2:155')]);
    await a.addVerse('Sabr', '2:153'); await a.load();
    expect(a.collections['Sabr'], ['2:153', '2:155']);
    await expectLater(a.createCollection('sabr'), throwsFormatException);
    for (final ref in ['114:7', '1:8', '2:287', '0:1', '01:1', '115:1', '1:0']) {
      expect(ReaderCompanionStore.validReference(ref), isFalse);
      await expectLater(a.addVerse('Sabr', ref), throwsFormatException);
    }
    expect(ReaderCompanionStore.validReference('114:6'), isTrue);
    active = other; final b = store(other); await b.load(); expect(b.collections, isEmpty);
    await expectLater(a.addVerse('Sabr', '2:157'), throwsStateError);
    active = 'default'; await a.removeVerse('Sabr', '2:153'); expect(a.collections['Sabr'], ['2:155']);
    a.dispose(); b.dispose();
  });
  test('Hifz states and travel selection survive reload without inferred memorization', () async {
    final a = store(); await a.load(); expect(a.hifz, isEmpty);
    await a.setHifz(1, 3); await a.setHifz(2, 2); await a.setTravelChapters([114, 1, 114]);
    final restored = store(); await restored.load(); expect(restored.hifz, {1: 3, 2: 2}); expect(restored.travelChapters, [1, 114]);
    await expectLater(a.setHifz(115, 3), throwsArgumentError);
    await expectLater(a.setTravelChapters([115]), throwsFormatException);
    await a.setHifz(1, 0); expect(a.hifz.containsKey(1), isFalse);
    a.dispose(); restored.dispose();
  });
  test('challenge sharing exports only own opt-in progress and merges idempotently', () async {
    final a = store(); await a.load(); await a.createCollection('Private notes'); await a.addVerse('Private notes', '4:135');
    await a.createChallenge(name: 'Family reading', target: 100, deadline: '2026-12-31', memberName: 'Reader A');
    final id = a.challenges.single['id'] as String;
    await a.setChallengeProgress(id, 20, 'Reader A'); final fromA = a.exportChallenge(id);
    expect(fromA, isNot(contains('Private notes'))); expect(fromA, isNot(contains('4:135')));
    expect(utf8.encode(fromA).length, lessThan(2000));
    active = other; final b = store(other); await b.load(); await b.importChallenge(fromA);
    await b.setChallengeProgress(id, 30, 'Reader B'); final older = b.exportChallenge(id);
    final sharedB = ReaderCompanionStore.readSharedChallenge(older);
    expect((sharedB['members'] as Map).length, 1); expect(older, isNot(contains('Reader A')));
    await b.setChallengeProgress(id, 40, 'Reader B'); final newer = b.exportChallenge(id);
    active = 'default'; await a.importChallenge(newer); await a.importChallenge(newer); await a.importChallenge(older);
    final members = a.challenges.single['members'] as Map;
    expect(members.length, 2); expect(members.values.map((v) => v['pages']), containsAll([20, 40]));
    expect((ReaderCompanionStore.readSharedChallenge(a.exportChallenge(id))['members'] as Map).length, 1);
    final conflicting = jsonDecode(newer); (conflicting['challenge']['members'] as Map).values.single['pages'] = 41;
    await expectLater(a.importChallenge(jsonEncode(conflicting)), throwsFormatException);
    expect((a.challenges.single['members'] as Map).values.map((v) => v['pages']), contains(40));
    final ownForgery = jsonDecode(fromA); (ownForgery['challenge']['members'] as Map).values.single['pages'] = 99;
    await a.importChallenge(jsonEncode(ownForgery)); expect((a.challenges.single['members'] as Map)[a.participantId]['pages'], 20);
    a.dispose(); b.dispose();
  });
  test('untrusted challenge details and corrupt local records cannot overwrite saved data', () async {
    final a = store(); await a.load(); await a.createChallenge(name: 'Target', target: 50, deadline: '2026-12-01', memberName: 'Reader');
    final payload = jsonDecode(a.exportChallenge(a.challenges.single['id']));
    final invalids = [
      {...payload, 'version': 2},
      {...payload, 'challenge': {...payload['challenge'], 'deadline': '2026-02-30'}},
      {...payload, 'challenge': {...payload['challenge'], 'target': -1}},
      {...payload, 'challenge': {...payload['challenge'], 'privateData': 'must not be forwarded'}},
    ];
    for (final bad in invalids) { await expectLater(a.importChallenge(jsonEncode(bad)), throwsFormatException); }
    expect(a.challenges.single['target'], 50);
    final prefs = await SharedPreferences.getInstance(); const broken = '{"version":99}'; await prefs.setString('reader.companion.v1', broken);
    await expectLater(a.load(), throwsFormatException); await expectLater(a.setHifz(1, 3), throwsFormatException);
    expect(prefs.getString('reader.companion.v1'), broken); a.dispose();
  });

  testWidgets('opening a study Ayah brings its result into view', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final source = QuranStudyDataSource();
    await tester.runAsync(source.initialize);
    for (final size in [const Size(390, 844), const Size(844, 390)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(const MaterialApp(home: QuranStudyScreen()));
      for (var i = 0; i < 500 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '2:201');
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final verse = source.verse('2:201');
      final heading = find.text('${verse.chapterName} ${String.fromCharCode(183)} ${verse.reference}');
      expect(heading.hitTestable(), findsOneWidget,
          reason: 'Open must reveal the selected Ayah without scrolling past every topic');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
    source.dispose();
  });

  testWidgets('study shows official reading links and saves the exact Ayah reference', (tester) async {
    final source = QuranStudyDataSource(); await tester.runAsync(source.initialize);
    final verse = source.verse('1:1');
    final local = ReaderCompanionStore(profileId: 'default'); await tester.runAsync(local.load);
    await tester.runAsync(() => local.createCollection('My collection'));
    await tester.pumpWidget(const MaterialApp(home: QuranStudyScreen()));
    for (var i = 0; i < 500 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20))); await tester.pump();
    }
    await tester.pumpAndSettle();
    Future<void> reach(Finder target) async {
      for (var i = 0; i < 30 && target.hitTestable().evaluate().isEmpty; i++) {
        await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -200)); await tester.pumpAndSettle();
      }
      expect(target.hitTestable(), findsOneWidget);
    }
    expect(find.text('Compare translations'), findsNothing);
    expect(verse.english, isEmpty);
    expect(verse.urdu, isEmpty);
    await reach(find.byWidgetPredicate((w) => w is SelectableText && (w.data ?? '').contains('dawateislami.net/bookslibrary/')));
    final save = find.text('Save to Ayah collection'); await reach(save); await tester.tap(save); await tester.pumpAndSettle();
    await tester.tap(find.text('My collection'));
    for (var i = 0; i < 20; i++) { await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5))); await tester.pump(); }
    await tester.runAsync(local.load); expect(local.collections['My collection'], ['1:1']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink()); local.dispose(); source.dispose();
  });

  for (final language in [ReaderLanguage.english, ReaderLanguage.urdu, ReaderLanguage.arabic]) {
    testWidgets('companion tabs and private QR remain usable in ${language.name} at large text', (tester) async {
      final prefs = await tester.runAsync(SharedPreferences.getInstance);
      final data = ReaderCompanionStore(profileId: 'default', preferences: prefs);
      await tester.runAsync(data.load);
      await tester.runAsync(() => data.createChallenge(name: 'Family target', target: 100, deadline: '2026-12-31', memberName: 'Reader A'));
      final localization = ReaderLocalization(preferences: prefs); await tester.runAsync(() => localization.setLanguage(language));
      final controller = _Controller();
      if (language == ReaderLanguage.english) {
        controller._audioState.value = controller.audioState.copyWith(selectedReciter: QuranAudioService.kanzulIman);
      }
      await tester.binding.setSurfaceSize(const Size(390, 844)); addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(ReaderLocalizationScope(localization: localization, child: MaterialApp(
        locale: localization.locale, supportedLocales: const [Locale('en'), Locale('ur'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)), child: child!),
        home: ReaderCompanionScreen(controller: controller))));
      for (var i = 0; i < 50 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10))); await tester.pump();
      }
      await tester.pumpAndSettle(); expect(tester.takeException(), isNull);
      if (language == ReaderLanguage.english) {
        final prepare = find.text('Prepare offline');
        await tester.scrollUntilVisible(prepare, 200, scrollable: find.descendant(of: find.byType(ListView).hitTestable().last, matching: find.byType(Scrollable))); await tester.pumpAndSettle();
        await tester.tap(prepare);
        for (var i = 0; i < 20; i++) { await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5))); await tester.pump(); }
        await tester.pumpAndSettle();
        expect(controller.downloads, [112, 113, 114]);
        expect(controller.audio.saved, contains('7-112'));
        expect(controller.audio.saved, {'7-1', '7-112', '7-113', '7-114'});
        final play = find.text('Play downloaded selection'); await tester.ensureVisible(play); await tester.pumpAndSettle(); await tester.tap(play); await tester.pumpAndSettle();
        expect(controller.playlist, [1, 112, 113, 114]);
      }
      for (final tab in ['Hifz map', 'Ayah collections', 'Family challenges']) {
        final label = localization.translate(tab); await tester.ensureVisible(find.text(label)); await tester.tap(find.text(label)); await tester.pumpAndSettle(); expect(tester.takeException(), isNull);
      }
      final share = find.text(localization.translate('Share only my progress'));
      for (var attempt = 0; attempt < 8 && share.hitTestable().evaluate().isEmpty; attempt++) {
        await tester.drag(find.byType(ListView).hitTestable().last, const Offset(0, -250)); await tester.pumpAndSettle();
      }
      expect(share.hitTestable(), findsOneWidget); await tester.tap(share); await tester.pumpAndSettle();
      final qr = tester.widget<QrImageView>(find.byType(QrImageView));
      expect(qr, isNotNull); expect(find.byType(SelectableText), findsOneWidget); expect(tester.takeException(), isNull);
      await tester.tap(find.text(localization.translate('Close'))); await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(localization.translate('Mushaf tools')));
      for (var i = 0; i < 20; i++) { await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5))); await tester.pump(); }
      await tester.pumpAndSettle(); expect(find.byType(ReaderMushafToolsScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(BackButton)); await tester.pumpAndSettle(); expect(find.byType(ReaderCompanionScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink()); data.dispose(); localization.dispose(); controller.dispose();
    });
  }
}

class _Controller extends ChangeNotifier implements QuranReaderController {
  final audio = _Audio();
  final downloads = <int>[];
  List<int>? playlist;
  @override Future<void> downloadTravelAudio(int reciterId, int chapterId) async { downloads.add(chapterId); audio.saved.add('$reciterId-$chapterId'); }
  @override Future<void> playDownloadedQueue(int reciterId, List<int> chapters) async { playlist = List.of(chapters); }
  final _audioState = ValueNotifier(const ReaderAudioState.idle());
  @override int get currentPageNumber => 1;
  @override List<MushafEdition> get availableImageEditions => const [MushafEdition.lines16];
  @override int scanPageCountForEdition(MushafEdition edition) => 548;
  @override ReaderSettings get settings => const ReaderSettings.defaults();
  @override ReaderAudioState get audioState => _audioState.value;
  @override ValueListenable<ReaderAudioState> get audioListenable => _audioState;
  @override QuranAudioService get audioPracticeService => audio;
  @override List<QuranReciter> get reciters => const [QuranReciter(id: 7, name: 'Test Qari', style: null)];
  @override List<QuranChapterSummary> get chapters => [for (var i = 1; i <= 114; i++) QuranChapterSummary(id: i, nameSimple: 'Surah $i', nameArabic: 'سورة $i', translatedName: '', revelationPlace: '', versesCount: ReaderCompanionStore.chapterVerseCounts[i - 1], pages: [i])];
  @override List<OfflineEditionPack> get offlineEditionPacks => const [OfflineEditionPack(edition: MushafEdition.lines16, state: OfflinePackState.downloaded)];
  @override List<ReaderHifzReviewEntry> get hifzRevisionQueue => const [];
  @override bool isMushafEditionStoredOffline(MushafEdition edition) => true;
  @override bool isBundledPackForEdition(MushafEdition edition) => true;
  @override void dispose() { _audioState.dispose(); super.dispose(); }
  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
class _Audio implements QuranAudioService {
  final saved = <String>{'7-1'};
  @override Future<Set<String>> downloadedChapterKeys() async => Set.of(saved);
  @override Future<bool> isChapterDownloaded({required int reciterId, required int chapterId}) async => saved.contains('$reciterId-$chapterId');
  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
