import 'package:shared_preferences/shared_preferences.dart';
import '../features/quran_reader/data/services/reader_listening_store.dart';
import '../features/quran_reader/presentation/widgets/reader_audio_sheet.dart';
import '../features/quran_reader/presentation/widgets/reader_voice_assistant.dart';
import 'dart:async';
import '../core/services/reader_file_export.dart';
import '../core/services/reader_voice_commands.dart';
import '../features/quran_reader/presentation/screens/reader_together_screen.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/services/system_ui_service.dart';
import '../core/services/reader_review_service.dart';
import '../core/services/reader_home_widget_service.dart';
import '../core/services/reader_update_service.dart';
import '../core/services/reader_analytics_service.dart';
import '../core/services/reader_reminder_service.dart';
import '../core/services/reader_web_surah_navigation.dart';
import '../core/prayer/prayer_reminder_service.dart';
import '../core/storage/reader_preferences.dart';
import '../core/storage/reader_profile_store.dart';
import '../features/quran_reader/data/repositories/quran_reader_repository.dart';
import '../features/quran_reader/data/services/quran_asset_resolver.dart';
import '../features/quran_reader/data/services/quran_audio_service.dart';
import '../features/quran_reader/data/services/quran_admin_config_service.dart';
import '../features/quran_reader/data/services/quran_navigation_data_source.dart';
import '../features/quran_reader/data/services/quran_page_insights_data_source.dart';
import '../features/quran_reader/data/services/quran_remote_content_service.dart';
import '../features/quran_reader/data/services/quran_reader_sync_service.dart';
import '../features/quran_reader/data/services/quran_text_data_source.dart';
import '../features/quran_reader/presentation/controllers/quran_reader_controller.dart';
import '../features/quran_reader/domain/models/reader_settings.dart';
import '../features/quran_reader/presentation/screens/quran_home_screen.dart';
import '../features/quran_reader/presentation/screens/quran_reader_screen.dart';
import '../features/quran_reader/presentation/screens/quran_onboarding_screen.dart';
import '../features/quran_reader/presentation/screens/worship_learning_screen.dart';
import '../features/quran_reader/presentation/widgets/bootstrap_splash.dart';
import '../features/quran_reader/presentation/widgets/reader_reminder_banner.dart';
import '../features/quran_reader/presentation/widgets/reader_motion.dart';
import '../features/quran_reader/presentation/widgets/prayer_reminder_banner.dart';
import 'app_theme.dart';
import 'reader_localization.dart';

class QuranApp extends StatefulWidget {
  const QuranApp({super.key});

  @override
  State<QuranApp> createState() => _QuranAppState();
}

class _QuranAppState extends State<QuranApp> {
  static bool _fontLicensesRegistered = false;
  final _voiceNavigatorKey = GlobalKey<NavigatorState>();
  String? _togetherInvitation=consumeReaderTogetherInvite();
  late final bool _openedFromTogether=_togetherInvitation!=null;
  final _theme = ValueNotifier<ThemeData>(AppTheme.light());
  final _reducedMotion = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    if (!_fontLicensesRegistered) {
      LicenseRegistry.addLicense(() async* {
        const fonts = {
          'Outfit': 'Outfit',
          'WorkSans': 'Work Sans',
          'NotoNastaliqUrdu': 'Noto Nastaliq Urdu',
          'NotoNaskhArabic': 'Noto Naskh Arabic',
        };
        for (final font in fonts.entries) {
          final text = await rootBundle.loadString('assets/fonts/${font.key}-OFL.txt');
          yield LicenseEntryWithLineBreaks([font.value], text);
        }
      });
      _fontLicensesRegistered = true;
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final cache = PaintingBinding.instance.imageCache;
      if (cache.maximumSizeBytes > 48 * 1024 * 1024) {
        cache.maximumSizeBytes = 48 * 1024 * 1024;
      }
      if (cache.maximumSize > 48) cache.maximumSize = 48;
    }
    unawaited(ReaderAnalyticsService.instance.initialize());
  }

  @override
  void dispose() {
    _theme.dispose();
    _reducedMotion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final initialRoute=_openedFromTogether?'/':null;
    final localization = ReaderLocalization.instance;
    return ReaderLocalizationScope(
      localization: localization,
      child: AnimatedBuilder(
        animation: Listenable.merge([localization, ReaderProfileStore.instance]),
        builder: (context, _) => FutureBuilder<void>(
          future: ReaderProfileStore.instance.load(),
          builder: (context, profiles) {
            if (profiles.hasError) {
              return MaterialApp(initialRoute:initialRoute,home: Scaffold(body: Center(child: Text(tr(context, 'Local profiles could not be loaded. Restart the app to retry.')))));
            }
            if (profiles.connectionState != ConnectionState.done) {
              return MaterialApp(initialRoute:initialRoute,home: const BootstrapSplash(nightMode: false));
            }
            final profileId = ReaderProfileStore.instance.activeId;
            final webSurahNavigation = createReaderWebSurahNavigation(profileId);
            return MaterialApp(
          key: ValueKey(profileId),
          navigatorKey: _voiceNavigatorKey,
          initialRoute:initialRoute,
          title: tr(context, 'Quran Pak 16 Line: Dual Page'),
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: ThemeMode.light,
          navigatorObservers: [ReaderAnalyticsObserver(), if (webSurahNavigation != null) webSurahNavigation,
            if (ReaderHomeWidgetService.supported) ReaderHomeWidgetService.navigationFor(profileId),
            worshipLearningObserverFor(profileId)],
          locale: localization.locale,
          supportedLocales: const [Locale('en'), Locale('ur'), Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) => ValueListenableBuilder<ThemeData>(
            valueListenable: _theme,
            builder: (context, theme, _) => ValueListenableBuilder<bool>(
              valueListenable: _reducedMotion,
              builder: (context, reducedMotion, _) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  disableAnimations: MediaQuery.disableAnimationsOf(context) || reducedMotion,
                ),
                child: Theme(data: theme, child: Directionality(
            textDirection: localization.textDirection,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ReaderVoiceAssistant(navigatorKey: _voiceNavigatorKey, child: child!),
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    ReaderReminderBanner(),
                    PrayerReminderBanner(),
                  ]),
                ),
              ],
            ),
          )),
              ),
            ),
          ),
          home: _AppBootstrap(profileId: profileId, webSurahNavigation: webSurahNavigation, theme: _theme, reducedMotion: _reducedMotion,
            initialTogetherInvitation:_togetherInvitation,onTogetherInvitationConsumed:()=>_togetherInvitation=null),
        );
          },
        ),
      ),
    );
  }
}

class _AppBootstrap extends StatefulWidget {
  const _AppBootstrap({required this.profileId, this.webSurahNavigation, required this.theme, required this.reducedMotion,this.initialTogetherInvitation,this.onTogetherInvitationConsumed});
  final String profileId;
  final ReaderWebSurahNavigation? webSurahNavigation;
  final String? initialTogetherInvitation;
  final VoidCallback? onTogetherInvitationConsumed;
  final ValueNotifier<ThemeData> theme;
  final ValueNotifier<bool> reducedMotion;

  @override
  State<_AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<_AppBootstrap>
    with WidgetsBindingObserver {
  late final QuranReaderController _controller;
  late String? _togetherInvitation=widget.initialTogetherInvitation;
  bool _openingTogether=false;
  late final ReaderPreferences _preferences;
  late final ReaderReviewService _reviewService;
  late final ReaderUpdateService _updateService;
  late final ReaderHomeWidgetService _readingWidget;
  bool _readingWidgetReady = false;
  bool _widgetOpenPending = false;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _updateNotice;
  late Future<_BootstrapPrefs> _bootstrapPrefsFuture;
  late Future<void> _bootstrapFuture;
  bool _showOnboarding = false;
  Timer? _whatsNewTimer;
  static const _whatsNewRevision = 'search-listening-download-tools-v1';
  String get _whatsNewKey => ReaderProfileStore.keyFor('reader.whatsNew', widget.profileId);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ReaderLocalization.instance.addListener(_refreshReminderLanguage);
    _preferences = ReaderPreferences(profileId: widget.profileId);
    final adminConfigService = QuranAdminConfigService(
      preferences: _preferences,
    );
    final repository = QuranReaderRepository(
      assetResolver: QuranAssetResolver(),
      navigationDataSource: QuranNavigationDataSource(),
      textDataSource: QuranTextDataSource(),
      pageInsightsDataSource: QuranPageInsightsDataSource(),
      adminConfigService: adminConfigService,
      remoteContentService: QuranRemoteContentService(),
      preferences: _preferences,
    );
    _controller = QuranReaderController(
      repository: repository,
      audioService: QuranAudioService(),
      readerSyncService: QuranReaderSyncService(),
      preferences: _preferences,
    );
    _readingWidget = ReaderHomeWidgetService(
      snapshot: () => {
        'chapter': ReaderLocalization.instance.locale.languageCode == 'en'
            ? _controller.currentChapterSummary?.nameSimple ?? ''
            : _controller.currentChapterSummary?.nameArabic ?? '',
        'page': _controller.currentPageNumber,
        'edition': tr(context, _controller.settings.mushafEdition.label),
        'language': ReaderLocalization.instance.locale.languageCode,
      }, onOpenReader: _openWidgetReader);
    _controller.pageListenable.addListener(_scheduleReadingWidget);
    _controller.settingsListenable.addListener(_scheduleReadingWidget);
    ReaderLocalization.instance.addListener(_scheduleReadingWidget);
    _controller.settingsListenable.addListener(_refreshAppTheme);
    _controller.experienceListenable.addListener(_refreshAppTheme);
    _refreshAppTheme();
    _updateService = ReaderUpdateService(
      canPrompt: () => mounted && !_showOnboarding &&
          (ModalRoute.of(context)?.isCurrent ?? false) &&
          !_controller.audioState.isPlaying &&
          !_controller.audioState.isLoading &&
          !_controller.audioState.isBuffering &&
          !PrayerReminderService.instance.playing,
      onDownloaded: _showUpdateReady,
    );
    _reviewService = ReaderReviewService(
      canPrompt: () => mounted && !_showOnboarding &&
          !_updateService.blocksReview &&
          (ModalRoute.of(context)?.isCurrent ?? false) &&
          !_controller.audioState.isPlaying &&
          !_controller.audioState.isLoading &&
          !_controller.audioState.isBuffering &&
          !PrayerReminderService.instance.playing,
    );
    _bootstrapPrefsFuture = _loadBootstrapPrefs();
    _bootstrapFuture = _bootstrap();
    _bindWebSurahNavigation();
  }

  void _refreshAppTheme() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final settings = _controller.settings;
      final experience = _controller.experienceSettings;
      widget.reducedMotion.value = experience.reducedMotion;
      widget.theme.value = settings.nightMode
          ? AppTheme.dark(highContrast: experience.highContrastMode, largerText: experience.largerTextMode)
          : AppTheme.light(highContrast: experience.highContrastMode, largerText: experience.largerTextMode);
    });
  }

  void _scheduleReadingWidget() {
    if (mounted && _readingWidgetReady) _readingWidget.scheduleUpdate();
  }

  Future<bool> _openWidgetReader() async {
    if (!mounted) return false;
    if (_showOnboarding) { _widgetOpenPending = true; return true; }
    return ReaderHomeWidgetService.navigationFor(widget.profileId).openReader(
      (_) => QuranReaderScreen(controller: _controller));
  }

  void _bindWebSurahNavigation() {
    unawaited(_bootstrapFuture.then<void>((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _readingWidgetReady = true;
        unawaited(_readingWidget.start());
      });
    }, onError: (Object error, StackTrace stack) { /* The bootstrap error UI handles retries. */ }));
    widget.webSurahNavigation?.bind(
      owner: this,
      controller: _controller,
      readyFuture: _bootstrapFuture,
      openReader: () {
        if (!mounted) return;
        unawaited(Navigator.of(context).push<void>(buildReaderPageRoute<void>(
          settings: readerWebSurahRouteSettings,
          builder: (_) => QuranReaderScreen(controller: _controller),
        )));
      },
    );
  }

  Future<_BootstrapPrefs> _loadBootstrapPrefs() async {
    await ReaderLocalization.instance.loadForProfile(widget.profileId);
    try {
      final settings = await _preferences.loadSettings();
      final onboardingSeen = await _preferences.loadOnboardingSeen();
      _showOnboarding = !onboardingSeen;
      return _BootstrapPrefs(
        nightMode: settings.nightMode,
        showOnboarding: !onboardingSeen,
      );
    } catch (_) {
      return const _BootstrapPrefs(
        nightMode: false,
        showOnboarding: false,
      );
    }
  }

  Future<void> _bootstrap() async {
    await SystemUiService.allowReaderOrientations();
    final prefs = await _bootstrapPrefsFuture;
    if (!mounted) return;
    await ReaderReminderService.instance.switchLocalProfile(widget.profileId);
    await ReaderReminderService.instance.initialize();
    if (!mounted) return;
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    await ReaderReminderService.instance.setAppActive(
      lifecycleState == null || lifecycleState == AppLifecycleState.resumed,
    );
    if (!mounted) {
      await ReaderReminderService.instance.setAppActive(false);
      return;
    }
    _showOnboarding = prefs.showOnboarding;
    await _controller.initialize();
    if (mounted && !_showOnboarding) {
      _updateService.start();
      _reviewService.start();
      _whatsNewTimer?.cancel();
      _whatsNewTimer = Timer(const Duration(seconds: 5), () => unawaited(_showWhatsNew()));
    }
    if (mounted) unawaited(_initializePrayerReminders());
  }

  Future<void> _showWhatsNew() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || _showOnboarding || prefs.getString(_whatsNewKey) == _whatsNewRevision ||
          !(ModalRoute.of(context)?.isCurrent ?? false) || _controller.audioState.isPlaying ||
          _controller.audioState.isLoading || _controller.audioState.isBuffering ||
          _updateService.blocksReview || PrayerReminderService.instance.playing ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) { return; }
      await showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true,
        builder: (sheet) => SafeArea(child: SingleChildScrollView(padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr(sheet, "What's new"), style: Theme.of(sheet).textTheme.headlineSmall),
            const SizedBox(height: 16),
            for (final item in const [
              (Icons.search, 'Search with alternate spellings and reuse recent searches.'),
              (Icons.headphones, 'Choose Surah or Sipara, with clearer playback and offline controls.'),
              (Icons.download_done, 'Repair downloads and manage temporary storage separately.'),
              (Icons.accessibility_new, 'Choose reading or listening at setup. Use fullscreen for focused reading.'),
            ]) ListTile(contentPadding: EdgeInsets.zero, leading: Icon(item.$1), title: Text(tr(sheet, item.$2))),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.pop(sheet), child: Text(tr(sheet, 'Done'))),
          ]))));
      await prefs.setString(_whatsNewKey, _whatsNewRevision);
    } catch (_) { /* An optional update guide must not block reading. */ }
  }

  Future<void> _initializePrayerReminders() async {
    final prayers = PrayerReminderService.instance;
    try {
      await prayers.switchProfile(widget.profileId, baseUrl: _controller.adminSyncBaseUrl);
      if (!mounted) return;
      prayers.beforeAudio = () async { await ReaderVoiceCommands.stopActive(); await _controller.pauseAudio(); };
      prayers.setAppActive(WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);
      _refreshPrayerLanguage();
    } catch (_) { /* Prayer setup must not prevent Quran reading. */ }
  }

  void _refreshPrayerLanguage() {
    final prayers = PrayerReminderService.instance;
    if (!prayers.loaded || prayers.busy) return;
    final code = ReaderLocalization.instance.locale.languageCode;
    final language = const ['en', 'ur', 'ar'].contains(code) ? code : 'en';
    if (prayers.settings.language != language) {
      unawaited(prayers.updateSettings(prayers.settings.copyWith(language: language)));
    }
  }

  Future<void> _completeOnboarding() async {
    await _preferences.saveOnboardingSeen(true);
    bool listenFirst = false;
    final listening = ReaderListeningStore(profileId: widget.profileId);
    try { await listening.load(); listenFirst = listening.audioFirst == true; }
    catch (_) { /* Use reading if the optional listening preference cannot be loaded. */ }
    finally { listening.dispose(); }
    try { await (await SharedPreferences.getInstance()).setString(_whatsNewKey, _whatsNewRevision); }
    catch (_) { /* Continue setup if optional guide storage is unavailable. */ }
    if (!mounted) {
      return;
    }
    setState(() {
      _showOnboarding = false;
    });
    _updateService.start();
    _reviewService.start();
    if (_widgetOpenPending) {
      _widgetOpenPending = false;
      unawaited(_openWidgetReader());
    } else if (_togetherInvitation == null) {
      unawaited(Navigator.of(context).push<void>(buildReaderPageRoute<void>(
        builder: (_) => listenFirst ? QuranAudioScreen(controller: _controller) : QuranReaderScreen(controller: _controller),
      )));
    }
  }

  void _showUpdateReady() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _updateNotice != null || !_updateService.state.downloaded ||
          (WidgetsBinding.instance.lifecycleState != null &&
           WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)) {
        return;
      }
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger == null) return;
      final (message, action) = switch (ReaderLocalization.instance.locale.languageCode) {
        'ur' => ('اپ ڈیٹ ڈاؤن لوڈ ہو گئی ہے۔ مکمل کرنے کے لیے ایپ دوبارہ شروع کریں۔', 'دوبارہ شروع کریں'),
        'ar' => ('تم تنزيل التحديث. أعد تشغيل التطبيق لإكماله.', 'إعادة التشغيل'),
        _ => ('Update downloaded. Restart the app to finish.', 'Restart'),
      };
      late final ScaffoldFeatureController<SnackBar, SnackBarClosedReason> notice;
      notice = messenger.showSnackBar(SnackBar(
        duration: const Duration(days: 1),
        content: Text(message),
        action: SnackBarAction(label: action, onPressed: () {
          _updateNotice = null;
          unawaited(_updateService.completeUpdate());
        }),
      ));
      _updateNotice = notice;
      unawaited(notice.closed.then((_) {
        if (identical(_updateNotice, notice)) _updateNotice = null;
      }));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _refreshReminderLanguage() {
    unawaited(ReaderReminderService.instance.refreshSchedule());
    _refreshPrayerLanguage();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    PrayerReminderService.instance.setAppActive(state == AppLifecycleState.resumed);
    unawaited(ReaderReminderService.instance.setAppActive(
      state == AppLifecycleState.resumed,
    ));
    if (state == AppLifecycleState.resumed) {
      unawaited(_controller.refreshDownloadPolicy());
    }
  }

  @override
  void dispose() {
    _whatsNewTimer?.cancel();
    _readingWidget.dispose();
    _controller.pageListenable.removeListener(_scheduleReadingWidget);
    _controller.settingsListenable.removeListener(_scheduleReadingWidget);
    ReaderLocalization.instance.removeListener(_scheduleReadingWidget);
    _updateService.dispose();
    _updateNotice = null;
    _reviewService.dispose();
    widget.webSurahNavigation?.unbind(this);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(ReaderReminderService.instance.setAppActive(false));
    PrayerReminderService.instance.setAppActive(false);
    PrayerReminderService.instance.beforeAudio = null;
    ReaderLocalization.instance.removeListener(_refreshReminderLanguage);
    _controller.settingsListenable.removeListener(_refreshAppTheme);
    _controller.experienceListenable.removeListener(_refreshAppTheme);
    _controller.dispose();
    SystemUiService.restoreDefaultUi();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_BootstrapPrefs>(
      future: _bootstrapPrefsFuture,
      builder: (context, snapshot) {
        final prefs = snapshot.data;
        if (prefs == null) {
          return const BootstrapSplash(nightMode: false);
        }

        return FutureBuilder<void>(
          future: _bootstrapFuture,
          builder: (context, bootstrapSnapshot) {
            if (bootstrapSnapshot.connectionState != ConnectionState.done) {
              return BootstrapSplash(nightMode: prefs.nightMode);
            }

            if (bootstrapSnapshot.hasError) {
              return Scaffold(
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.error_outline_rounded, size: 56),
                          const SizedBox(height: 16),
                          Text(
                            tr(context, 'Unable to prepare the reader.'),
                            style: Theme.of(context).textTheme.headlineSmall,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            tr(context, 'Your saved reading data is kept. Retry to open the reader.'),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: () => setState(() {
                              _bootstrapFuture = _bootstrap();
                              _bindWebSurahNavigation();
                            }),
                            child: Text(tr(context, 'Retry')),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }

            if (_showOnboarding) {
              return QuranOnboardingScreen(
                controller: _controller,
                onComplete: _completeOnboarding,
              );
            }

            if(_togetherInvitation!=null && !_openingTogether) {
              _openingTogether=true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if(!mounted) return;
                final invitation=_togetherInvitation; _togetherInvitation=null;
                widget.onTogetherInvitationConsumed?.call();
                unawaited(Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>ReaderTogetherScreen(
                  controller:_controller,invitation:invitation))));
              });
            }
            return QuranHomeScreen(controller: _controller);
          },
        );
      },
    );
  }
}

class _BootstrapPrefs {
  const _BootstrapPrefs({
    required this.nightMode,
    required this.showOnboarding,
  });

  final bool nightMode;
  final bool showOnboarding;
}
