import 'dart:async';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_zoom_viewport.dart';
import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_page_strip_sheet.dart';
import 'package:my_flutter_app/core/services/system_ui_service.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_surah_navigation_entry.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_searchable_dropdown.dart';
import 'dart:io';
import 'package:my_flutter_app/core/prayer/prayer_reminder_service.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/worship_hub_screen.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/quran_reader_screen.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/mushaf_page_widget.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_page.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_spread.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_settings_sheet.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_flutter_app/app/app_theme.dart';
import 'package:my_flutter_app/app/reader_localization.dart';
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
import 'package:my_flutter_app/features/quran_reader/presentation/screens/quran_growth_hub_screen.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/quran_onboarding_screen.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_app_bar.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_voice_assistant.dart';
import 'package:my_flutter_app/core/storage/reader_profile_store.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_interruption_service.dart';

final _preview = Directory.systemTemp.createTempSync('quran-navigation-ux-');
final _boundaryKey = GlobalKey();

Future<void> _capture(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary = _boundaryKey.currentContext!.findRenderObject()
        as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('${_preview.path}/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('usage tracking preserves navigation and restores the visible screen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final adapter = _UsageAnalyticsAdapter();
    final analytics = ReaderAnalyticsService.forTesting(
      adapter: adapter, loadPreferences: SharedPreferences.getInstance);
    await analytics.setEnabled(true);
    final key = ReaderAnalyticsService.actionIds.first;
    await tester.pumpWidget(MaterialApp(
      navigatorObservers: [ReaderAnalyticsObserver(service: analytics)],
      home: ReaderAnalyticsScreen(name: 'home_quran', service: analytics,
        child: Builder(builder: (context) => Scaffold(body: TextButton(
          onPressed: analytics.action<Future<void>>(key, () => Navigator.of(context)
            .push<void>(MaterialPageRoute<void>(
              settings: const RouteSettings(name: '/private-room-code'),
              builder: (_) => ReaderAnalyticsScreen(name: 'quran_reader',
                service: analytics, child: const Scaffold(body: Text('Reader'))))))!,
          child: const Text('Open reader')))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open reader'));
    await tester.pumpAndSettle();
    expect(find.text('Reader'), findsOneWidget);
    Navigator.of(tester.element(find.text('Reader'))).pop();
    await tester.pumpAndSettle();
    final screens = adapter.events.where((e) => e.$1 == 'screen_view')
        .map((e) => e.$2['screen_name']).toList();
    expect(screens, ['home_quran', 'quran_reader', 'home_quran']);
    expect(adapter.events.toString(), isNot(contains('private-room-code')));
    expect(adapter.events.where((e) => e.$1 == 'ui_action'
        && e.$2['result'] == 'tap').length, 1);
    await tester.pumpWidget(const SizedBox());
    analytics.dispose();
  });



  testWidgets('feature tabs measure initial selection taps and swipes without layout changes', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final adapter = _UsageAnalyticsAdapter();
    final analytics = ReaderAnalyticsService.forTesting(adapter: adapter,
      loadPreferences: SharedPreferences.getInstance);
    await analytics.setEnabled(true);
    await tester.pumpWidget(MaterialApp(home: DefaultTabController(length: 2,
      child: Scaffold(body: Column(children: [
        const TabBar(tabs: [Tab(text: 'One'), Tab(text: 'Two')]),
        Expanded(child: ReaderAnalyticsTabs(source: 'reader_companion_screen',
          service: analytics, child: const TabBarView(children: [
            Center(child: Text('First')), Center(child: Text('Second')),
          ]))),
      ])))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Two'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Second'), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(adapter.events.where((e) => e.$1 == 'feature_tab').map((e) => e.$2['tab_index']),
      [0, 1, 0]);
    await tester.pumpWidget(const SizedBox());
    analytics.dispose();
  });

  test('fullscreen preserves transparent bars and theme icon contrast', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await SystemUiService.setFullscreen(true);
    await SystemUiService.setFullscreen(false);
    await Future<void>.delayed(Duration.zero);
    expect(calls.where((call) => call.method == 'SystemChrome.setEnabledSystemUIMode')
        .map((call) => call.arguments),
        ['SystemUiMode.immersiveSticky', 'SystemUiMode.edgeToEdge']);
    final overlays = calls.where((call) => call.method == 'SystemChrome.setSystemUIOverlayStyle');
    expect(overlays, isNotEmpty);
    final overlay = overlays.last.arguments as Map<dynamic, dynamic>;
    expect(overlay['statusBarColor'], Colors.transparent.toARGB32());
    expect(overlay['systemNavigationBarColor'], Colors.transparent.toARGB32());
    for (final dark in [false, true]) {
      final style = (dark ? AppTheme.dark() : AppTheme.light()).appBarTheme.systemOverlayStyle!;
      expect(style.statusBarColor, Colors.transparent);
      expect(style.systemNavigationBarColor, Colors.transparent);
      expect(style.systemNavigationBarIconBrightness, dark ? Brightness.light : Brightness.dark);
    }
  });

  setUpAll(() async {
    final icons = await File(
            'C:/dev/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
        .readAsBytes();
    await (FontLoader('MaterialIcons')
          ..addFont(Future.value(ByteData.sublistView(icons))))
        .load();
    for (final name in [
      'WorkSans',
      'Outfit',
      'NotoNaskhArabic',
      'NotoNastaliqUrdu'
    ]) {
      final bytes = await File('assets/fonts/$name.ttf').readAsBytes();
      await (FontLoader(name)
            ..addFont(Future.value(ByteData.sublistView(bytes))))
          .load();
    }
  });
  tearDownAll(() => debugPrint('UX screenshot proofs: ${_preview.path}'));

  Future<_UxController> mount(WidgetTester tester, ReaderLanguage language,
      {bool wide = false, Widget Function(_UxController)? screen}) async {
    SharedPreferences.setMockInitialValues({});
    await tester
        .runAsync(() => ReaderLocalization.instance.setLanguage(language));
    tester.view.physicalSize =
        wide ? const Size(1200, 900) : const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = _UxController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(ReaderLocalizationScope(
        localization: ReaderLocalization.instance,
        child: MaterialApp(
            theme: AppTheme.light(),
            locale: ReaderLocalization.instance.locale,
            supportedLocales: const [Locale('en'), Locale('ur'), Locale('ar')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate
            ],
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(
                        language == ReaderLanguage.english ? 1 : 1.4)),
                child: RepaintBoundary(key: _boundaryKey, child: child!)),
            home: screen?.call(controller) ??
                QuranHomeScreen(controller: controller))));
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('thumbnails open on the current page and preserve user scrolling', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => ReaderLocalization.instance.setLanguage(ReaderLanguage.english));
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final width in [390.0, 1200.0]) {
      tester.view.physicalSize = Size(width, 844);
      for (final page in [1, 274, 548]) {
        final controller = _PageStripUxController(page);
        int? opened;
        Widget screen() => MaterialApp(home: Scaffold(body: ReaderPageStripContent(
          controller: controller, showHandle: false,
          onSelectPage: (number) async { opened = number; },
        )));
        await tester.pumpWidget(screen());
        await tester.pumpAndSettle();
        final selected = find.text('Page $page').hitTestable();
        expect(selected, findsOneWidget, reason: '$width: current page $page must be visible');
        await tester.tap(selected);
        await tester.pumpAndSettle();
        expect(opened, page);
        await tester.drag(find.byType(GridView), Offset(0, page == 1 ? -180 : 180));
        await tester.pumpAndSettle();
        final grid = tester.widget<GridView>(find.byType(GridView));
        final offset = grid.controller!.offset;
        await tester.pumpWidget(screen());
        await tester.pumpAndSettle();
        expect(tester.widget<GridView>(find.byType(GridView)).controller!.offset, offset);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
      }
    }
  });

  testWidgets('system Back returns each worship section to its overview first', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => ReaderLocalization.instance.setLanguage(ReaderLanguage.english));
    final prayer = PrayerReminderService.instance;
    final wasLoaded = prayer.loaded;
    prayer.loaded = true;
    final controller = _UxController();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator,
      home: const Scaffold(body: Text('QA home'))));
    navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => WorshipHubScreen(controller: controller)));
    await tester.pumpAndSettle();
    for (var i = 0; i < 100 && find.text('Namaz & Qaza diary').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    for (final title in ['Namaz & Qaza diary', 'Ramadan mode', 'My Masjid']) {
      final entry = find.text(title);
      await tester.scrollUntilVisible(entry.hitTestable(), 180,
        scrollable: find.byType(Scrollable).first);
      await tester.tap(entry.hitTestable());
      await tester.pumpAndSettle();
      if (title == 'Ramadan mode') {
        final save = find.text('Save Ramadan plan');
        await tester.scrollUntilVisible(save.hitTestable(), 200, scrollable: find.byType(Scrollable).first);
        await tester.tap(save.hitTestable());
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('Choose the first fasting day.').hitTestable(), -250,
          scrollable: find.byType(Scrollable).first);
        expect(find.text('Choose the first fasting day.'), findsOneWidget);
        await tester.scrollUntilVisible(find.byTooltip('Back').hitTestable(), -250,
          scrollable: find.byType(Scrollable).first);
        await tester.tap(find.byTooltip('Back').hitTestable());
        await tester.pumpAndSettle();
        expect(find.text('Choose the first fasting day.'), findsNothing);
        await tester.tap(find.text('Ramadan mode').hitTestable());
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(save.hitTestable(), 200, scrollable: find.byType(Scrollable).first);
        await tester.tap(save.hitTestable());
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('Choose the first fasting day.').hitTestable(), -250,
          scrollable: find.byType(Scrollable).first);
        expect(find.text('Choose the first fasting day.'), findsOneWidget);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(WorshipHubScreen), findsOneWidget,
          reason: 'System Back from $title should stay inside the worship hub');
      expect(find.text('QA home'), findsNothing);
      expect(find.text('Choose the first fasting day.'), findsNothing);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('QA home'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    prayer.loaded = wasLoaded;
  });

  testWidgets('temporary voice dialogs do not reopen recovery but real background recovery remains available', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => ReaderLocalization.instance.setLanguage(ReaderLanguage.english));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final controller = _FullscreenUxController();
    final recovery = ReaderInterruptionService(profileId: ReaderProfileStore.instance.activeId);
    Future<void> checkpoint() => recovery.save(edition: controller.settings.mushafEdition.key,
      page: controller.currentPageNumber, active: true);
    await tester.runAsync(checkpoint);
    await tester.pumpWidget(ReaderLocalizationScope(localization: ReaderLocalization.instance,
      child: MaterialApp(home: QuranReaderScreen(controller: controller))));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    await tester.tap(find.text('Continue reading')); await tester.pumpAndSettle();
    final context = tester.element(find.byType(QuranReaderScreen));
    showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: const Text('Voice setup'), actions: [TextButton(
        onPressed: () => Navigator.pop(context), child: const Text('Close voice setup'))]));
    await tester.pumpAndSettle();
    // An already queued active-page checkpoint may finish while a dialog covers the reader.
    await tester.runAsync(checkpoint);
    await tester.tap(find.text('Close voice setup')); await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1)); await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.runAsync(() async { await Future<void>.delayed(Duration.zero); await checkpoint(); });
    await tester.pump(const Duration(seconds: 1)); await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.runAsync(() async { await Future<void>.delayed(Duration.zero); await checkpoint(); });
    await tester.pump(const Duration(seconds: 1)); await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    await tester.tap(find.text('Close')); await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink()); controller.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets('system Back unlocks reading controls before leaving the reader', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => ReaderLocalization.instance.setLanguage(ReaderLanguage.english));
    final controller = _FullscreenUxController();
    await tester.pumpWidget(ReaderLocalizationScope(localization: ReaderLocalization.instance,
      child: MaterialApp(home: QuranReaderScreen(controller: controller))));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(ReaderAssistScope).first);
    final lock = tester.widget<ReaderAssistScope>(find.byType(ReaderAssistScope).first).controls(context).first as IconButton;
    lock.onPressed!(); await tester.pump();
    expect(find.text('Unlock reading controls'), findsOneWidget);
    await tester.binding.handlePopRoute(); await tester.pumpAndSettle();
    expect(find.text('Unlock reading controls'), findsNothing);
    expect(find.byType(QuranReaderScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink()); controller.dispose();
  });

  testWidgets('tool guide appears once and survives reopening', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => ReaderLocalization.instance.setLanguage(ReaderLanguage.english));
    Widget view() => ReaderLocalizationScope(localization: ReaderLocalization.instance,
      child: const MaterialApp(home: Scaffold(body: ReaderToolHint(title: 'Surah'))));
    await tester.pumpWidget(view()); await tester.pumpAndSettle();
    expect(find.text('Search by name or number, then choose an entry to open it.'), findsOneWidget);
    await tester.tap(find.byTooltip('Got it')); await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(view()); await tester.pumpAndSettle();
    expect(find.text('Search by name or number, then choose an entry to open it.'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('fullscreen scan keeps its top and bottom inside the rounded page frame', (tester) async {
    SharedPreferences.setMockInitialValues({});
    for (final size in [const Size(390, 700), const Size(300, 350)]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(
        width: size.width, height: size.height,
        child: MushafPageWidget(
          page: const QuranPage(number: 345, isLeftPage: false,
            contentType: QuranPageContentType.image,
            assetPath: 'assets/asset_packs/16_line/mobile-app-source/346.webp'),
          settings: const ReaderSettings.defaults().copyWith(fullscreenReading: true),
          showPageNumbers: false,
        ),
      )))));
      await tester.pumpAndSettle();
      final frame = find.descendant(of: find.byType(MushafPageWidget), matching: find.byType(ClipRRect)).first;
      final scan = find.byType(Image);
      expect(scan, findsOneWidget);
      expect(tester.getTopLeft(scan).dy - tester.getTopLeft(frame).dy,
          greaterThanOrEqualTo(8));
      expect(tester.getBottomLeft(frame).dy - tester.getBottomLeft(scan).dy,
          greaterThanOrEqualTo(8));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('reader downloads only the selected edition once without opening packs', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => ReaderLocalization.instance.setLanguage(ReaderLanguage.english));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = _DownloadUxController();
    await tester.pumpWidget(ReaderLocalizationScope(localization: ReaderLocalization.instance,
      child: MaterialApp(theme: AppTheme.light(), home: QuranReaderScreen(controller: controller))));
    await tester.pumpAndSettle();
    final button = find.text('Download');
    await tester.tap(button);
    await tester.tap(button);
    await tester.pump();
    expect(controller.requests, [MushafEdition.lines13]);
    expect(find.textContaining('42%'), findsOneWidget);
    expect(find.text('Before downloading'), findsNothing);
    expect(find.byType(QuranReaderScreen), findsOneWidget);
    controller.done.complete();
    await tester.pumpAndSettle();
    expect(button, findsNothing);
    expect(find.text('Repair'), findsNothing);
    expect(find.text('Available offline'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('fullscreen keeps the page below revealed controls in both orientations', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => ReaderLocalization.instance.setLanguage(ReaderLanguage.english));
    for (final size in [const Size(390, 844), const Size(844, 390)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      final controller = _FullscreenUxController();
      await tester.pumpWidget(ReaderLocalizationScope(localization: ReaderLocalization.instance,
        child: MaterialApp(theme: AppTheme.light(), home: QuranReaderScreen(controller: controller))));
      await tester.pumpAndSettle();
      if (size.width > size.height) {
        await tester.tap(find.byType(MushafPageWidget).first);
        await tester.pump(const Duration(milliseconds: 300));
      }
      final header = find.byType(ReaderAppBar);
      expect(header, findsOneWidget);
      expect(find.descendant(of: header, matching: find.byType(ReaderVoiceControlButton)), findsNothing);
      final page = find.byType(MushafPageWidget).first;
      expect(tester.getTopLeft(page).dy, greaterThanOrEqualTo(tester.getBottomLeft(header).dy));
      expect(tester.getBottomLeft(page).dy, lessThanOrEqualTo(size.height));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      controller.dispose();
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('all reading settings switches and sliders update and reopen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => ReaderLocalization.instance.setLanguage(ReaderLanguage.english));
    var settings = const ReaderSettings.defaults();
    late StateSetter rebuild;
    void update(ReaderSettings next) => rebuild(() => settings = next);
    Widget screen() => ReaderLocalizationScope(localization: ReaderLocalization.instance,
      child: MaterialApp(home: Scaffold(body: StatefulBuilder(builder: (context, setState) {
        rebuild = setState;
        return ReaderSettingsSheet(settings: settings,
          brightnessPreview: const SizedBox(key: ValueKey('brightness-preview'), height: 80),
          availableImageEditions: const [MushafEdition.lines13, MushafEdition.lines16],
          onSelectMushafEdition: (v) => update(settings.copyWith(mushafEdition: v)),
          onToggleFullscreen: (v) => update(settings.copyWith(fullscreenReading: v)),
          onTogglePageNumbers: (v) => update(settings.copyWith(showPageNumbers: v)),
          onToggleCustomBrightness: (v) => update(settings.copyWith(customBrightnessEnabled: v)),
          onBrightnessChanged: (v) => update(settings.copyWith(pageBrightness: v)),
          onToggleNightMode: (v) => update(settings.copyWith(nightMode: v)),
          onTogglePageNightMode: (v) => update(settings.copyWith(pageNightMode: v)),
          onTogglePagePreset: (v) => update(settings.copyWith(pagePresetEnabled: v)),
          onSelectPagePreset: (v) => update(settings.copyWith(pagePreset: v)),
          onTogglePageOverlay: (v) => update(settings.copyWith(pageOverlayEnabled: v)),
          onTogglePageReflection: (v) => update(settings.copyWith(pageReflectionEnabled: v)),
          onToggleLowMemoryMode: (v) => update(settings.copyWith(lowMemoryMode: v)),
          onToggleHifzFocusMode: (v) => update(settings.copyWith(hifzFocusMode: v)),
          onHifzMaskHeightFactorChanged: (v) => update(settings.copyWith(hifzMaskHeightFactor: v)),
          onToggleHifzRevealOnHold: (v) => update(settings.copyWith(hifzRevealOnHold: v)),
        );
      }))));
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    Future<void> toggle(String label) async {
      final tile = find.text(label);
      await tester.scrollUntilVisible(tile, 180, scrollable: find.byType(Scrollable).last);
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }
    Future<void> tab(String label) async {
      await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text(label)));
      await tester.pumpAndSettle();
    }
    await toggle('App dark mode');
    expect(settings.nightMode, isTrue);
    await tab('Reading');
    await tester.tap(find.text('13 lines'));
    await tester.pumpAndSettle();
    expect(settings.mushafEdition, MushafEdition.lines13);
    await toggle('Fullscreen reading');
    await toggle('Page numbers');
    await toggle('Quran page dark mode');
    await toggle('Custom brightness');
    expect(settings.fullscreenReading, isTrue);
    expect(settings.showPageNumbers, isFalse);
    expect(settings.pageNightMode, isTrue);
    expect(settings.customBrightnessEnabled, isTrue);
    expect(find.byKey(const ValueKey('brightness-preview')), findsOneWidget);
    await tester.scrollUntilVisible(find.byType(Slider).hitTestable(), 180, scrollable: find.byType(Scrollable).last);
    await tester.drag(find.byType(Slider), const Offset(-700, 0));
    await tester.pumpAndSettle();
    expect(settings.pageBrightness, .7);
    expect(tester.widget<Slider>(find.byType(Slider)).semanticFormatterCallback!(.7), '70%');
    expect(find.text('Page brightness · 70%'), findsOneWidget);
    await tester.drag(find.byType(Slider), const Offset(700, 0));
    await tester.pumpAndSettle();
    expect(settings.pageBrightness, 1.25);
    expect(find.text('Page brightness · 125%'), findsOneWidget);
    await tab('Advanced');
    await toggle('Hifz focus mode');
    await tester.scrollUntilVisible(find.byType(Slider).hitTestable(), 180, scrollable: find.byType(Scrollable).last);
    await tester.drag(find.byType(Slider), const Offset(700, 0));
    await tester.pumpAndSettle();
    expect(settings.hifzMaskHeightFactor, .7);
    await toggle('Reveal on hold');
    expect(settings.hifzRevealOnHold, isFalse);
    await toggle('Page colour');
    await tester.scrollUntilVisible(find.text('Emerald'), 180, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Emerald'));
    await tester.pumpAndSettle();
    expect(settings.pagePreset, PagePreset.emerald);
    await toggle('Page overlay');
    await toggle('Page reflection');
    await toggle('Use less memory');
    expect(settings.pageOverlayEnabled, isTrue);
    expect(settings.pageReflectionEnabled, isFalse);
    expect(settings.lowMemoryMode, isTrue);
    await tester.runAsync(() => ReaderPreferences().saveSettings(settings));
    final saved = await tester.runAsync(() => ReaderPreferences().loadSettings());
    expect(saved, settings);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    await tab('Reading');
    await tester.scrollUntilVisible(find.byType(Slider).hitTestable(), 180, scrollable: find.byType(Scrollable).last);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 1.25);
    expect(tester.takeException(), isNull);
  });

  for (final language in [
    ReaderLanguage.english,
    ReaderLanguage.urdu,
    ReaderLanguage.arabic
  ]) {
    testWidgets(
        'four clear destinations and grouped settings in ${language.name}',
        (tester) async {
      await mount(tester, language);
      String t(String text) => ReaderLocalization.instance.translate(text);
      expect(find.byType(NavigationDestination), findsNWidgets(4));
      expect(find.byKey(const ValueKey('continue-reading')), findsOneWidget);
      expect(find.text(t('My reading')), findsNothing);
      expect(tester.takeException(), isNull);
      await _capture(tester, 'quran-${language.name}');

      await tester.tap(find.descendant(
          of: find.byType(NavigationBar), matching: find.text(t('Listen'))));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text(t('Repeat & timer')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _capture(tester, 'listen-${language.name}');
      for (final section in ['Repeat & timer', 'Offline', 'Listen']) {
        final target = find.descendant(
            of: find.byType(TabBar), matching: find.text(t(section)));
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
        if (section == 'Repeat & timer')
          expect(find.text(t('Sleep timer')), findsOneWidget);
        if (section == 'Offline')
          expect(find.text(t('Download offline')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      await tester.tap(find.descendant(
          of: find.byType(NavigationBar), matching: find.text(t('Prayer'))));
      await tester.pumpAndSettle();
      expect(find.text(t('Prayer diary & worship')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.descendant(
          of: find.byType(NavigationBar), matching: find.text(t('More'))));
      await tester.pumpAndSettle();
      expect(find.text(t('Study & learning')), findsOneWidget);
      await _capture(tester, 'more-${language.name}');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          0);

      await tester.tap(find.byTooltip(t('Settings')));
      await tester.pumpAndSettle();
      expect(find.text(t('General')), findsOneWidget);
      expect(find.text(t('Page reflection')), findsNothing);
      await tester.ensureVisible(find.text(t('Reading')));
      await tester.tap(find.text(t('Reading')));
      await tester.pumpAndSettle();
      expect(find.text(t('Quran edition')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _capture(tester, 'settings-reading-${language.name}');
      await tester.ensureVisible(find.text(t('Advanced')));
      await tester.tap(find.text(t('Advanced')));
      await tester.pumpAndSettle();
      expect(find.text(t('Hifz focus mode')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('expanded cards keep their state separate from saved scroll offsets',
      (tester) async {
    for (final profiles in [false, true]) {
      final bucket = PageStorageBucket();
      var generation = 0;
      Widget screen(_UxController controller) => PageStorage(
          bucket: bucket,
          child: profiles
              ? QuranGrowthHubScreen(
                  key: ValueKey(generation), controller: controller, initialTab: 4)
              : QuranHomeScreen(
                  key: ValueKey(generation), controller: controller));
      await mount(tester, ReaderLanguage.english, screen: screen);
      final list = find.byKey(PageStorageKey(
          profiles ? 'reading-section-4' : 'main-0-The Holy Quran'));
      final context = tester.element(list);
      bucket.writeState(context, 120.0);
      await tester.pumpWidget(const SizedBox.shrink());
      generation++;
      await mount(tester, ReaderLanguage.english, screen: screen);
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('desktop rail uses the same destinations', (tester) async {
    await mount(tester, ReaderLanguage.english, wide: true);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<NavigationRail>(find.byType(NavigationRail))
            .selectedIndex,
        3);
    expect(find.text('Downloads'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, 'desktop-more');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('short landscape keeps all four destinations usable',
      (tester) async {
    await mount(tester, ReaderLanguage.english);
    tester.view.physicalSize = const Size(900, 414);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, 'landscape-quran');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('reading plans and profiles have their own tabs', (tester) async {
    await mount(tester, ReaderLanguage.english,
        screen: (controller) => QuranGrowthHubScreen(controller: controller));
    expect(find.byType(Tab), findsNWidgets(5));
    expect(find.text('Your progress'), findsOneWidget);
    final plan = find.descendant(
        of: find.byType(TabBar), matching: find.text('Reading plan'));
    await tester.ensureVisible(plan);
    await tester.tap(plan);
    await tester.pumpAndSettle();
    expect(find.text('Choose a reading goal and keep a clear daily pace.'),
        findsOneWidget);
    expect(find.text('Your progress'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('backup puts file selection first and cancel leaves data alone',
      (tester) async {
    final controller = await mount(tester, ReaderLanguage.english,
        screen: (controller) =>
            QuranGrowthHubScreen(controller: controller, initialTab: 4));
    expect(find.text('Save backup'), findsOneWidget);
    expect(find.text('Tajweed mode'), findsNothing);
    await tester.tap(find.text('Restore backup'));
    await tester.pumpAndSettle();
    expect(find.text('Choose backup file'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    final restore = find.widgetWithText(FilledButton, 'Restore backup');
    expect(tester.widget<FilledButton>(restore).onPressed, isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(controller.restoreCalls, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('reader header fits narrow and scaled English Urdu Arabic text', (tester) async {
    for (final language in [ReaderLanguage.english, ReaderLanguage.urdu, ReaderLanguage.arabic]) {
      for (final scale in [1.0, 1.2, 2.0]) {
        for (final portrait in [true, false]) {
        await mount(tester, language, screen: (controller) => Builder(builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: Scaffold(appBar: ReaderAppBar(
            controller: controller, portraitMode: portrait,
            onOpenSearch: () {}, onOpenDashboard: () {}, onOpenGrowthHub: () {},
            onOpenInsights: () {}, onOpenAudio: () {}, onOpenAiStudio: () {},
            onOpenPageStrip: () {}, onOpenCompare: () {}, onOpenKanzulStudy: () {},
            onOpenSettings: () {}, onToggleFullscreen: () {},
            bottom: const PreferredSize(preferredSize: Size.fromHeight(40), child: SizedBox(height: 40)),
          ), body: const SizedBox.shrink()),
        )));
        tester.view.physicalSize = portrait ? const Size(360, 800) : const Size(800, 360);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '${language.name} at $scale text scale, portrait=$portrait');
        expect(find.byType(ReaderFullscreenButton), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    }
  });

  testWidgets('Easy mode keeps essential tools readable in English Urdu and Arabic', (tester) async {
    for (final language in [ReaderLanguage.english, ReaderLanguage.urdu, ReaderLanguage.arabic]) {
      final controller = await mount(tester, language);
      await controller.setEasyMode(true);
      await tester.pumpAndSettle();
      expect(controller.experienceSettings.largerTextMode, isTrue);
      await tester.tap(find.byType(NavigationDestination).at(3));
      await tester.pumpAndSettle();
      String t(String text) => ReaderLocalization.instance.translate(text);
      expect(find.text(t('Reading reminder')), findsOneWidget);
      expect(find.text(t('Family profiles')), findsOneWidget);
      expect(find.text(t('Study & learning')), findsNothing);
      expect(tester.takeException(), isNull);
      await _capture(tester, 'easy-mode-${language.name}');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('Surah revision can be scheduled and marked revised from its own tab', (tester) async {
    final controller = await mount(tester, ReaderLanguage.english,
      screen: (controller) => QuranGrowthHubScreen(controller: controller, initialTab: 2));
    expect(find.text('Surah revision schedule'), findsOneWidget);
    await tester.tap(find.byType(ReaderSearchableDropdown<int>).first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Baqarah');
    await tester.pump();
    await tester.tap(find.text('2. Al-Baqarah'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Schedule revision'));
    await tester.tap(find.text('Schedule revision'));
    await tester.pumpAndSettle();
    expect(controller.surahRevisions.single.chapterId, 2);
    expect(controller.surahRevisions.single.intervalDays, 7);
    await tester.ensureVisible(find.text('Mark revised'));
    await tester.tap(find.text('Mark revised'));
    await tester.pumpAndSettle();
    expect(controller.revisionSaves, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('language selection opens reading without mandatory intro slides', (tester) async {
    for (final language in [
      ReaderLanguage.english,
      ReaderLanguage.urdu,
      ReaderLanguage.arabic
    ]) {
      var completions = 0;
      await mount(tester, language,
          screen: (controller) => StatefulBuilder(builder: (context, setState) =>
            completions > 0 ? const Text('Reader opened') : QuranOnboardingScreen(
              controller: controller, onComplete: () async {
                setState(() => completions++);
              })));
      expect(find.text('Choose your language'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.byType(FilledButton));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pumpAndSettle();
      expect(find.text('Choose your language'), findsNothing);
      expect(completions, 1);
      expect(find.text('Reader opened'), findsOneWidget);
      expect(find.byType(QuranOnboardingScreen), findsNothing);
      expect(tester.takeException(), isNull);
      await _capture(tester, 'onboarding-${language.name}');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}

class _UxController extends ChangeNotifier implements QuranReaderController {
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
  final _service = _UxAudio();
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
    ].contains(name)) return null;
    if (const [#chapters, #reciters].contains(name)) return [];
    if (const [#isPlansPacksEnabled, #isAudioEnabled].contains(name))
      return true;
    if (const [#currentPageNumber].contains(name)) return 1;
    if (const [#audioResumePositionMillis, #readingStreakCount, #totalPagesRead]
        .contains(name)) return 0;
    if (const [#recitationFollowStatus, #adminSyncBaseUrl].contains(name))
      return '';
    if (call.isGetter &&
        (name.toString().startsWith('Symbol("is') ||
            name.toString().startsWith('Symbol("has'))) {
      return false;
    }
    if (call.isMethod) return Future<void>.value();
    return super.noSuchMethod(call);
  }
}

class _UxAudio implements QuranAudioService {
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

class _DownloadUxController extends _FullscreenUxController {
  _DownloadUxController() {
    _settings.value = settings.copyWith(fullscreenReading: false, mushafEdition: MushafEdition.lines13);
  }
  final done = Completer<void>();
  final requests = <MushafEdition>[];
  @override
  bool isMushafEditionStoredOffline(MushafEdition edition) => isOfflinePackDownloaded(edition);
  @override
  bool isOfflinePackDownloaded(MushafEdition edition) => done.isCompleted && requests.contains(edition);
  @override
  bool isOfflinePackDownloading(MushafEdition edition) => false;
  @override
  bool isOfflinePackPaused(MushafEdition edition) => false;
  @override
  double offlinePackProgressForEdition(MushafEdition edition) => 0.42;
  @override
  Future<void> downloadOfflineEditionPack(MushafEdition edition, {bool repair = false}) async {
    expect(repair, isFalse);
    requests.add(edition);
    await done.future;
    notifyListeners();
  }
}

class _FullscreenUxController extends _UxController {
  final _viewport = ValueNotifier<int>(0);
  final _controls = ValueNotifier<bool>(true);
  static const _testPage = QuranPage(number: 1, isLeftPage: false,
      contentType: QuranPageContentType.placeholder);
  _FullscreenUxController() {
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
    if (name == #totalSpreads) return 1;
    if (name == #currentSpread || name == #spreadAt) return const QuranSpread(index: 0,
      rightPage: _testPage, leftPage: QuranPage(number: 2, isLeftPage: true, contentType: QuranPageContentType.placeholder));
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

class _PageStripUxController extends _UxController {
  _PageStripUxController(this.currentPageNumber);
  @override
  final int currentPageNumber;
  @override
  QuranPage pageForNumber(int number, {bool isLeftPage = false}) => QuranPage(number: number,
    isLeftPage: number.isEven, contentType: QuranPageContentType.placeholder);
}


class _UsageAnalyticsAdapter extends ReaderAnalyticsAdapter {
  final events = <(String, Map<String, Object>)>[];
  @override
  Future<void> initialize() async {}
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
  @override
  Future<void> setConsent({required bool analyticsStorage, required bool adStorage,
      required bool adUserData, required bool adPersonalization}) async {}
  @override
  Future<void> resetData() async {}
  @override
  Future<void> logEvent(String name, Map<String, Object> parameters) async {
    events.add((name, Map.of(parameters)));
  }
}
