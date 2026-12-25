import '../../../../core/services/reader_search_matcher.dart';
import '../../../../core/services/reader_spoken_guide.dart';
import '../../data/services/reader_listening_store.dart';
import 'reader_listening_tools_screen.dart';
import 'dart:async';
import '../../../../core/services/reader_voice_commands.dart';
import '../../../../core/prayer/prayer_reminder_service.dart';
import '../../../../core/storage/reader_profile_store.dart';
import '../../../../core/worship/worship_store.dart';
import 'worship_learning_screen.dart';
import 'reader_companion_screen.dart';
import 'reader_mushaf_tools_screen.dart';
import 'reader_practice_screen.dart';
import 'reader_together_screen.dart';
import 'reader_scan_match_screen.dart';
import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import '../widgets/reader_searchable_dropdown.dart';
import '../widgets/reader_voice_assistant.dart';
import 'package:flutter/material.dart';

import '../../../../app/reader_localization.dart';
import '../../../../app/reader_messages.dart';

import '../../../../app/app_theme.dart';
import '../../../../core/services/reader_web_surah_navigation.dart';
import '../../domain/models/reader_admin_config.dart';
import '../../domain/models/quran_ai_models.dart';
import '../../domain/models/reader_settings.dart';
import '../controllers/quran_reader_controller.dart';
import '../widgets/kanzul_iman_study_sheet.dart';
import '../widgets/jump_to_page_dialog.dart';
import '../widgets/reader_audio_sheet.dart';
import '../widgets/reader_compare_sheet.dart';
import '../widgets/reader_dashboard_sheet.dart';
import '../widgets/reader_insights_sheet.dart';
import '../widgets/reader_motion.dart';
import '../widgets/reader_page_strip_sheet.dart';
import '../widgets/bootstrap_splash.dart';
import 'quran_ai_studio_screen.dart';
import 'quran_asset_packs_screen.dart';
import 'quran_bookmarks_screen.dart';
import 'quran_growth_hub_screen.dart';
import 'quran_reader_screen.dart';
import 'quran_search_screen.dart';
import 'quran_settings_screen.dart';
import 'quran_study_screen.dart';
import 'reader_utilities_screen.dart';
import 'prayer_settings_screen.dart';
import 'worship_hub_screen.dart';
import '../widgets/home/home_daily_cards.dart';
import '../widgets/home/home_sections.dart';

class QuranHomeScreen extends StatefulWidget {
  const QuranHomeScreen({
    super.key,
    required this.controller,
    this.clock,
  });

  final QuranReaderController controller;

  /// Supplies "now" to the daily cards. Null (the real clock) outside tests.
  final HomeClock? clock;

  @override
  State<QuranHomeScreen> createState() => _QuranHomeScreenState();
}

class _QuranHomeScreenState extends State<QuranHomeScreen> {
  QuranReaderController get controller => widget.controller;
  HomeClock? get clock => widget.clock;
  int _tab = 0;
  final _visited = <int>{0};
  late final _listening = ReaderListeningStore(profileId: ReaderProfileStore.instance.activeId);
  Future<void> _loadListening() async {
    try { await _listening.load(); if (mounted) setState(() {}); } catch (_) { /* Settings can be retried in listening tools. */ }
  }
  Future<void> _openListeningTools({int tab = 0}) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => ReaderListeningToolsScreen(controller: controller, initialTab: tab)));
    if (mounted) await _loadListening();
  }
  Future<void> _listenCurrent() async {
    await ReaderSpokenGuide.stopActive();
    if (!mounted || !controller.isAudioEnabled) return;
    final route = _openAudioPage(context);
    try { await controller.playCurrentSurah(); } catch (_) { /* Playback errors remain visible in audio controls. */ }
    await route;
  }
  Future<void> _resumeListening() async {
    if (!controller.isAudioEnabled) return;
    await ReaderSpokenGuide.stopActive();
    if (!mounted) return;
    final route = _openAudioPage(context);
    try {
      if (!controller.audioState.isPlaying) await controller.playSelectedSurah();
    } catch (_) { /* The audio screen reports playback errors. */ }
    await route;
  }
  late final ReaderVoiceHandler _voiceNavigation = _handleVoiceIntent;
  bool _canListen() => !PrayerReminderService.instance.playing;
  @override
  void initState() {
    super.initState();
    controller.audioListenable.addListener(_stopVoiceDuringAudio);
    unawaited(_loadListening());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ReaderVoiceCommands.canListen = _canListen;
        ReaderVoiceCommands.navigation.value = _voiceNavigation;
      }
    });
  }
  void _stopVoiceDuringAudio() {
    final audio = controller.audioState;
    if (audio.isPlaying || audio.isLoading || audio.isBuffering || PrayerReminderService.instance.playing) {
      unawaited(ReaderSpokenGuide.stopActive());
    }
  }
  @override
  void dispose() {
    controller.audioListenable.removeListener(_stopVoiceDuringAudio);
    _listening.dispose();
    if (identical(ReaderVoiceCommands.navigation.value, _voiceNavigation)) {
      ReaderVoiceCommands.canListen = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (identical(ReaderVoiceCommands.navigation.value, _voiceNavigation)) ReaderVoiceCommands.navigation.value = null;
      });
      unawaited(ReaderVoiceCommands.stopActive());
    }
    super.dispose();
  }
  bool _launchVoiceRoute(Future<dynamic> route) {
    unawaited(route.then<void>((_) {}, onError: (Object _, StackTrace __) {}));
    return true;
  }
  Future<bool> _openVoicePage(int page) async {
    if (await ReaderVoiceCommands.dispatchReader(ReaderVoiceIntent(ReaderVoiceCommand.page, number: page))) return true;
    if (!mounted) return false;
    await controller.jumpToPage(page);
    if (!mounted) return false;
    return _launchVoiceRoute(_openReader(context));
  }
  Future<bool> _handleVoiceIntent(ReaderVoiceIntent intent) async {
    if (!mounted || controller.isLoading || PrayerReminderService.instance.playing) return false;
    if (await ReaderVoiceCommands.dispatchReader(intent)) return true;
    if (!mounted) return false;
    switch (intent.command) {
      case ReaderVoiceCommand.next:
      case ReaderVoiceCommand.previous:
      case ReaderVoiceCommand.bookmark:
        return false;
      case ReaderVoiceCommand.stop:
        await ReaderVoiceCommands.stopActive(); return true;
      case ReaderVoiceCommand.back:
        if (Navigator.of(context).canPop()) return Navigator.of(context).maybePop();
        if (_tab != 0) { _selectTab(0); return true; }
        return false;
      case ReaderVoiceCommand.home:
        Navigator.of(context).popUntil((route) => route.isFirst);
        _selectTab(0); return true;
      case ReaderVoiceCommand.dark:
      case ReaderVoiceCommand.light:
        await controller.toggleNightMode(intent.command == ReaderVoiceCommand.dark); return true;
      case ReaderVoiceCommand.page:
        final page = intent.number;
        if (page == null || page < 1 || page > controller.totalPages) return false;
        return _openVoicePage(page);
      case ReaderVoiceCommand.surah:
        final query = intent.target ?? '';
        String nameKey(String name) => ReaderVoiceCommands.normalize(name).replaceAll(' ', '');
        final key = nameKey(query);
        const aliases = {'yaseen': 36, 'yasin': 36, 'یسین': 36, 'یاسین': 36, 'یس': 36,
          'rahman': 55, 'الرحمن': 55, 'fatiha': 1, 'فاتحه': 1, 'ikhlas': 112, 'اخلاص': 112};
        for (final surah in controller.surahEntries) {
          if (intent.number == surah.id || aliases[key] == surah.id ||
              [surah.nameSimple, surah.nameComplex, surah.nameArabic].any((name) => nameKey(name) == key)) {
            return _openVoicePage(controller.navigationPageForSurahEntry(surah));
          }
        }
        final matches = ReaderSearchMatcher.rank(controller.surahEntries,query,(s) => [s.nameSimple,s.nameComplex,s.nameArabic]);
        if (matches.isEmpty || query.trim().isEmpty) return false;
        if (matches.length > 1) {
          final first = ReaderSearchMatcher.score(query,[matches[0].nameSimple,matches[0].nameArabic]);
          final second = ReaderSearchMatcher.score(query,[matches[1].nameSimple,matches[1].nameArabic]);
          if (first <= second) return false;
        }
        return _openVoicePage(controller.navigationPageForSurahEntry(matches.first));
      case ReaderVoiceCommand.juz:
        for (final juz in controller.juzEntries) {
          if (juz.number == intent.number) return _openVoicePage(controller.navigationPageForJuzEntry(juz));
        }
        return false;
      case ReaderVoiceCommand.openFeature:
        break;
    }
    final target = intent.target;
    if (!mounted) return false;
    if (target == 'currentLocation') return _launchVoiceRoute(Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => PrayerSettingsScreen(baseUrl: controller.adminSyncBaseUrl, requestLocation: true))));
    if (target == 'audio') { Navigator.of(context).popUntil((route)=>route.isFirst); _selectTab(1); return true; }
    if (const ['playAudio', 'pauseAudio', 'stopAudio', 'seekBack', 'seekForward', 'selectReciter', 'listenJuz', 'replayAudio', 'nextReciter', 'playSurah'].contains(target)) {
      if (!controller.isAudioEnabled) return false;
      await ReaderSpokenGuide.stopActive();
      if (!mounted) return false;
      switch (target) {
        case 'seekBack':
        case 'seekForward':
          final audio = controller.audioState;
          if (audio.durationMillis <= 0) return false;
          final targetPosition = (audio.positionMillis + (target == 'seekBack' ? -10000 : 10000)).clamp(0,audio.durationMillis);
          await controller.seekAudio(targetPosition / audio.durationMillis); return true;
        case 'listenJuz':
          if (_tab == 1) return false;
          if (intent.number == null || intent.number! < 1 || intent.number! > 30) return false;
          await controller.playSelectedJuz(intent.number!); return true;
        case 'selectReciter':
          final matches = ReaderSearchMatcher.rank(controller.reciters,intent.query ?? '',
            (reciter) => [reciter.name]);
          if (matches.isEmpty || (intent.query ?? '').trim().isEmpty) return false;
          final ranked = matches.map((r) => (r,ReaderSearchMatcher.score(intent.query!,[r.name]))).toList();
          if (ranked.length > 1 && ranked[0].$2 == ranked[1].$2) return false;
          await controller.selectReciter(matches.first); return true;
        case 'pauseAudio': await controller.pauseAudio(); return true;
        case 'stopAudio': await controller.stopAudio(); return true;
        case 'playAudio': await controller.playSelectedSurah(); return true;
        case 'replayAudio':
          final audio = controller.audioState;
          if (audio.currentChapterId == null || audio.selectedReciter == null) return false;
          await controller.playAudioBookmark(chapterId: audio.currentChapterId!, reciterId: audio.selectedReciter!.id, positionMillis: 0); return true;
        case 'nextReciter':
          if (controller.reciters.isEmpty) return false;
          final index = controller.reciters.indexWhere((r) => r.id == controller.audioState.selectedReciter?.id);
          await controller.selectReciter(controller.reciters[(index + 1) % controller.reciters.length]);
          await controller.playSelectedSurah(); return true;
        case 'playSurah':
          String key(String text) => ReaderVoiceCommands.normalize(text).replaceAll(' ', '');
          final query = key(intent.query ?? '');
          const aliases = {'yasin': 36, 'yaseen': 36, 'یاسین': 36, 'یس': 36, 'یسین': 36, 'fatiha': 1, 'فاتحه': 1, 'rahman': 55, 'ikhlas': 112, 'اخلاص': 112};
          final exact = controller.chapters.where((chapter) => aliases[query] == chapter.id || query == '${chapter.id}' ||
              [chapter.nameSimple, chapter.nameArabic].any((name) => key(name) == query)).toList();
          int? selectedId;
          if (exact.length == 1) {
            selectedId = exact.single.id;
          } else {
            final matches = ReaderSearchMatcher.rank(controller.chapters, intent.query ?? '',
              (chapter) => ['${chapter.id}', chapter.nameSimple, chapter.nameArabic, chapter.translatedName]);
            if (matches.isEmpty || !mounted) return false;
            selectedId = await ReaderSearchableDropdown.showOptions<int>(context,
              title: tr(context, 'Which Surah did you mean?'), items: [for (final chapter in matches.take(3))
                DropdownMenuItem(value: chapter.id, child: Text('${chapter.id}. ${ReaderMessages.of(context).surahName(simple: chapter.nameSimple, arabic: chapter.nameArabic)}'))]);
          }
          if (selectedId == null || !mounted) return false;
          final selected = controller.chapters.where((chapter) => chapter.id == selectedId);
          if (selected.length != 1) return false;
          await controller.selectAudioChapter(selected.single);
          if (!mounted) return false;
          await controller.playSelectedSurah();
          return true;
      }
    }

    if (target == 'edition') {
      final spoken = ReaderVoiceCommands.normalize(intent.query ?? '');
      final query = spoken.contains('kanzul') || spoken.contains('کنز') || spoken.contains('کنز') ? 'kanzul' : RegExp(r'\d+').firstMatch(spoken)?.group(0) ?? spoken;
      final matches = _homeEditions.where((e) =>
        query == 'kanzul' ? e == MushafEdition.kanzulIman : e.label.startsWith('$query ')).toList();
      if (matches.length != 1) return false;
      await _chooseEdition(matches.single); return controller.settings.mushafEdition == matches.single;
    }
    final featureActions = <String, Future<dynamic> Function()>{
      'listeningTools': () => _openListeningTools(),
      'audioBookmarks': () => _openListeningTools(tab: 1),
      'reader': () => _openReader(context),
      'surahs': () => _openSearchPage(context, title: tr(context, 'Surah'), initialTab: 0),
      'juzs': () => _openSearchPage(context, title: tr(context, 'Juz'), initialTab: 1),
      'bookmarks': () => _openBookmarksPage(context),
      'settings': () => _openSettingsPage(context),
      if (controller.isAudioEnabled) 'audio': () => _openAudioPage(context),
      'prayers': () => _openPrayerSettings(context),
      'worship': () => Navigator.of(context).push<void>(buildReaderPageRoute<void>(builder: (_) => WorshipHubScreen(controller: controller))),
      for (final tab in const {'azkar': 0, 'children': 1, 'namazGuide': 2}.entries)
        tab.key: () => Navigator.of(context).push<void>(buildReaderPageRoute<void>(builder: (_) => WorshipLearningScreen(
          store: WorshipStore(profileId: ReaderProfileStore.instance.activeId), initialTab: tab.value,
          onPlaySurah: controller.isAudioEnabled ? (id) async {
            for (final chapter in controller.chapters) {
              if (chapter.id == id) { await controller.selectAudioChapter(chapter); await controller.playSelectedSurah(); return; }
            }
          } : null,
          onStopAudio: controller.pauseAudio,
          onReadSurah: (id) async {
            for (final surah in controller.surahEntries) {
              if (surah.id == id) { await _openVoicePage(controller.navigationPageForSurahEntry(surah)); return; }
            }
          },
        ))),
      'learning': () => _openLearning(context),
      'study': () => Navigator.of(context).push<void>(buildReaderPageRoute<void>(builder: (_) => const QuranStudyScreen())),
      'tajweed': () => _openUtilities(context, initialTab: 1),
      if (controller.isInsightsEnabled) 'insights': () => _openInsightsPage(context),
      if (controller.isAiStudioEnabled) 'ai': () => _openAiStudioPage(context),
      if (controller.isPlansPacksEnabled) ...{
        'downloads': () => _openAssetPacksPage(context),
        'plans': () => _openGrowthHubPage(context, initialTab: 1),
        'hifz': () => _openGrowthHubPage(context, initialTab: 2),
        'reminders': () => _openGrowthHubPage(context, initialTab: 3),
        'profiles': () => _openGrowthHubPage(context, initialTab: 4),
        'backup': () => _openGrowthHubPage(context, initialTab: 4),
      },
      'history': () => _openUtilities(context),
      'audioDownloads': () => _openUtilities(context, initialTab: 2),
      'summary': () => _openDashboardPage(context),
      if (controller.isPageStripEnabled) 'thumbnails': () => _openPageStripPage(context),
      if (controller.isCompareEnabled) 'compare': () => _openComparePage(context),
      if (controller.isKanzulStudyEnabled) 'kanzul': () => _openKanzulStudyPage(context),
      for (final tab in const {'travel': 0, 'progress': 1, 'collections': 2, 'family': 3}.entries)
        tab.key: () => Navigator.of(context).push<void>(buildReaderPageRoute<void>(builder: (_) => ReaderCompanionScreen(controller: controller, initialTab: tab.value))),
      'mushafTools': () => Navigator.of(context).push<void>(buildReaderPageRoute<void>(builder: (_) => ReaderMushafToolsScreen(controller: controller))),
      'practice': () => Navigator.of(context).push<void>(buildReaderPageRoute<void>(builder: (_) => ReaderPracticeScreen(controller: controller))),
      'together': () => Navigator.of(context).push<void>(buildReaderPageRoute<void>(builder: (_) => ReaderTogetherScreen(controller: controller))),
      'scanMatch': () => Navigator.of(context).push<void>(buildReaderPageRoute<void>(builder: (_) => ReaderScanMatchScreen(controller: controller))),
    };
    if (!mounted) return false;
    if (target == 'more') {
      Navigator.of(context).popUntil((route) => route.isFirst); _selectTab(3); return true;
    }
    final action = featureActions[target];
    return action != null && _launchVoiceRoute(action());
  }
  void _selectTab(int index) {
    setState(() { _tab = index; _visited.add(index); });
    if (index == 0) unawaited(_loadListening());
  }

  Future<void> _openReaderAtPage(BuildContext context, int page) async {
    await controller.jumpToPage(page);
    if (context.mounted) {
      await _openReader(context);
    }
  }

  Future<void> _openReader(
    BuildContext context, {
    QuranReaderInitialAction action = QuranReaderInitialAction.none,
  }) {
    return Navigator.of(context).push(
      buildReaderPageRoute<void>(
        settings: readerWebSurahRouteSettings,
        builder: (context) => QuranReaderScreen(
          controller: controller,
          initialAction: action,
        ),
      ),
    );
  }

  Future<void> _openSearchPage(
    BuildContext context, {
    required String title,
    required int initialTab,
  }) async {
    final page = await Navigator.of(context).push<int>(
      buildReaderPageRoute<int>(
        builder: (context) => QuranSearchScreen(
          title: title,
          initialTab: initialTab,
          nightMode: controller.settings.nightMode,
          showTabs: false,
          surahs: controller.surahEntries,
          juzs: controller.juzEntries,
          surahPageResolver: controller.navigationPageForSurahEntry,
          juzPageResolver: controller.navigationPageForJuzEntry,
          surahSearch: controller.searchSurahs,
          juzSearch: controller.searchJuzs,
        ),
      ),
    );
    if (page == null) {
      return;
    }
    await controller.jumpToPage(page);
    if (context.mounted) {
      await _openReader(context);
    }
  }

  Future<void> _openBookmarksPage(BuildContext context) async {
    final page = await Navigator.of(context).push<int>(
      buildReaderPageRoute<int>(
        builder: (context) => QuranBookmarksScreen(controller: controller),
      ),
    );
    if (page == null) {
      return;
    }
    await controller.jumpToPage(page);
    if (context.mounted) {
      await _openReader(context);
    }
  }

  Future<void> _openSettingsPage(BuildContext context) async {
    await Navigator.of(context).push(
      buildReaderPageRoute<void>(
        builder: (context) => QuranSettingsScreen(controller: controller),
      ),
    );
    if (mounted) await _loadListening();
  }

  Future<void> _openDashboardPage(BuildContext context) async {
    final page = await Navigator.of(context).push<int>(
      buildReaderPageRoute<int>(
        builder: (screenContext) => QuranDashboardScreen(
          controller: controller,
          onOpenGrowthHub: () => _openGrowthHubPage(screenContext),
          onOpenSearch: () => _openSearchPage(
            screenContext,
            title: tr(context, 'Search'),
            initialTab: 0,
          ),
          onOpenInsights: () => _openInsightsPage(screenContext),
          onOpenAudio: () => _openAudioPage(screenContext),
          onOpenAiStudio: () => _openAiStudioPage(screenContext),
          onOpenPageStrip: () => _openPageStripPage(screenContext),
          onOpenCompare: () => _openComparePage(screenContext),
          onOpenKanzulStudy: () => _openKanzulStudyPage(screenContext),
          onSelectPage: (pageNumber) async {
            Navigator.of(screenContext).pop(pageNumber);
          },
        ),
      ),
    );
    if (page == null) {
      return;
    }
    await controller.jumpToPage(page);
    if (context.mounted) {
      await _openReader(context);
    }
  }

  Future<void> _openInsightsPage(BuildContext context) async {
    final page = await Navigator.of(context).push<int>(
      buildReaderPageRoute<int>(
        builder: (context) => QuranInsightsScreen(controller: controller),
      ),
    );
    if (page == null) {
      return;
    }
    await controller.jumpToPage(page);
    if (context.mounted) {
      await _openReader(context);
    }
  }

  Future<void> _openAudioPage(BuildContext context) {
    return Navigator.of(context).push(
      buildReaderPageRoute<void>(
        builder: (context) => QuranAudioScreen(controller: controller),
      ),
    );
  }

  Future<void> _openPrayerSettings(BuildContext context) {
    return Navigator.of(context).push(
      buildReaderPageRoute<void>(
        builder: (context) => PrayerSettingsScreen(baseUrl: controller.adminSyncBaseUrl),
      ),
    );
  }

  Future<void> _openPageStripPage(BuildContext context) async {
    final page = await Navigator.of(context).push<int>(
      buildReaderPageRoute<int>(
        builder: (context) => QuranPageStripScreen(controller: controller),
      ),
    );
    if (page == null) {
      return;
    }
    await controller.jumpToPage(page);
    if (context.mounted) {
      await _openReader(context);
    }
  }

  Future<void> _openComparePage(BuildContext context) {
    if (!controller.isCompareEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(context, 'Download at least one more Quran edition to compare pages.'),
          ),
        ),
      );
      return _openAssetPacksPage(context);
    }
    return Navigator.of(context).push(
      buildReaderPageRoute<void>(
        builder: (context) => QuranCompareScreen(controller: controller),
      ),
    );
  }

  Future<void> _openKanzulStudyPage(BuildContext context) {
    if (!controller.isKanzulStudyEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(context, 'Download the Kanzul Iman pack first to open Kanzul study mode.'),
          ),
        ),
      );
      return _openAssetPacksPage(context);
    }
    return Navigator.of(context).push(
      buildReaderPageRoute<void>(
        builder: (context) =>
            QuranKanzulImanStudyScreen(controller: controller),
      ),
    );
  }

  Future<void> _openAiStudioPage(BuildContext context, {QuranAiTool initialTool = QuranAiTool.explainer}) async {
    final page = await Navigator.of(context).push<int>(
      buildReaderPageRoute<int>(
        builder: (context) => QuranAiStudioScreen(controller: controller, initialTool: initialTool),
      ),
    );
    if (page == null) {
      return;
    }
    await controller.jumpToPage(page);
    if (context.mounted) {
      await _openReader(context);
    }
  }

  Future<void> _openPageJumpDialog(BuildContext context) async {
    final page = await showJumpToPageDialog(
      context,
      currentPage: controller.currentPageNumber,
      maxPage: controller.totalPages,
    );
    if (page == null) {
      return;
    }
    await controller.jumpToPage(page);
    if (context.mounted) {
      await _openReader(context);
    }
  }

  Future<void> _openGrowthHubPage(BuildContext context, {int initialTab = 0}) async {
    final page = await Navigator.of(context).push<int>(
      buildReaderPageRoute<int>(
        builder: (context) => QuranGrowthHubScreen(
          controller: controller,
          initialTab: initialTab,
        ),
      ),
    );
    if (page == null) {
      return;
    }
    await controller.jumpToPage(page);
    if (context.mounted) {
      await _openReader(context);
    }
  }

  Future<void> _openAssetPacksPage(BuildContext context) {
    return Navigator.of(context).push(
      buildReaderPageRoute<void>(
        builder: (context) => QuranAssetPacksScreen(controller: controller),
      ),
    );
  }

  Widget _row(BuildContext context, IconData icon, String title, String subtitle, VoidCallback action) {
    return Card(margin: const EdgeInsets.only(bottom: 12), child: ListTile(
      minVerticalPadding: controller.experienceSettings.easyMode ? 24 : 16,
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(tr(context, title)),
      subtitle: subtitle.isEmpty || _tab == 3 ? null : Text(tr(context, subtitle)),
      trailing: const Icon(Icons.chevron_right),
      onTap: ReaderAnalyticsService.instance.action('quran_home_screen.on_tap', action),
    ));
  }

  Widget _page(BuildContext context, String title, List<Widget> children) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900), child: ListView(
      key: PageStorageKey('main-$_tab-$title'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [Text(tr(context, title), style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 20), ...children],
    )),
  );

  Future<void> _openMenu(BuildContext context, String title, List<Widget> children) =>
      Navigator.of(context).push<void>(buildReaderPageRoute<void>(builder: (_) => Scaffold(
        appBar: AppBar(title: Text(tr(context, title))),
        body: Align(alignment: Alignment.topCenter, child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840), child: ListView(
            padding: const EdgeInsets.all(20), children: children))),
      )));

  Future<void> _openLearning(BuildContext context) => _openMenu(context, 'Study & learning', [
    _row(context, Icons.auto_stories_outlined, 'Word study & collections', 'Explore Quran words and topics.',
      () => Navigator.of(context).push<void>(buildReaderPageRoute<void>(builder: (_) => const QuranStudyScreen()))),
    _row(context, Icons.school_outlined, 'Tajweed guide', 'Learn the basics at your own pace.', () => _openUtilities(context, initialTab: 1)),
    if (controller.isInsightsEnabled)
      _row(context, Icons.translate, 'Translation & notes', 'Read the meaning and keep your notes.', () => _openInsightsPage(context)),
    if (controller.isAiStudioEnabled)
      _row(context, Icons.auto_awesome_outlined, 'Study assistant', 'Ask a question about your reading.', () => _openAiStudioPage(context)),
    if (controller.isPageStripEnabled)
      _row(context, Icons.grid_view_outlined, 'Page Thumbnails', 'Find your place visually', () => _openPageStripPage(context)),
    if (controller.isCompareEnabled)
      _row(context, Icons.compare_outlined, 'Compare Editions', 'Study Mushaf pages side by side', () => _openComparePage(context)),
    if (controller.isKanzulStudyEnabled)
      _row(context, Icons.menu_book_outlined, 'Kanzul Iman Study', 'Read with a deeper understanding', () => _openKanzulStudyPage(context)),
  ]);

  Future<void> _openUtilities(BuildContext context, {int initialTab = 0}) => Navigator.of(context).push<void>(
    buildReaderPageRoute<void>(builder: (_) => ReaderUtilitiesScreen(controller: controller, initialTab: initialTab,
      onOpenPage: (page) => _openReaderAtPage(context, page))));

  Set<MushafEdition> get _homeEditions => {
    MushafEdition.lines10, MushafEdition.lines13, MushafEdition.lines14,
    MushafEdition.lines15, MushafEdition.lines16, MushafEdition.lines17,
    MushafEdition.kanzulIman, ...controller.availableImageEditions,
  };

  MushafEdition? _pendingEdition;

  Future<void> _chooseEdition(MushafEdition edition) async {
    if (_pendingEdition == edition) return;
    setState(() => _pendingEdition = edition);
    try {
      await controller.selectMushafEdition(edition);
      if (!mounted || _pendingEdition != edition) return;
      if (controller.settings.mushafEdition != edition) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context,
          'Connect to the internet, or download this Quran edition from Asset Packs for offline reading.'))));
      }
    } finally {
      if (mounted && _pendingEdition == edition) setState(() => _pendingEdition = null);
    }
  }

  Widget _editionChoices(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, children: [
    for (final edition in _homeEditions)
      ChoiceChip(
        label: Text(tr(context, edition.label)),
        avatar: _pendingEdition == edition ? const SizedBox.square(
          dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : null,
        selected: controller.settings.mushafEdition == edition,
        onSelected: ReaderAnalyticsService.instance.change('quran_home_screen.select_mushaf_edition', (selected) {
          if (selected) _chooseEdition(edition);
        }),
      ),
  ]);

  Widget _quran(BuildContext context) {
    final chapter = controller.currentChapterSummary;
    final chapterName = chapter == null ? tr(context, 'The Holy Quran') :
      ReaderMessages.of(context).surahName(simple: chapter.nameSimple, arabic: chapter.nameArabic);
    if (_listening.audioFirst ?? MediaQuery.accessibleNavigationOf(context)) {
      return _page(context, 'The Holy Quran', [
        Text(tr(context, 'Listening home'), style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 20),
        for (final action in <(String, IconData, VoidCallback?)>[
          if (controller.isAudioEnabled) ('Listen', Icons.headphones_rounded, _listenCurrent),
          if (controller.isAudioEnabled) ('Choose Surah', Icons.menu_book_outlined, () => _selectTab(1)),
          if (controller.isAudioEnabled) ('Resume listening', Icons.play_arrow_rounded, controller.hasActiveAudioSelection ? _resumeListening : null),
          ('Continue reading', Icons.auto_stories_outlined, () => _openReader(context)),
          ('Listening & accessibility', Icons.accessibility_new_rounded, _openListeningTools),
        ]) Padding(padding: const EdgeInsets.only(bottom: 16), child: FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60)),
          onPressed: action.$3, icon: Icon(action.$2), label: Text(tr(context, action.$1)))),
        Text(tr(context, 'Quran edition'), style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        _editionChoices(context),
      ]);
    }
    return _page(context, 'The Holy Quran', [
      Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(container: true, button: true, label: tr(context, 'Continue reading'), child: InkWell(
            onTap: ReaderAnalyticsService.instance.action('quran_home_screen.open_reader', () => _openReader(context)),
            borderRadius: BorderRadius.circular(AppRadii.md),
            child: Row(children: [const HomeLogoBadge(), const SizedBox(width: 16), Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Text(chapterName, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text('${tr(context, controller.settings.mushafEdition.label)} · ${tr(context, 'Page ${controller.currentPageNumber}')}')],
          ))]))),
          const SizedBox(height: 16),
          Text(tr(context, 'Quran edition'), style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          _editionChoices(context),
          const SizedBox(height: 20),
          FilledButton.icon(key: const ValueKey('continue-reading'),
            onPressed: ReaderAnalyticsService.instance.action('quran_home_screen.open_reader_2', () => _openReader(context)), icon: const Icon(Icons.play_arrow_rounded),
            label: Text(tr(context, 'Continue reading'))),
        ],
      ))),
      const SizedBox(height: 16),
      LayoutBuilder(builder: (context, constraints) {
        final actions = <(IconData, String, VoidCallback)>[
          (Icons.menu_book_outlined, 'Surah', () => _openSearchPage(context, title: tr(context, 'Surah Index'), initialTab: 0)),
          (Icons.layers_outlined, 'Juz', () => _openSearchPage(context, title: tr(context, 'Juz Index'), initialTab: 1)),
          (Icons.bookmark_border, 'Saved', () => _openBookmarksPage(context)),
          (Icons.pin_outlined, 'Go to page', () => _openPageJumpDialog(context)),
        ];
        final width = (constraints.maxWidth - 12) / 2;
        return Wrap(spacing: 12, runSpacing: 12, children: [for (final action in actions)
          SizedBox(width: width, child: Card(child: InkWell(
            borderRadius: BorderRadius.circular(20), onTap: ReaderAnalyticsService.instance.action('quran_home_screen.on_tap_2', action.$3),
            child: ConstrainedBox(constraints: BoxConstraints(minHeight: controller.experienceSettings.easyMode ? 140 : 112),
              child: Padding(padding: const EdgeInsets.all(16), child: Column(mainAxisAlignment: MainAxisAlignment.center,
                children: [Icon(action.$1, size: 28, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 12), Text(tr(context, action.$2), textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleSmall)])),
            ),
          ))),
        ]);
      }),
      const SizedBox(height: 12),
      if (ReaderAnalyticsService.instance.supported)
        AnimatedBuilder(animation: ReaderAnalyticsService.instance, builder: (context, _) {
          final analytics = ReaderAnalyticsService.instance;
          if (analytics.hasChoice) return const SizedBox.shrink();
          return Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr(context, 'Optional app analytics'), style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Text(tr(context, 'Share screen, button and feature usage with Google Firebase to improve the app. No private content or personalized ads. You can turn this off anytime.')),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                TextButton(onPressed: analytics.busy ? null : () => analytics.setEnabled(false),
                  child: Text(tr(context, 'Not now'))),
                FilledButton(onPressed: analytics.busy ? null : () => analytics.setEnabled(true),
                  child: Text(tr(context, 'Allow analytics'))),
              ]),
            ])));
        }),
      if (!controller.experienceSettings.easyMode) ExpansionTile(key: const PageStorageKey('home-daily-ayah'), title: Text(tr(context, 'Ayah of the day')),
        children: [HomeAyahOfDayCard(controller: controller, clock: clock,
          onReadInMushaf: (page) => _openReaderAtPage(context, page))]),
    ]);
  }

  Widget _prayer(BuildContext context) => _page(context, 'Prayer', [
    HomeNextPrayerCard(clock: clock,
      onOpenSettings: () => _openPrayerSettings(context)),
    const SizedBox(height: 16),
    _row(context, Icons.notifications_active_outlined, 'Namaz & Azan', 'Prayer times and Azan reminders', () => _openPrayerSettings(context)),
    _row(context, Icons.mosque_outlined, 'Prayer diary & worship', 'Prayer diary, Ramadan, Masjid and daily learning.',
      () => Navigator.of(context).push<void>(buildReaderPageRoute<void>(builder: (_) => WorshipHubScreen(controller: controller)))),
  ]);

  Widget _more(BuildContext context) => _page(context, 'More', [
    if (controller.experienceSettings.easyMode) ...[
      _row(context, Icons.notifications_outlined, 'Reading reminder', '', () => _openGrowthHubPage(context, initialTab: 3)),
      _row(context, Icons.people_outline, 'Family profiles', '', () => _openGrowthHubPage(context, initialTab: 4)),
      _row(context, Icons.event_repeat_outlined, 'Surah revision schedule', '', () => _openGrowthHubPage(context, initialTab: 2)),
      _row(context, Icons.timer_outlined, 'Reading time', '', () => _openGrowthHubPage(context)),
      _row(context, Icons.settings_outlined, 'Settings', '', () => _openSettingsPage(context)),
    ] else ...[
    if (controller.isPlansPacksEnabled)
      _row(context, Icons.flag_outlined, 'My reading', 'Goals, progress, memorisation and backup.', () => _openGrowthHubPage(context)),
    _row(context, Icons.school_outlined, 'Study & learning', 'Tajweed, translations and Quran study.', () => _openLearning(context)),
    _row(context, Icons.history, 'Reading history', 'Return to a page you read before.', () => _openUtilities(context)),
    if (controller.isPlansPacksEnabled)
      _row(context, Icons.download_outlined, 'Downloads', 'Quran editions and offline audio.', () => _openMenu(context, 'Downloads', [
        _row(context, Icons.menu_book_outlined, 'Quran editions', 'Download Quran pages for offline reading.', () => _openAssetPacksPage(context)),
        _row(context, Icons.headphones_outlined, 'Audio downloads', 'Manage downloaded recitations.', () => _openUtilities(context, initialTab: 2)),
      ])),
    _row(context, Icons.dashboard_outlined, 'Reading summary', 'Your reading at a glance', () => _openDashboardPage(context)),
    _row(context, Icons.accessibility_new_rounded, 'Listening & accessibility', 'Spoken guide, audio bookmarks and checks.', _openListeningTools),
    _row(context, Icons.settings_outlined, 'Settings', 'Language, reading preferences and accessibility.', () => _openSettingsPage(context)),
    if (controller.adminAnnouncements.where((item) => item.active).toList(growable: false).isNotEmpty) _AnnouncementsCard(announcements: controller.adminAnnouncements.where((item) => item.active).toList(growable: false)),
    HomeRatingPrompt(controller: controller, clock: clock),
    ],
  ]);

  @override
  Widget build(BuildContext context) => ReaderAnalyticsScreen(name: const ['home_quran', 'home_listen', 'home_prayer', 'home_more'][_tab], child:  AnimatedBuilder(
    animation: Listenable.merge([controller.pageListenable, controller.settingsListenable,
      controller.contentListenable, controller.experienceListenable, controller.loadingListenable]),
    builder: (context, _) {
      final settings = controller.settings;
      final experience = controller.experienceSettings;
      return Theme(data: settings.nightMode
          ? AppTheme.dark(highContrast: experience.highContrastMode, largerText: experience.largerTextMode)
          : AppTheme.light(highContrast: experience.highContrastMode, largerText: experience.largerTextMode),
        child: Builder(builder: (context) {
          if (controller.isLoading) return BootstrapSplash(nightMode: settings.nightMode);
          final localization = ReaderLocalizationScope.of(context);
          final wide = MediaQuery.sizeOf(context).width >= 840 && MediaQuery.sizeOf(context).height >= 500;
          final labels = ['Quran', 'Listen', 'Prayer', 'More'];
          const icons = [Icons.menu_book_outlined, Icons.headphones_outlined, Icons.mosque_outlined, Icons.apps_outlined];
          final body = IndexedStack(index: _tab, children: [
            for (var index = 0; index < 4; index++)
              if (!_visited.contains(index)) const SizedBox.shrink()
              else switch (index) {
                0 => _quran(context),
                1 => controller.isAudioEnabled
                  ? ReaderAudioContent(controller: controller, showHandle: false, voiceActive: _tab == 1, surahOnly: true)
                  : Center(child: Text(tr(context, 'Recitation is not available right now.'))),
                2 => _prayer(context),
                _ => _more(context),
              },
          ]);
          return PopScope(canPop: _tab == 0, onPopInvokedWithResult: (didPop, result) {
            if (!didPop && _tab != 0) _selectTab(0);
          }, child: Scaffold(
            appBar: AppBar(title: Text(tr(context, 'Quran Pak 16 Line: Dual Page'),
              maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
              actions: [
                  const ReaderVoiceControlButton(),
                  IconButton(
                    tooltip: tr(context, settings.nightMode ? 'Use light app theme' : 'Use dark app theme'),
                    icon: Icon(settings.nightMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
                    onPressed: ReaderAnalyticsService.instance.action('quran_home_screen.toggle_night_mode', () => controller.toggleNightMode(!settings.nightMode))),
                  IconButton(
                    tooltip: tr(context, 'Interface language'),
                    icon: const Icon(Icons.language_outlined),
                    onPressed: ReaderAnalyticsService.instance.action('quran_home_screen.language', () async {
                      final language = await ReaderSearchableDropdown.showOptions<ReaderLanguage>(
                        context,
                        selected: localization.language,
                        title: tr(context, 'Interface language'),
                        items: [for (final language in ReaderLanguage.values.where((language) => language != ReaderLanguage.romanUrdu))
                      DropdownMenuItem<ReaderLanguage>(
                        value: language,
                        child: Text(language.label,
                          locale: Locale(switch (language) {
                            ReaderLanguage.urdu => 'ur', ReaderLanguage.arabic => 'ar', _ => 'en'}),
                          textDirection: language == ReaderLanguage.urdu || language == ReaderLanguage.arabic
                              ? TextDirection.rtl : TextDirection.ltr,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.8, letterSpacing: 0))),
                    ],
                      );
                      if (language == null || !context.mounted) return;
                      try {
                        await localization.setLanguage(language);
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(tr(context, 'Unable to save interface language.'))));
                        }
                      }
                    }),
                  ),
                IconButton(tooltip: tr(context, 'Settings'), icon: const Icon(Icons.settings_outlined),
                onPressed: ReaderAnalyticsService.instance.action('quran_home_screen.open_settings_page', () => _openSettingsPage(context)))]),
            bottomNavigationBar: wide ? null : SafeArea(top: false, child: NavigationBar(
              selectedIndex: _tab, onDestinationSelected: ReaderAnalyticsService.instance.change('quran_home_screen.select_tab', _selectTab),
              height: 80, labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: [for (var i = 0; i < labels.length; i++)
                NavigationDestination(icon: Icon(icons[i]), label: tr(context, labels[i]))],
            )),
            body: SafeArea(child: Row(children: [
              if (wide) NavigationRail(selectedIndex: _tab, onDestinationSelected: ReaderAnalyticsService.instance.change('quran_home_screen.select_tab_2', _selectTab),
                labelType: NavigationRailLabelType.all,
                destinations: [for (var i = 0; i < labels.length; i++)
                  NavigationRailDestination(icon: Icon(icons[i]), label: Text(tr(context, labels[i])))]),
              Expanded(child: Stack(children: [const Positioned.fill(child: IgnorePointer(child: _HomeAura())),
                Positioned.fill(child: body)])),
            ])),
          ));
        }),
      );
    },
  ));
}

class _HomeAura extends StatelessWidget {
  const _HomeAura();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final decor = AppDecor.of(context);
    Widget glow(Color color, double size) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ),
      ),
    );
    return Stack(
      children: [
        PositionedDirectional(
          top: -170,
          start: -130,
          child: glow(
            theme.colorScheme.primary.withValues(alpha: dark ? 0.22 : 0.13),
            460,
          ),
        ),
        PositionedDirectional(
          top: -120,
          end: -150,
          child: glow(decor.gold.withValues(alpha: dark ? 0.12 : 0.26), 400),
        ),
      ],
    );
  }
}

class _AnnouncementsCard extends StatelessWidget {
  const _AnnouncementsCard({
    required this.announcements,
  });

  final List<ReaderAdminAnnouncement> announcements;

  String _formatDate(String isoValue) {
    final parsed = DateTime.tryParse(isoValue);
    if (parsed == null) {
      return '';
    }
    final local = parsed.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '${local.year}-$month-$day';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.7)),
        boxShadow: AppDecor.of(context).cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(context, 'Announcements'),
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          ...announcements.map((announcement) {
            final dateLabel = _formatDate(announcement.publishAtIso);
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: theme.dividerColor.withValues(alpha: 0.6),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr(context, announcement.title),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (dateLabel.isNotEmpty)
                        Text(
                          tr(context, dateLabel),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                  if (announcement.body.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      tr(context, announcement.body),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: AppTheme.scriptLineHeight(1.35),
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
