import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_flutter_app/core/services/reader_volume_navigation.dart';
import 'package:my_flutter_app/app/reader_localization.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_audio_service.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_chapter_summary.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_reciter.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/controllers/quran_reader_controller.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_history_entry.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_settings.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/reader_utilities_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('direct feature links open the requested tool tab', (tester) async {
    SharedPreferences.setMockInitialValues({});
    for (final tab in [1, 2]) {
      await tester.pumpWidget(MaterialApp(home: ReaderUtilitiesScreen(
        key: ValueKey(tab), controller: _UtilitiesController(), initialTab: tab,
        onOpenPage: (_) async {})));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(TabBar));
      expect(DefaultTabController.of(context).index, tab);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('history date filter handles boundaries, malformed dates and editions',
      () {
    final now = DateTime(2026, 11, 23, 12);
    final entries = [
      const ReaderHistoryEntry(
          pageNumber: 7,
          edition: MushafEdition.lines13,
          viewedAtIso: '2026-11-17T00:00:00'),
      const ReaderHistoryEntry(
          pageNumber: 20, viewedAtIso: '2026-11-16T23:59:59'),
      const ReaderHistoryEntry(
          pageNumber: 2, viewedAtIso: '2026-11-23T10:00:00'),
      const ReaderHistoryEntry(pageNumber: 4, viewedAtIso: 'invalid'),
      const ReaderHistoryEntry(
          pageNumber: 9, viewedAtIso: '2026-11-24T00:00:00'),
    ];
    final recent = readerHistoryForDays(entries, 7, now);
    expect(recent.map((entry) => entry.pageNumber), [2, 7]);
    expect(recent.last.edition, MushafEdition.lines13);
    expect(
        readerHistoryForDays(entries, null, now)
            .map((entry) => entry.pageNumber),
        [2, 7, 20]);
    expect(entries.first.pageNumber, 7);
  });

  test('volume navigation persists without replacing other local data',
      () async {
    SharedPreferences.setMockInitialValues({'reader.page': 42});
    await ReaderVolumeNavigation.load();
    expect(ReaderVolumeNavigation.enabled.value, isFalse);
    await ReaderVolumeNavigation.setEnabled(true);
    ReaderVolumeNavigation.enabled.value = false;
    await ReaderVolumeNavigation.load();
    expect(ReaderVolumeNavigation.enabled.value, isTrue);
    expect((await SharedPreferences.getInstance()).getInt('reader.page'), 42);
    await ReaderVolumeNavigation.setEnabled(false);
  });

  for (final language in [ReaderLanguage.urdu, ReaderLanguage.arabic]) {
    testWidgets(
        'reader tools fit a narrow ${language.name} screen at large text',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final localization = ReaderLocalization();
      await localization.setLanguage(language);
      addTearDown(localization.dispose);
      tester.view.resetPhysicalSize();
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ReaderLocalizationScope(
          localization: localization,
          child: MaterialApp(
              builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.6)),
                  child: Directionality(
                      textDirection: TextDirection.rtl, child: child!)),
              home: ReaderUtilitiesScreen(
                  controller: _UtilitiesController(),
                  onOpenPage: (_) async {}))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester
          .ensureVisible(find.text(localization.translate('Tajweed guide')));
      await tester.tap(find.text(localization.translate('Tajweed guide')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(localization.translate('Ghunnah')));
      await tester.tap(find.text(localization.translate('Ghunnah')));
      await tester.pumpAndSettle();
      expect(find.text('نّ  مّ'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester
          .ensureVisible(find.text(localization.translate('Audio downloads')));
      await tester.tap(find.text(localization.translate('Audio downloads')));
      await tester.pumpAndSettle();
      expect(find.text(localization.translate('No downloaded audio.')),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

class _UtilitiesController implements QuranReaderController {
  @override
  List<ReaderHistoryEntry> get allReadingHistory => const [];
  @override
  QuranAudioService get audioPracticeService => _UtilitiesAudio();
  @override
  List<QuranChapterSummary> get chapters => const [];
  @override
  List<QuranReciter> get reciters => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UtilitiesAudio implements QuranAudioService {
  @override
  Future<List<({int reciterId, int chapterId, int bytes})>>
      downloadedAudioFiles() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
