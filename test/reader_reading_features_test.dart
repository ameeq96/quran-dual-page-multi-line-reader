import '../lib/core/storage/reader_profile_store.dart';
import 'dart:ui' as ui;
import '../lib/features/quran_reader/domain/models/reader_settings.dart';
import '../lib/features/quran_reader/presentation/models/reader_page_appearance.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_motion.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_page_pin_store.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_page_pin_overlay.dart';
import 'package:my_flutter_app/core/worship/worship_content.dart';
import '../lib/core/storage/reader_preferences.dart';
import '../lib/features/quran_reader/domain/models/reader_bookmark.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/core/services/reader_home_widget_service.dart';
import '../lib/features/quran_reader/domain/models/reader_growth_models.dart';
import '../lib/features/quran_reader/presentation/widgets/reader_hifz_line_mask.dart';
import '../lib/features/quran_reader/presentation/widgets/reader_zoom_viewport.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await ReaderProfileStore.instance.load();
  });

  test('low data preference and tool hints stay isolated by profile', () async {
    SharedPreferences.setMockInitialValues({});
    final first = ReaderPreferences(profileId: 'default');
    final second = ReaderPreferences(profileId: 'p_0123456789abcdef01234567');
    expect((await first.loadSettings()).lowDataReading, isFalse);
    await first.saveSettings(const ReaderSettings.defaults().copyWith(lowDataReading: true));
    expect((await first.loadSettings()).lowDataReading, isTrue);
    expect((await second.loadSettings()).lowDataReading, isFalse);
    expect(await first.featureHintSeen('listen'), isFalse);
    await first.markFeatureHintSeen('listen');
    expect(await first.featureHintSeen('listen'), isTrue);
    expect(await second.featureHintSeen('listen'), isFalse);
  });

  testWidgets('touch lock blocks content and restores it after Unlock', (tester) async {
    var locked = true, taps = 0, drags = 0;
    await tester.pumpWidget(MaterialApp(home: StatefulBuilder(builder: (context, update) =>
      Scaffold(body: ReaderTouchGuard(locked: locked, onUnlock: () => update(() => locked = false),
        child: Align(alignment: Alignment.bottomCenter, child: GestureDetector(
          onHorizontalDragUpdate: (_) => drags++, child: SizedBox(height: 120,
          child: TextButton(onPressed: () => taps++, child: const Text('Protected page'))))))))));
    await tester.tap(find.text('Protected page'), warnIfMissed: false);
    await tester.drag(find.text('Protected page'), const Offset(200, 0), warnIfMissed: false);
    expect(taps, 0); expect(drags, 0);
    await tester.tap(find.text('Unlock reading controls')); await tester.pump();
    await tester.tap(find.text('Protected page'));
    expect(taps, 1);
  });

  testWidgets('reduced motion skips entrance and route transforms', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
      home: const Scaffold(body: ReaderEntranceMotion(child: Text('No motion')))));
    expect(find.text('No motion'), findsOneWidget);
    expect(find.descendant(of: find.byType(ReaderEntranceMotion), matching: find.byType(TweenAnimationBuilder<double>)), findsNothing);
    navigator.currentState!.push(buildReaderPageRoute<void>(builder: (_) =>
      const Scaffold(body: Text('Destination'))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.text('Destination'), findsOneWidget);
    final destination = tester.element(find.text('Destination'));
    expect(MediaQuery.disableAnimationsOf(destination), isTrue);
    expect(find.ancestor(of: find.text('Destination'), matching: find.byType(SlideTransition)), findsNothing);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('reading settings survive saving, reopening and rapid brightness updates', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = ReaderPreferences();
    final settings = const ReaderSettings.defaults().copyWith(
      fullscreenReading: true, showPageNumbers: false,
      customBrightnessEnabled: true, pageBrightness: .7,
      nightMode: true, pageNightMode: true,
      pagePresetEnabled: true, pagePreset: PagePreset.emerald,
      pageOverlayEnabled: true, pageReflectionEnabled: false,
      lowMemoryMode: true, hifzFocusMode: true,
      hifzMaskHeightFactor: .6, hifzRevealOnHold: false,
    );
    await prefs.saveSettings(settings);
    expect(await ReaderPreferences().loadSettings(), settings);
    await Future.wait([for (final value in [.75, .9, 1.1, 1.25])
      prefs.saveSettings(settings.copyWith(pageBrightness: value))]);
    expect((await ReaderPreferences().loadSettings()).pageBrightness, 1.25);
    await prefs.saveSettings(const ReaderSettings.defaults());
    expect(await ReaderPreferences().loadSettings(), const ReaderSettings.defaults());
  });

  test('page appearance responds to brightness and every visual switch', () {
    const defaults = ReaderSettings.defaults();
    ReaderPageAppearance resolve(ReaderSettings settings) =>
        ReaderPageAppearance.resolve(theme: ThemeData.light(), settings: settings);
    final normal = resolve(defaults);
    expect(resolve(defaults.copyWith(pageBrightness: .7)).needsBrightnessFilter, isFalse);
    final dim = resolve(defaults.copyWith(customBrightnessEnabled: true, pageBrightness: .7));
    expect(dim.needsBrightnessFilter, isTrue);
    expect(dim.brightnessMatrix(), isNot(normal.brightnessMatrix()));
    expect(resolve(defaults.copyWith(pageNightMode: true)).nightMode, isTrue);
    expect(resolve(defaults.copyWith(nightMode: true)).nightMode, isFalse);
    expect(resolve(defaults.copyWith(pagePresetEnabled: true,
        pagePreset: PagePreset.emerald)).baseColor, isNot(normal.baseColor));
    expect(resolve(defaults.copyWith(pageOverlayEnabled: true)).showOverlay, isTrue);
    expect(resolve(defaults.copyWith(pageReflectionEnabled: false)).showReflection, isFalse);
  });

  testWidgets('reading marker and notebook survive portrait and landscape layouts', (tester) async {
    for (final size in [const Size(320, 480), const Size(640, 240)]) {
      SharedPreferences.setMockInitialValues({});
      final image = (await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 20, 30), Paint()..color = Colors.white);
        final picture = recorder.endRecording();
        try { return await picture.toImage(20, 30); }
        finally { picture.dispose(); }
      }))!;
      final identity = (await tester.runAsync(() => fingerprintReaderScan(image)))!;
      final store = ReaderPagePinStore(profileId: 'default', edition: '16_lines', page: 1, activeProfileId: () => 'default');
      await store.save(ReaderPagePin(id: 'abcdefghijklmnop', imageIdentity: identity,
        x: .2, y: .7, kind: ReaderPagePinKind.readingPosition, note: 'Continue here',
        createdAt: '2026-11-25T10:00:00Z', updatedAt: '2026-11-25T10:00:00Z'));
      await store.save(ReaderPagePin(id: 'bcdefghijklmnopq', imageIdentity: identity,
        x: .4, y: .3, kind: ReaderPagePinKind.mistake, note: 'Revise this line',
        createdAt: '2026-11-25T10:00:00Z', updatedAt: '2026-11-25T10:00:00Z'));
      final provider = _ReadingToolsImageProvider(image);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.topLeft,
        child: SizedBox(width: size.width, height: size.height, child: ReaderPagePinOverlay(
          allowEditing: false, pageNumber: 1, edition: '16_lines', sourceKey: 'test:reading-marker',
          imageProvider: provider, originalImageProvider: provider,
          child: const ColoredBox(color: Colors.white)))))));
      final marker = find.byTooltip('Reading position');
      for (var attempt = 0; attempt < 50 && marker.evaluate().isEmpty; attempt++) {
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      }
      await tester.pumpAndSettle();
      expect(marker, findsOneWidget);
      final imageRect = ReaderPinGeometry.imageRect(const Size(20, 30), size);
      expect(tester.getCenter(marker).dx, closeTo(imageRect.right, .01));
      expect(tester.getCenter(marker).dy, closeTo(imageRect.top + imageRect.height * .7, .01));
      await tester.tap(find.byTooltip('Page notebook'));
      await tester.pumpAndSettle();
      expect(find.text('Continue here'), findsOneWidget);
      expect(find.text('Revise this line'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      image.dispose();
      await tester.pumpAndSettle();
    }
  });

  test('missed reading days recalculate the remaining daily portion', () {
    final plan = const ReaderReadingPlan.defaults().copyWith(finishByDate: '2026-12-04');
    expect(plan.pagesPerDay(remainingPages: 100, fallbackDailyTarget: 8, now: DateTime(2026, 11, 25)), 10);
    expect(plan.pagesPerDay(remainingPages: 100, fallbackDailyTarget: 8, now: DateTime(2026, 11, 30)), 20);
    expect(plan.pagesPerDay(remainingPages: 60, fallbackDailyTarget: 8, now: DateTime(2026, 11, 30)), 12);
  });

  test('Dua collection has distinct referenced Arabic supplications in all languages', () {
    const duas = worshipDuas;
    expect(duas.length, 2);
    expect(duas.map((item) => item.id).toSet().length, duas.length);
    expect(duas.map((item) => item.reference.url), containsAll([
      'https://sunnah.com/bukhari:6389', 'https://sunnah.com/muslim:2697a']));
    for (final dua in duas) {
      expect(dua.arabic, startsWith('اللَّهُمَّ'));
      for (final language in ['en', 'ur', 'ar']) {
        expect(dua.meaning.inLanguage(language), isNotEmpty);
        expect(dua.title.inLanguage(language), isNotEmpty);
      }
    }
  });

  test('finish date uses inclusive calendar days and the real required pace', () {
    final plan = const ReaderReadingPlan.defaults().copyWith(finishByDate: '2026-11-25');
    final now = DateTime(2026, 11, 24, 23, 59);
    expect(plan.daysUntilFinish(now: now), 2);
    expect(plan.pagesPerDay(remainingPages: 101, fallbackDailyTarget: 8, now: now), 51);
    expect(plan.pagesPerDay(remainingPages: 0, fallbackDailyTarget: 8, now: now), 0);
    expect(plan.pagesPerDay(remainingPages: 101, fallbackDailyTarget: 8, now: DateTime(2026, 11, 25)), 101);
    expect(plan.daysUntilFinish(now: DateTime(2026, 11, 26)), 0);
  });

  test('date-only deadline survives backup and old plans keep their old behavior', () {
    final original = const ReaderReadingPlan.defaults();
    final plan = original.copyWith(finishByDate: '2028-02-29');
    expect(ReaderReadingPlan.fromJson(plan.toJson()).finishByDate, '2028-02-29');
    expect(ReaderReadingPlan.fromJson(original.toJson()).finishDate, isNull);
    expect(original.pagesPerDay(remainingPages: 548, fallbackDailyTarget: 8), 10);
    expect(plan.copyWith(finishByDate: '').pagesPerDay(remainingPages: 548, fallbackDailyTarget: 8), 10);
    expect(original.copyWith(finishByDate: '2026-02-30').finishDate, isNull);
  });

  test('Easy mode preserves the original text preference when disabled', () {
    const original = ReaderExperienceSettings.defaults();
    final easy = original.copyWith(easyMode: true);
    expect(easy.easyMode, isTrue);
    expect(easy.largerTextMode, isTrue);
    expect(easy.toJson()['largerTextMode'], isFalse);
    final restored = ReaderExperienceSettings.fromJson(easy.toJson());
    expect(restored, easy);
    expect(restored.copyWith(easyMode: false).largerTextMode, isFalse);
    expect(original.copyWith(largerTextMode: true, easyMode: true)
      .copyWith(easyMode: false).largerTextMode, isTrue);
    expect(ReaderExperienceSettings.fromJson({'largerTextMode': true}).easyMode, isFalse);
  });

  test('reading time splits at local midnight and rejects invalid intervals', () {
    final parts = readerReadingTimeByDay(DateTime(2026, 11, 24, 23, 59, 30), const Duration(seconds: 90));
    expect(parts, {'2026-11-24': 30000, '2026-11-25': 60000});
    expect(readerReadingTimeByDay(DateTime(2026), Duration.zero), isEmpty);
    expect(() => readerReadingTimeByDay(DateTime(2026), const Duration(seconds: -1)), throwsArgumentError);
    expect(() => readerReadingTimeByDay(DateTime(2026), const Duration(days: 2)), throwsArgumentError);
  });

  test('concurrent reading saves add up without crossing family profiles', () async {
    SharedPreferences.setMockInitialValues({});
    final main = ReaderPreferences();
    final family = ReaderPreferences(profileId: 'p_111111111111111111111111');
    final start = DateTime(2026, 11, 24, 12);
    await Future.wait([
      main.recordReadingTime(start, const Duration(seconds: 5)),
      main.recordReadingTime(start, const Duration(seconds: 7)),
      family.recordReadingTime(start, const Duration(seconds: 3)),
    ]);
    expect(await main.loadReadingTime(), {'2026-11-24': 12000});
    expect(await family.loadReadingTime(), {'2026-11-24': 3000});
    expect(await ReaderPreferences().loadReadingTime(), {'2026-11-24': 12000});
  });

  test('Surah revision uses calendar days, survives storage and stays profile-specific', () async {
    SharedPreferences.setMockInitialValues({});
    final main = ReaderPreferences();
    final family = ReaderPreferences(profileId: 'p_222222222222222222222222');
    final entry = ReaderSurahRevision(chapterId: 2, intervalDays: 7, dueDate: DateTime(2026, 11, 24));
    expect(entry.isDue(DateTime(2026, 11, 24, 1)), isTrue);
    expect(entry.isDue(DateTime(2026, 11, 23, 23, 59)), isFalse);
    final revised = entry.reviewed(DateTime(2026, 11, 24, 23, 59));
    expect(revised.dueDate, DateTime(2026, 12, 1));
    await main.saveSurahRevisions([revised]);
    expect((await main.loadSurahRevisions()).single.toJson(), revised.toJson());
    expect(await family.loadSurahRevisions(), isEmpty);
    expect(() => ReaderSurahRevision.fromJson({'chapterId': 115, 'intervalDays': 7, 'dueDate': '2026-12-01'}), throwsFormatException);
    expect(() => ReaderSurahRevision.fromJson({'chapterId': 2, 'intervalDays': 8, 'dueDate': '2026-12-01'}), throwsFormatException);
    expect(() => ReaderSurahRevision.fromJson({'chapterId': 2, 'intervalDays': 7, 'dueDate': '2026-02-30'}), throwsFormatException);
  });

  test('family progress, bookmarks, folder names and Easy mode remain independent', () async {
    SharedPreferences.setMockInitialValues({});
    final main = ReaderPreferences();
    final family = ReaderPreferences(profileId: 'p_333333333333333333333333');
    await main.saveLastPageNumber(42);
    await family.saveLastPageNumber(8);
    await main.saveBookmarkFolders(['  Daily Tilawat  ', 'My Hifz']);
    await main.saveBookmarks([ReaderBookmark(pageNumber: 42, label: 'My saved page',
      folder: 'My Hifz', createdAtIso: DateTime(2026, 11, 24).toIso8601String())]);
    await main.saveExperienceSettings(const ReaderExperienceSettings.defaults().copyWith(easyMode: true));
    expect(await main.loadLastPageNumber(), 42);
    expect(await family.loadLastPageNumber(), 8);
    expect((await main.loadBookmarks()).single.folder, 'My Hifz');
    expect(await family.loadBookmarks(), isEmpty);
    expect(await main.loadBookmarkFolders(), ['Daily Tilawat', 'My Hifz']);
    expect(await family.loadBookmarkFolders(), isEmpty);
    expect((await main.loadExperienceSettings()).easyMode, isTrue);
    expect((await family.loadExperienceSettings()).easyMode, isFalse);
    await expectLater(main.saveBookmarkFolders(['   ']), throwsArgumentError);
    await expectLater(main.saveBookmarkFolders(['x' * 41]), throwsArgumentError);
    expect(await main.loadBookmarkFolders(), ['Daily Tilawat', 'My Hifz']);
  });

  test('invalid optional reading-tool data cannot prevent reader startup', () async {
    SharedPreferences.setMockInitialValues({
      'reader.readingTime.v1': '{invalid',
      'reader.surahRevisions.v1': '[{"chapterId": 115}]',
      'reader.bookmarkFolders.v1': '[null]',
    });
    final preferences = ReaderPreferences();
    expect(await preferences.loadReadingTime(), isEmpty);
    expect(await preferences.loadSurahRevisions(), isEmpty);
    expect(await preferences.loadBookmarkFolders(), isEmpty);
  });

  test('reading-tools restore is serialized with timing and isolated by profile', () async {
    SharedPreferences.setMockInitialValues({});
    final main = ReaderPreferences();
    final family = ReaderPreferences(profileId: 'p_444444444444444444444444');
    final at = DateTime(2026, 11, 24, 12);
    await family.recordReadingTime(at, const Duration(seconds: 8));
    final tools = ReaderReadingToolsBackup(readingTime: {'2026-11-24': 10000},
      bookmarkFolders: ['Restored folder'],
      surahRevisions: [ReaderSurahRevision(chapterId: 114, intervalDays: 3, dueDate: DateTime(2026, 11, 27))]);
    await Future.wait([
      main.recordReadingTime(at, const Duration(seconds: 2)),
      main.restoreReadingTools(tools),
      main.recordReadingTime(at, const Duration(seconds: 3)),
    ]);
    expect(await main.loadReadingTime(), {'2026-11-24': 13000});
    expect(await main.loadBookmarkFolders(), ['Restored folder']);
    expect((await main.loadSurahRevisions()).single.chapterId, 114);
    expect(await family.loadReadingTime(), {'2026-11-24': 8000});
    expect(await family.loadBookmarkFolders(), isEmpty);
    expect(await family.loadSurahRevisions(), isEmpty);
  });

  test('backup reading tools reject invalid dates, duplicates and unsupported versions', () {
    Map<String, dynamic> valid() => {'version': 1, 'readingTimeMilliseconds': <String, int>{},
      'customBookmarkFolders': <String>[], 'surahRevisions': <Map<String, dynamic>>[]};
    for (final invalid in [
      {...valid(), 'version': 2},
      {...valid(), 'readingTimeMilliseconds': {'2026-02-30': 1000}},
      {...valid(), 'readingTimeMilliseconds': {'2026-11-24': 86400001}},
      {...valid(), 'customBookmarkFolders': ['Same', 'same']},
      {...valid(), 'surahRevisions': [
        {'chapterId': 1, 'intervalDays': 7, 'dueDate': '2026-12-01'},
        {'chapterId': 1, 'intervalDays': 7, 'dueDate': '2026-12-01'},
      ]},
    ]) {
      expect(() => ReaderReadingToolsBackup.fromJson(invalid), throwsFormatException);
    }
  });

  test('screen-on comfort preference is optional and isolated by local profile', () async {
    SharedPreferences.setMockInitialValues({});
    final primary = ReaderPreferences();
    final family = ReaderPreferences(profileId: 'p_555555555555555555555555');
    expect((await primary.loadSettings()).keepScreenOn, isFalse);
    await primary.saveSettings((await primary.loadSettings()).copyWith(keepScreenOn: true));
    expect((await primary.loadSettings()).keepScreenOn, isTrue);
    expect((await family.loadSettings()).keepScreenOn, isFalse);
    expect(const ReaderSettings.defaults().copyWith(keepScreenOn: true), isNot(const ReaderSettings.defaults()));
  });

  Widget zoom() => MaterialApp(home: Scaffold(body: SizedBox(width: 320, height: 500,
    child: ReaderZoomViewport(rememberZoomKey: 'portrait', onZoomChanged: (_) {}, child: const ColoredBox(color: Colors.white)))));

  testWidgets('reading ruler adjusts outside page controls and survives page recreation', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(zoom()); await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Reading ruler')); await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile)); await tester.pumpAndSettle();
    final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    sliders[0].onChanged!(.8); await tester.pumpAndSettle();
    tester.widgetList<Slider>(find.byType(Slider)).last.onChanged!(.1); await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(SwitchListTile))).pop(); await tester.pumpAndSettle();
    final guide = find.byKey(const ValueKey('reader-reading-ruler'));
    expect(guide, findsOneWidget);
    final page = tester.getRect(find.byType(InteractiveViewer)); final rect = tester.getRect(guide);
    expect(rect.top, closeTo(page.top + page.height * .75, .1));
    expect(rect.height, closeTo(page.height * .1, .1));
    expect(tester.widget<IgnorePointer>(find.ancestor(of: guide, matching: find.byType(IgnorePointer)).first).ignoring, isTrue);
    await tester.pumpWidget(const SizedBox.shrink()); await tester.pumpAndSettle();
    await tester.pumpWidget(zoom()); await tester.pumpAndSettle(); expect(guide, findsOneWidget);
    await tester.tap(find.byTooltip('Reading ruler')); await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile)); await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(SwitchListTile))).pop(); await tester.pumpAndSettle();
    expect(guide, findsNothing); expect(tester.takeException(), isNull);
  });

  testWidgets('family zoom does not inherit the main profile saved zoom', (tester) async {
    SharedPreferences.setMockInitialValues({'reader.zoomScale.portrait': 1.75});
    final profiles = ReaderProfileStore.instance;
    await tester.pump();
    final id = (await tester.runAsync(() async {
      await profiles.load();
      final id = await profiles.create('Zoom reader');
      await profiles.activate(id);
      return id;
    }))!;
    try {
      await tester.pumpWidget(zoom()); await tester.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget, reason: tester.widgetList<Text>(find.byType(Text)).map((text) => text.data).join('|'));
      await tester.tap(find.byTooltip('Zoom in')); await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 300));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('reader.zoomScale.portrait'), 1.75);
      expect(prefs.getDouble(ReaderProfileStore.keyFor('reader.zoomScale.portrait', id)), greaterThan(1));
      await tester.pumpWidget(const SizedBox()); await tester.pumpAndSettle();
    } finally { await tester.runAsync(() => profiles.activate('default')); }
  });

  testWidgets('zoom restores its saved level and lets the reader pan and reset', (tester) async {
    SharedPreferences.setMockInitialValues({'reader.zoomScale.portrait': 1.75});
    await tester.pumpWidget(zoom());
    await tester.pumpAndSettle();
    expect(tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).panEnabled, isTrue);
    expect(find.text('175%'), findsOneWidget);
    await tester.tap(find.byTooltip('Reset zoom'));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);
    expect(tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).panEnabled, isFalse);
    expect((await SharedPreferences.getInstance()).getDouble('reader.zoomScale.portrait'), 1);
  });

  testWidgets('zoom buttons save the new level across reader recreation', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(zoom());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pumpAndSettle();
    expect(find.text('125%'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.pumpWidget(zoom());
    await tester.pumpAndSettle();
    expect(find.text('125%'), findsOneWidget);
  });

  for (final landscape in [false, true]) {
    testWidgets('zoom controls never cover the page, landscape=$landscape', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = landscape ? const Size(800, 360) : const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReaderZoomViewport(
        rememberZoomKey: landscape ? 'landscape' : 'portrait',
        onZoomChanged: (_) {},
        child: const SizedBox.expand(child: ColoredBox(color: Colors.white)),
      ))));
      await tester.pumpAndSettle();
      void expectControlsOutsidePage() {
        final page = tester.getRect(find.byType(InteractiveViewer));
        if (!landscape) expect(tester.getSize(find.byType(Card)).width,
          closeTo(tester.getSize(find.byType(ReaderZoomViewport)).width, 1));
        for (final tooltip in ['Zoom in', 'Zoom out', if (find.byTooltip('Reset zoom').evaluate().isNotEmpty) 'Reset zoom']) {
          final button = tester.getRect(find.byTooltip(tooltip));
          expect(button.width, greaterThanOrEqualTo(48));
          expect(button.height, greaterThanOrEqualTo(48));
          expect(page.overlaps(button), isFalse,
            reason: '$tooltip must not obscure the Quran scan');
        }
        final minus = tester.getCenter(find.byTooltip('Zoom out'));
        final plus = tester.getCenter(find.byTooltip('Zoom in'));
        final percent = tester.getCenter(find.textContaining(RegExp(r'^\d+%$')));
        expect(landscape ? minus.dy : minus.dx, lessThan(landscape ? percent.dy : percent.dx));
        expect(landscape ? percent.dy : percent.dx, lessThan(landscape ? plus.dy : plus.dx));
        expect(tester.takeException(), isNull);
      }
      expectControlsOutsidePage();
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pumpAndSettle();
      expectControlsOutsidePage();
      final viewer = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
      expect(viewer.clipBehavior, Clip.hardEdge);
      expect(viewer.panEnabled, isTrue);
      final beforePan = viewer.transformationController!.value.clone();
      await tester.drag(find.byType(InteractiveViewer), const Offset(30, 25));
      await tester.pumpAndSettle();
      expect(viewer.transformationController!.value, isNot(beforePan));
      await tester.tap(find.byTooltip('Reset zoom'));
      await tester.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget);
      expectControlsOutsidePage();
    });
  }

  testWidgets('only the visible page reports restored zoom to reader navigation', (tester) async {
    SharedPreferences.setMockInitialValues({'reader.zoomScale.portrait': 1.5});
    final page = ValueNotifier<int>(0);
    final reports = <int>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Row(children: [
      for (var index = 0; index < 2; index++) Expanded(child: ReaderZoomViewport(
        rememberZoomKey: 'portrait', visibilityListenable: page, isCurrent: () => page.value == index,
        onZoomChanged: (active) { if (active) reports.add(index); },
        child: const ColoredBox(color: Colors.white))),
    ]))));
    await tester.pumpAndSettle();
    expect(find.text('150%'), findsNWidgets(2));
    expect(reports, [0]);
    page.value = 1;
    await tester.pumpAndSettle();
    expect(reports, [0, 1]);
    await tester.pumpWidget(const SizedBox());
    page.dispose();
  });

  testWidgets('Hifz hides the entire page and its semantics, then resets for a new page', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
    Widget page(int number) => MaterialApp(home: Scaffold(body: ReaderPageHifzCover(
      pageKey: number, enabled: true,
      child: Semantics(label: 'Original scanned page', child: const ColoredBox(color: Colors.white)))));
    await tester.pumpWidget(page(1));
    expect(find.semantics.byLabel('Original scanned page'), findsNothing);
    await tester.tap(find.text('Show page'));
    await tester.pump();
    expect(find.semantics.byLabel('Original scanned page'), findsOneWidget);
    await tester.tap(find.text('Hide page'));
    await tester.pump();
    expect(find.semantics.byLabel('Original scanned page'), findsNothing);
    await tester.tap(find.text('Show page'));
    await tester.pumpWidget(page(2));
    expect(find.text('Show page'), findsOneWidget);
    expect(find.semantics.byLabel('Original scanned page'), findsNothing);
    } finally { semantics.dispose(); }
  });

  testWidgets('widget navigation reuses an open reader instead of stacking another', (tester) async {
    final observer = ReaderWidgetNavigation();
    await tester.pumpWidget(MaterialApp(navigatorObservers: [observer], home: const Scaffold(body: Text('Home'))));
    expect(observer.openReader((_) => const Scaffold(body: Text('Reading page'))), isTrue);
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Details'))));
    await tester.pumpAndSettle();
    expect(observer.openReader((_) => const Scaffold(body: Text('Duplicate reader'))), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Reading page'), findsOneWidget);
    expect(find.text('Duplicate reader'), findsNothing);
    nav.pop();
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
  });

  test('widget sends a current snapshot, consumes a launch and handles unsupported pinning', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final calls = <MethodCall>[];
    var opened = 0;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ReaderHomeWidgetService.channel, (call) async {
      calls.add(call);
      if (call.method == 'consumeOpen') return true;
      if (call.method == 'pin') return false;
      return null;
    });
    final service = ReaderHomeWidgetService(snapshot: () => {'page': 25, 'edition': '16 lines', 'chapter': 'Al-Baqarah', 'language': 'en'},
      onOpenReader: () async { opened++; return true; });
    try {
      await service.start();
      expect(opened, 1);
      expect(calls.first.method, 'update');
      expect((calls.first.arguments as Map)['page'], 25);
      expect(await ReaderHomeWidgetService.pin(), isFalse);
      messenger.setMockMethodCallHandler(ReaderHomeWidgetService.channel, (_) async => throw PlatformException(code: 'unavailable'));
      expect(await ReaderHomeWidgetService.pin(), isFalse);
    } finally {
      service.dispose();
      messenger.setMockMethodCallHandler(ReaderHomeWidgetService.channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

class _ReadingToolsImageProvider extends ImageProvider<_ReadingToolsImageProvider> {
  const _ReadingToolsImageProvider(this.image);
  final ui.Image image;
  @override
  Future<_ReadingToolsImageProvider> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(_ReadingToolsImageProvider key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: image.clone())));
}
