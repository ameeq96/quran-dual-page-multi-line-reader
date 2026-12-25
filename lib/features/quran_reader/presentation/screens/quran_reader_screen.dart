import '../models/reader_audio_state.dart';
import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import '../widgets/reader_searchable_dropdown.dart';
import 'dart:async';
import '../../../../core/services/reader_voice_commands.dart';
import '../../../../core/storage/reader_profile_store.dart';
import '../../../../core/prayer/prayer_reminder_service.dart';
import '../../data/services/reader_interruption_service.dart';
import '../../data/services/reader_offline_audit_service.dart';
import '../../data/services/reader_page_pin_store.dart';
import '../widgets/reader_interruption_sheet.dart';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../../app/reader_localization.dart';
import '../../../../app/reader_messages.dart';

import '../../../../app/app_theme.dart';
import '../../../../core/services/system_ui_service.dart';
import '../../../../core/services/reader_volume_navigation.dart';
import '../../../../core/services/reader_home_widget_service.dart';
import '../../data/services/reader_page_report_service.dart';
import '../../domain/models/reader_settings.dart';
import '../../domain/models/quran_page.dart';
import '../controllers/quran_reader_controller.dart';
import '../widgets/bootstrap_splash.dart';
import '../widgets/dual_page_spread.dart';
import '../widgets/jump_to_page_dialog.dart';
import '../widgets/kanzul_iman_study_sheet.dart';
import '../widgets/reader_audio_sheet.dart';
import '../widgets/reader_app_bar.dart';
import '../widgets/reader_bottom_dock.dart';
import '../widgets/reader_compare_sheet.dart';
import '../widgets/reader_dashboard_sheet.dart';
import '../widgets/reader_insights_sheet.dart';
import '../widgets/reader_motion.dart';
import '../widgets/reader_page_strip_sheet.dart';
import '../widgets/reader_zoom_viewport.dart';
import '../widgets/reader_hifz_line_mask.dart';
import '../widgets/quran_page_image_provider.dart';
import '../widgets/single_page_reader.dart';
import '../widgets/mushaf_page_widget.dart';
import '../widgets/placeholder_quran_page.dart';
import '../widgets/reader_page_pin_overlay.dart';
import 'quran_ai_studio_screen.dart';
import 'quran_asset_packs_screen.dart';
import 'quran_bookmarks_screen.dart';
import 'quran_growth_hub_screen.dart';
import 'quran_search_screen.dart';
import 'quran_settings_screen.dart';

enum QuranReaderInitialAction {
  none,
  openSurahIndex,
  openJuzIndex,
  openPageJump,
  openBookmarks,
  openSettings,
  openDashboard,
  openInsights,
  openAudio,
  openAiStudio,
  openPageStrip,
  openCompare,
  openKanzulStudy,
}

class QuranReaderScreen extends StatefulWidget {
  const QuranReaderScreen({
    super.key,
    required this.controller,
    this.initialAction = QuranReaderInitialAction.none,
  });

  final QuranReaderController controller;
  final QuranReaderInitialAction initialAction;

  @override
  State<QuranReaderScreen> createState() => _QuranReaderScreenState();
}

class _QuranReaderScreenState extends State<QuranReaderScreen> {
  late final PageController _spreadController;
  late final PageController _pageController;
  late int _lastKnownSpreadIndex;
  late int _lastKnownPageViewIndex;
  Timer? _prefetchTimer;
  Timer? _deferredPrefetchTimer;
  int? _lastPrefetchedPageNumber;
  bool? _lastPrefetchedLowMemoryMode;
  bool? _lastPrefetchedPreferImageMode;
  String? _lastWebPrefetchKey;
  final GlobalKey _readerViewportKey = GlobalKey();
  bool _initialActionHandled = false;
  bool _pageHifzMode = false;
  bool _touchLocked = false;
  final ValueNotifier<bool> _portraitZoomNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _landscapeZoomNotifier = ValueNotifier<bool>(false);
  Timer? _landscapeControlsTimer;
  bool _landscapeControlsRevealed = false;
  bool? _lastPortraitOrientation;
  bool _changingFullscreen = false;

  final _voice=ReaderVoiceCommands();
  late final _assistProfile=ReaderProfileStore.instance.activeId;
  late final _interruption=ReaderInterruptionService(profileId:_assistProfile);
  bool _voiceBusy=false,_recovering=false,_wasReadingActive=false;
  bool _recoveryNeedsCheck=true;
  int _assistReset=0;
  bool get _assistActive=>mounted && ReaderProfileStore.instance.activeId==_assistProfile;
  void _stopVoiceForAudio() {
    if(_voice.listening && (widget.controller.audioState.isPlaying || widget.controller.audioState.isLoading ||
        widget.controller.audioState.isBuffering || PrayerReminderService.instance.playing)) unawaited(_voice.stop());
  }
  void _assistProfileChanged() { if(!_assistActive) unawaited(_voice.stop()); }
  late final ReaderVoiceHandler _sharedVoiceHandler = _handleSharedVoice;
  Future<bool> _handleSharedVoice(ReaderVoiceIntent intent) async {
    if (!mounted || !_assistActive || ModalRoute.of(context)?.isCurrent != true) return false;
    if (intent.command == ReaderVoiceCommand.openFeature && intent.target == 'reader') return true;
    if (intent.command == ReaderVoiceCommand.openFeature && intent.target == 'fullscreen') {
      await _toggleReaderFullscreen(); return true;
    }
    if (intent.command == ReaderVoiceCommand.page) {
      final page = intent.number;
      if (_voiceBusy || page == null || page < 1 || page > widget.controller.totalPages) return false;
      _voiceBusy = true;
      try { await widget.controller.jumpToPage(page); return true; }
      finally { _voiceBusy = false; }
    }
    if (![ReaderVoiceCommand.next, ReaderVoiceCommand.previous, ReaderVoiceCommand.bookmark].contains(intent.command)) return false;
    if (_voiceBusy || widget.controller.audioState.isPlaying || PrayerReminderService.instance.playing) return false;
    await _voiceCommand(intent.command); return true;
  }
  Future<void> _turnAccessiblePage(bool forward) async {
    if (_voiceBusy || !_assistActive) return;
    _voiceBusy = true;
    try {
      final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
      if (forward) {
        if (landscape) { await widget.controller.nextSpread(); } else { await widget.controller.nextPage(); }
      } else {
        if (landscape) { await widget.controller.previousSpread(); } else { await widget.controller.previousPage(); }
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'Unable to change page. Please try again.'))));
    } finally { _voiceBusy = false; }
  }

  Widget _accessibleReaderControls(bool portrait) => ValueListenableBuilder<int>(
    valueListenable: widget.controller.pageListenable,
    builder: (context, _, __) {
      final controller = widget.controller;
      final canPrevious = portrait ? controller.currentPageNumber > 1 : controller.currentSpreadIndex > 0;
      final canNext = portrait ? controller.currentPageNumber < controller.totalPages : controller.currentSpreadIndex < controller.totalSpreads - 1;
      return Material(color: Theme.of(context).colorScheme.surface,
        child: DecoratedBox(decoration: BoxDecoration(border: Border(top: BorderSide(
          color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .5)))),
        child: SafeArea(top: false,
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: Row(children: [
          IconButton.filledTonal(tooltip: tr(context, 'Previous page'),
            style: IconButton.styleFrom(fixedSize: const Size(56, 56),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: canPrevious ? () => _turnAccessiblePage(false) : null,
            icon: const Icon(Icons.navigate_before_rounded)),
          const SizedBox(width: 12),
          Expanded(child: FilledButton.icon(onPressed: controller.isAudioEnabled ? _openAudioSheet : null,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 56),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            icon: const Icon(Icons.headphones_rounded), label: Text(tr(context, 'Listen'), maxLines: 1, overflow: TextOverflow.ellipsis))),
          const SizedBox(width: 12),
          IconButton.filledTonal(tooltip: tr(context, 'Next page'),
            style: IconButton.styleFrom(fixedSize: const Size(56, 56),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: canNext ? () => _turnAccessiblePage(true) : null,
            icon: const Icon(Icons.navigate_next_rounded)),
        ])))),
      );
    },
  );

  Future<void> _toggleVoice() async {
    final shared = ReaderVoiceCommands.toggleAssistant;
    if (shared != null) { await shared(); return; }
    if(_voice.listening) { await _voice.stop(); return; }
    if(!_assistActive || widget.controller.audioState.isPlaying || PrayerReminderService.instance.playing) return;
    final allowed=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text(tr(context,'Hands-free reading')),
      content:Text(tr(context,'Say “next page”, “previous page” or “bookmark” in your app language. Uses on-device recognition only. The microphone stops when you leave or audio starts.')),
      actions:[TextButton(onPressed:ReaderAnalyticsService.instance.action('quran_reader_screen.on_pressed', ()=>Navigator.pop(context,false)),child:Text(tr(context,'Cancel'))),
        FilledButton(onPressed:ReaderAnalyticsService.instance.action('quran_reader_screen.on_pressed_2', ()=>Navigator.pop(context,true)),child:Text(tr(context,'Enable microphone')))]));
    if(allowed!=true || !_assistActive) return;
    final language=ReaderLocalization.instance.locale.languageCode;
    await _voice.start(language=='ur'?'ur-PK':language=='ar'?'ar-SA':'en-US',(command)=>unawaited(_voiceCommand(command)));
    if(mounted && _voice.error!=null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr(context,_voice.error!))));
  }
  Future<void> _voiceCommand(ReaderVoiceCommand command) async {
    if(_voiceBusy || !_assistActive || ModalRoute.of(context)?.isCurrent!=true ||
        WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed || widget.controller.audioState.isPlaying || PrayerReminderService.instance.playing) return;
    _voiceBusy=true;
    try {
      final landscape=MediaQuery.orientationOf(context)==Orientation.landscape;
      switch(command) {
        case ReaderVoiceCommand.next: if(landscape) { await widget.controller.nextSpread(); } else { await widget.controller.nextPage(); }
        case ReaderVoiceCommand.previous: if(landscape) { await widget.controller.previousSpread(); } else { await widget.controller.previousPage(); }
        case ReaderVoiceCommand.bookmark: await widget.controller.addBookmark();
        default: await ReaderVoiceCommands.navigation.value?.call(ReaderVoiceIntent(command));
      }
    } catch(_) { /* A failed voice command must not prevent manual reading. */ }
    finally { _voiceBusy=false; }
  }
  Timer? _checkpointTimer;
  String? _checkpointPage;
  void _queueRecoveryCheckpoint() {
    if (_recovering || !_assistActive || ModalRoute.of(context)?.isCurrent != true) return;
    final page = '${widget.controller.settings.mushafEdition.key}:${widget.controller.currentPageNumber}';
    if (_checkpointPage == page) return;
    _checkpointPage = page;
    _checkpointTimer?.cancel();
    _checkpointTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted && _assistActive && ModalRoute.of(context)?.isCurrent == true && !_recovering) {
        unawaited(_rememberInterruption(active: true));
      } else {
        _checkpointPage = null;
      }
    });
  }
  Future<void> _rememberInterruption({bool active = false}) async {
    if(!_assistActive || !widget.controller.settings.preferImageMode) return;
    try { await _interruption.save(edition:widget.controller.settings.mushafEdition.key,page:widget.controller.currentPageNumber, active: active); }
    catch(_) { /* Local recovery storage must not block backgrounding or closing. */ }
  }
  Future<void> _offerRecovery() async {
    if(_recovering || !_assistActive || !widget.controller.settings.preferImageMode) return;
    _recovering=true;
    final edition=widget.controller.settings.mushafEdition;
    final page=widget.controller.currentPageNumber;
    try {
      if(!await _interruption.shouldOffer(edition:edition.key,page:page)) return;
      final pins=await ReaderPagePinStore(profileId:_assistProfile,edition:edition.key,page:page,
        activeProfileId:()=>ReaderProfileStore.instance.activeId).load();
      final source=widget.controller.pageForNumber(page).assetPath;
      final bytes=source==null?null:await ReaderOfflineAuditService().localBytes(source);
      final crop=bytes==null?null:await ReaderInterruptionSheet.savedMarkerCrop(bytes,pins);
      if(!_assistActive || ModalRoute.of(context)?.isCurrent!=true || widget.controller.currentPageNumber!=page ||
          widget.controller.settings.mushafEdition!=edition) return;
      await _interruption.acknowledge();
      final resume=await showModalBottomSheet<bool>(context:context,isScrollControlled:true,showDragHandle:true,
        builder:(_)=>ReaderInterruptionSheet(page:page,crop:crop));
      if(resume==true && mounted) setState(()=>_assistReset++);
    } catch(_) { /* Recovery is optional; the original reader stays available. */ }
    finally { _recovering=false; }
  }

  final _readingWatch = Stopwatch();
  DateTime? _readingStartedAt;
  Timer? _readingSessionTimer;

  void _flushReadingSession({bool restart = false, QuranReaderController? controller}) {
    if (!_readingWatch.isRunning) return;
    final started = _readingStartedAt!;
    final elapsed = _readingWatch.elapsed;
    _readingWatch.stop();
    _readingWatch.reset();
    if (restart) {
      _readingStartedAt = DateTime.now();
      _readingWatch.start();
    }
    if (elapsed > Duration.zero && elapsed <= const Duration(days: 1)) {
      unawaited((controller ?? widget.controller).recordReadingTime(started, elapsed));
    }
  }

  final Object _awakeOwner = Object();
  bool? _lastAwakeRequest;
  void _syncReaderAwake(bool enabled) {
    if (_lastAwakeRequest == enabled) return;
    _lastAwakeRequest = enabled;
    unawaited(SystemUiService.setReaderAwake(enabled, owner: _awakeOwner));
  }
  void _updateReadingSession() {
    final active = mounted && ModalRoute.of(context)?.isCurrent == true &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        !widget.controller.isLoading;
    _syncReaderAwake(active && widget.controller.settings.keepScreenOn);
    if(_voice.listening && (!active || !_assistActive)) unawaited(_voice.stop());
    _stopVoiceForAudio();
    if(active && !_wasReadingActive && !_recovering && _recoveryNeedsCheck) {
      _recoveryNeedsCheck=false;
      unawaited(_offerRecovery());
    }
    if(!active && _wasReadingActive && !_recovering) unawaited(_rememberInterruption());
    if (active) _queueRecoveryCheckpoint();
    _wasReadingActive=active;
    if (!active) {
      _checkpointPage = null;
      _flushReadingSession();
    } else if (!_readingWatch.isRunning) {
      _readingStartedAt = DateTime.now();
      _readingWatch.start();
    } else if (_readingWatch.elapsed >= const Duration(seconds: 5)) {
      _flushReadingSession(restart: true);
    }
  }

  @override
  void initState() {
    super.initState();
    ReaderVoiceCommands.registerReader(_sharedVoiceHandler);
    widget.controller.audioListenable.addListener(_stopVoiceForAudio);
    ReaderProfileStore.instance.addListener(_assistProfileChanged);
    _readingSessionTimer = Timer.periodic(const Duration(seconds: 1), (_) => _updateReadingSession());
    if (ReaderVolumeNavigation.supported) {
      ReaderVolumeNavigation.channel.setMethodCallHandler((call) async {
        if (call.method == 'shakeBookmark') {
          if (!_assistActive || !_shake || _touchLocked || ModalRoute.of(context)?.isCurrent != true ||
              WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
              widget.controller.isCurrentPageBookmarked) return false;
          await widget.controller.addBookmark();
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'Bookmark saved'))));
          return true;
        }
        if (call.method != 'volumePage') throw MissingPluginException();
        if (!mounted || ModalRoute.of(context)?.isCurrent != true ||
            WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
            widget.controller.audioState.isPlaying ||
            FocusManager.instance.primaryFocus?.context?.widget is EditableText ||
            !ReaderVolumeNavigation.enabled.value) {
          return false;
        }
        try {
          if (call.arguments == true) {
            if (MediaQuery.orientationOf(context) == Orientation.landscape) {
              await widget.controller.nextSpread();
            } else {
              await widget.controller.nextPage();
            }
          } else {
            if (MediaQuery.orientationOf(context) == Orientation.landscape) {
              await widget.controller.previousSpread();
            } else {
              await widget.controller.previousPage();
            }
          }
          return true;
        } catch (_) {
          return false;
        }
      });
      ReaderVolumeNavigation.enabled.addListener(_syncVolumeNavigation);
      unawaited(ReaderVolumeNavigation.load().then((_) {
        if (mounted) _syncVolumeNavigation();
      }).catchError((Object _) {}));
    }
    WidgetsBinding.instance.addObserver(_lifecycleObserver);
    _lastKnownSpreadIndex = widget.controller.currentSpreadIndex;
    _lastKnownPageViewIndex = widget.controller.currentPageViewIndex;
    _spreadController = PageController(
      initialPage: widget.controller.currentSpreadIndex,
      keepPage: false,
    );
    _pageController = PageController(
      initialPage: widget.controller.currentPageViewIndex,
      keepPage: false,
    );
    widget.controller.pageListenable.addListener(_syncViewControllers);
    widget.controller.settingsListenable.addListener(_syncViewControllers);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        if (!kIsWeb) {
          unawaited(SystemUiService.setFullscreen(
            widget.controller.settings.fullscreenReading,
          ));
        }
        _schedulePrefetchNearbyPages(force: true);
        _runInitialActionIfNeeded();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateReadingSession();
    final readingRoute = ModalRoute.of(context);
    if (readingRoute != null) ReaderHomeWidgetService.registerReaderRoute(readingRoute);
    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    if (_lastPortraitOrientation != portrait) {
      _lastPortraitOrientation = portrait;
      _landscapeControlsTimer?.cancel();
      _landscapeControlsRevealed = false;
    }
    if (kIsWeb) {
      _schedulePrefetchNearbyPages();
    }
  }

  late final _ReaderLifecycleObserver _lifecycleObserver =
      _ReaderLifecycleObserver(
    onSavePosition: () {
      final lifecycle=WidgetsBinding.instance.lifecycleState;
      if(lifecycle==AppLifecycleState.paused || lifecycle==AppLifecycleState.hidden ||
          lifecycle==AppLifecycleState.detached) {
        _recoveryNeedsCheck=true;
      }
      _syncReaderAwake(false);
      unawaited(_voice.stop());
      unawaited(_rememberInterruption());
      _wasReadingActive=false;
      _flushReadingSession();
      widget.controller.persistReadingPosition();
    },
  );

  @override
  void didUpdateWidget(covariant QuranReaderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) {
      return;
    }
    oldWidget.controller.audioListenable.removeListener(_stopVoiceForAudio);
    widget.controller.audioListenable.addListener(_stopVoiceForAudio);
    unawaited(_voice.stop());
    _flushReadingSession(controller: oldWidget.controller);
    _lastKnownSpreadIndex = widget.controller.currentSpreadIndex;
    _lastKnownPageViewIndex = widget.controller.currentPageViewIndex;
    oldWidget.controller.pageListenable.removeListener(_syncViewControllers);
    oldWidget.controller.settingsListenable
        .removeListener(_syncViewControllers);
    widget.controller.pageListenable.addListener(_syncViewControllers);
    widget.controller.settingsListenable.addListener(_syncViewControllers);
  }

  void _syncViewControllers() {
    _updateReadingSession();
    if (widget.controller.isLoading) {
      return;
    }

    final targetSpread = widget.controller.currentSpreadIndex;
    if (_spreadController.hasClients &&
        _spreadController.positions.length == 1) {
      final currentSpread = _lastKnownSpreadIndex;
      if (currentSpread != targetSpread) {
        _lastKnownSpreadIndex = targetSpread;
        if ((currentSpread - targetSpread).abs() > 1) {
          _spreadController.jumpToPage(targetSpread);
        } else {
          _spreadController.animateToPage(
            targetSpread,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          );
        }
      }
    }

    final targetPageIndex = widget.controller.currentPageViewIndex;
    if (_pageController.hasClients && _pageController.positions.length == 1) {
      final currentPageIndex = _lastKnownPageViewIndex;
      if (currentPageIndex != targetPageIndex) {
        _lastKnownPageViewIndex = targetPageIndex;
        if ((currentPageIndex - targetPageIndex).abs() > 1) {
          _pageController.jumpToPage(targetPageIndex);
        } else {
          _pageController.animateToPage(
            targetPageIndex,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          );
        }
      }
    }

    if (mounted) {
      _schedulePrefetchNearbyPages();
    }
  }

  @override
  void dispose() {
    _syncReaderAwake(false);
    _checkpointTimer?.cancel();
    unawaited(_rememberInterruption());
    ReaderVoiceCommands.unregisterReader(_sharedVoiceHandler);
    widget.controller.audioListenable.removeListener(_stopVoiceForAudio);
    ReaderProfileStore.instance.removeListener(_assistProfileChanged);
    _voice.dispose();
    _readingSessionTimer?.cancel();
    _flushReadingSession();
    if (ReaderVolumeNavigation.supported) {
      ReaderVolumeNavigation.enabled.removeListener(_syncVolumeNavigation);
      ReaderVolumeNavigation.channel.setMethodCallHandler(null);
      if (_shake) unawaited(ReaderVolumeNavigation.channel.invokeMethod<bool>('shakeBookmark', false).catchError((_) => false));
      unawaited(ReaderVolumeNavigation.channel.invokeMethod<void>(
          'volumeNavigation', false).catchError((Object _) {}));
    }
    WidgetsBinding.instance.removeObserver(_lifecycleObserver);
    widget.controller.persistReadingPosition();
    widget.controller.pageListenable.removeListener(_syncViewControllers);
    widget.controller.settingsListenable.removeListener(_syncViewControllers);
    _prefetchTimer?.cancel();
    _deferredPrefetchTimer?.cancel();
    _landscapeControlsTimer?.cancel();
    unawaited(SystemUiService.setFullscreen(false).catchError((Object _) {}));
    _portraitZoomNotifier.dispose();
    _landscapeZoomNotifier.dispose();
    _spreadController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _syncVolumeNavigation() {
    unawaited(ReaderVolumeNavigation.channel.invokeMethod<void>(
        'volumeNavigation', ReaderVolumeNavigation.enabled.value)
        .catchError((Object _) {}));
  }

  void _setPortraitZoomActive(bool active) {
    if (_portraitZoomNotifier.value == active) {
      return;
    }
    _portraitZoomNotifier.value = active;
  }

  void _setLandscapeZoomActive(bool active) {
    if (_landscapeZoomNotifier.value == active) {
      return;
    }
    _landscapeZoomNotifier.value = active;
  }

  void _toggleReaderControls(bool portraitMode, {bool forceReveal = false}) {
    if (portraitMode) {
      widget.controller.toggleControlsVisibility();
      return;
    }
    final reveal = forceReveal || !_landscapeControlsRevealed ||
        !widget.controller.controlsVisible;
    setState(() => _landscapeControlsRevealed = reveal);
    if (reveal && !widget.controller.controlsVisible) {
      widget.controller.toggleControlsVisibility();
    }
    _landscapeControlsTimer?.cancel();
    if (reveal) {
      _landscapeControlsTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) {
          setState(() => _landscapeControlsRevealed = false);
        }
      });
    }
  }

  Future<void> _toggleReaderFullscreen() async {
    if (_changingFullscreen) return;
    _changingFullscreen = true;
    final enabled = !widget.controller.settings.fullscreenReading;
    try {
      await SystemUiService.setFullscreen(enabled);
      if (!mounted) {
        await SystemUiService.setFullscreen(false);
        return;
      }
      await widget.controller.toggleFullscreen(enabled);
      if (!mounted) {
        await SystemUiService.setFullscreen(false);
        return;
      }
      if (enabled && widget.controller.controlsVisible) {
        widget.controller.toggleControlsVisibility();
      } else if (!enabled && _lastPortraitOrientation == false) {
        _toggleReaderControls(false, forceReveal: true);
      }
    } finally {
      _changingFullscreen = false;
    }
  }

  Future<void> _openDownloads() {
    return Navigator.of(context).push(
      buildReaderPageRoute<void>(
        builder: (context) => QuranAssetPacksScreen(controller: widget.controller),
      ),
    );
  }

  Future<void> _readBundledEdition() async {
    try {
      await widget.controller.selectMushafEdition(MushafEdition.lines16);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'Unable to load this page'))),
        );
      }
    }
  }

  Future<void> _runInitialActionIfNeeded() async {
    if (_initialActionHandled ||
        widget.initialAction == QuranReaderInitialAction.none) {
      return;
    }
    _initialActionHandled = true;

    switch (widget.initialAction) {
      case QuranReaderInitialAction.none:
        return;
      case QuranReaderInitialAction.openSurahIndex:
        await _openSearchSheet(initialTab: 0);
        return;
      case QuranReaderInitialAction.openJuzIndex:
        await _openSearchSheet(initialTab: 1);
        return;
      case QuranReaderInitialAction.openPageJump:
        await _openPageJumpDialog();
        return;
      case QuranReaderInitialAction.openBookmarks:
        await _openBookmarksSheet();
        return;
      case QuranReaderInitialAction.openSettings:
        await _openSettingsSheet();
        return;
      case QuranReaderInitialAction.openDashboard:
        await _openDashboardSheet();
        return;
      case QuranReaderInitialAction.openInsights:
        await _openInsightsSheet();
        return;
      case QuranReaderInitialAction.openAudio:
        await _openAudioSheet();
        return;
      case QuranReaderInitialAction.openAiStudio:
        await _openAiStudio();
        return;
      case QuranReaderInitialAction.openPageStrip:
        await _openPageStripSheet();
        return;
      case QuranReaderInitialAction.openCompare:
        await _openCompareSheet();
        return;
      case QuranReaderInitialAction.openKanzulStudy:
        await _openKanzulStudySheet();
        return;
    }
  }

  Future<void> _openSettingsSheet() {
    return Navigator.of(context).push(
      buildReaderPageRoute<void>(
        builder: (context) => QuranSettingsScreen(
          controller: widget.controller,
        ),
      ),
    );
  }

  Future<void> _openSearchSheet({int initialTab = 0}) async {
    final normalizedInitialTab =
        initialTab < 0 ? 0 : (initialTab > 1 ? 1 : initialTab);
    final titles = <int, String>{
      0: 'Surah Index',
      1: 'Juz Index',
    };
    final page = await Navigator.of(context).push<int>(
      buildReaderPageRoute<int>(
        builder: (context) => QuranSearchScreen(
          title: titles[normalizedInitialTab] ?? 'Search',
          initialTab: normalizedInitialTab,
          nightMode: widget.controller.settings.nightMode,
          surahs: widget.controller.surahEntries,
          juzs: widget.controller.juzEntries,
          surahPageResolver: widget.controller.navigationPageForSurahEntry,
          juzPageResolver: widget.controller.navigationPageForJuzEntry,
          surahSearch: widget.controller.searchSurahs,
          juzSearch: widget.controller.searchJuzs,
        ),
      ),
    );
    if (!mounted || page == null) {
      return;
    }
    await widget.controller.jumpToPage(page);
  }

  Future<void> _openPageJumpDialog() async {
    final page = await showJumpToPageDialog(
      context,
      currentPage: widget.controller.currentPageNumber,
      maxPage: widget.controller.totalPages,
    );
    if (!mounted || page == null) {
      return;
    }
    await widget.controller.jumpToPage(page);
  }

  Future<void> _openInsightsSheet() {
    return Navigator.of(context)
        .push<int>(
      buildReaderPageRoute<int>(
        builder: (context) => QuranInsightsScreen(
          controller: widget.controller,
        ),
      ),
    )
        .then((page) async {
      if (!mounted || page == null) {
        return;
      }
      await widget.controller.jumpToPage(page);
    });
  }

  Future<void> _openBookmarksSheet() {
    return Navigator.of(context)
        .push<int>(
      buildReaderPageRoute<int>(
        builder: (context) => QuranBookmarksScreen(
          controller: widget.controller,
        ),
      ),
    )
        .then((page) async {
      if (!mounted || page == null) {
        return;
      }
      await widget.controller.jumpToPage(page);
    });
  }

  Future<void> _openDashboardSheet() {
    return Navigator.of(context)
        .push<int>(
      buildReaderPageRoute<int>(
        builder: (screenContext) => QuranDashboardScreen(
          controller: widget.controller,
          onOpenGrowthHub: () => _openGrowthHub(),
          onOpenSearch: () => _openSearchSheet(),
          onOpenInsights: () => _openInsightsSheet(),
          onOpenAudio: () => _openAudioSheet(),
          onOpenAiStudio: () => _openAiStudio(),
          onOpenPageStrip: () => _openPageStripSheet(),
          onOpenCompare: () => _openCompareSheet(),
          onOpenKanzulStudy: () => _openKanzulStudySheet(),
          onSelectPage: (pageNumber) async {
            Navigator.of(screenContext).pop(pageNumber);
          },
        ),
      ),
    )
        .then((page) async {
      if (!mounted || page == null) {
        return;
      }
      await widget.controller.jumpToPage(page);
    });
  }

  Future<void> _openGrowthHub() {
    return Navigator.of(context)
        .push<int>(
      buildReaderPageRoute<int>(
        builder: (context) => QuranGrowthHubScreen(
          controller: widget.controller,
        ),
      ),
    )
        .then((page) async {
      if (!mounted || page == null) {
        return;
      }
      await widget.controller.jumpToPage(page);
    });
  }

  Future<void> _openAudioSheet() {
    return Navigator.of(context).push(
      buildReaderPageRoute<void>(
        builder: (context) => QuranAudioScreen(
          controller: widget.controller,
        ),
      ),
    );
  }

  Future<void> _openAiStudio() {
    return Navigator.of(context)
        .push<int>(
      buildReaderPageRoute<int>(
        builder: (context) => QuranAiStudioScreen(
          controller: widget.controller,
        ),
      ),
    )
        .then((page) async {
      if (!mounted || page == null) {
        return;
      }
      await widget.controller.jumpToPage(page);
    });
  }

  Future<void> _openPageStripSheet() {
    return Navigator.of(context)
        .push<int>(
      buildReaderPageRoute<int>(
        builder: (context) => QuranPageStripScreen(
          controller: widget.controller,
        ),
      ),
    )
        .then((page) async {
      if (!mounted || page == null) {
        return;
      }
      await widget.controller.jumpToPage(page);
    });
  }

  Future<void> _openPageReport(BuildContext readerContext, {required bool isPortrait}) async {
    final controller = widget.controller;
    final profileId = controller.backupHistory.profileId;
    final baseUrl = controller.adminSyncBaseUrl;
    final edition = controller.settings.mushafEdition;
    final candidates = isPortrait ? [controller.currentPage]
        : [controller.currentSpread.rightPage, controller.currentSpread.leftPage];
    final pages = candidates.where((page) => page.number > 0 && page.contentType == QuranPageContentType.image)
        .map((page) => page.number).toSet().toList();
    if (pages.isEmpty) return;
    await showDialog<void>(context: readerContext, builder: (_) => _ReaderPageReportDialog(
      profileId: profileId, baseUrl: baseUrl, editionKey: edition.key,
      editionLabel: edition.label, pages: List<int>.unmodifiable(pages)));
  }

  double _warmth = 0;
  double _contrast = 1;
  bool _turnEffect = false;
  bool _shake = false;

  Future<void> _comfort() async {
    await showModalBottomSheet<void>(context: context, isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(builder: (context, refresh) {
        void change(VoidCallback action) {
          if (!mounted || !context.mounted) return;
          setState(action);
          refresh(() {});
        }
        return SafeArea(child: SingleChildScrollView(padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr(context, 'Reading comfort'), style: Theme.of(context).textTheme.titleLarge),
            Text(tr(context, 'For this reading session')),
            Text(tr(context, 'Warmth')),
            Slider(value: _warmth, divisions: 10, label: '${(_warmth * 100).round()}%',
              onChanged: (v) => change(() => _warmth = v)),
            Text(tr(context, 'Contrast')),
            Slider(value: _contrast, min: .8, max: 1.4, divisions: 12, label: '${(_contrast * 100).round()}%',
              onChanged: (v) => change(() => _contrast = v)),
            SwitchListTile(title: Text(tr(context, 'Page turn effect')), value: _turnEffect,
              onChanged: (v) => change(() => _turnEffect = v)),
            if (ReaderVolumeNavigation.supported)
              SwitchListTile(title: Text(tr(context, 'Shake to bookmark')), value: _shake,
                onChanged: (v) async {
                  try {
                    final active = await ReaderVolumeNavigation.channel.invokeMethod<bool>('shakeBookmark', v);
                    if (mounted) setState(() => _shake = active == true);
                    if (context.mounted) refresh(() {});
                    if (v && active != true) throw StateError('Unavailable');
                  } catch (_) {
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'Unavailable'))));
                  }
                }),
            TextButton(onPressed: () => change(() { _warmth = 0; _contrast = 1; _turnEffect = false; }),
              child: Text(tr(context, 'Reset display'))),
            FilledButton(onPressed: () => Navigator.pop(sheet), child: Text(tr(context, 'Done'))),
          ])));
      }));
  }

  Widget _filteredPage(Widget child) {
    if (_warmth == 0 && _contrast == 1) return child;
    final bias = 128 * (1 - _contrast);
    return ColorFiltered(colorFilter: ColorFilter.matrix([
      _contrast, 0, 0, 0, bias,
      0, _contrast * (1 - .1 * _warmth), 0, 0, bias,
      0, 0, _contrast * (1 - .32 * _warmth), 0, bias,
      0, 0, 0, 1, 0,
    ]), child: child);
  }

  Future<void> _openManualPins() async {
    final controller = widget.controller;
    final candidates = MediaQuery.orientationOf(context) == Orientation.landscape
        ? [controller.currentSpread.rightPage, controller.currentSpread.leftPage]
        : [controller.currentPage];
    final pages = <int, QuranPage>{for (final page in candidates)
      if (page.number > 0 && page.contentType == QuranPageContentType.image) page.number: page}.values.toList();
    if (pages.isEmpty) return;
    final settings = controller.settings.copyWith(hifzFocusMode: false);
    final experience = controller.experienceSettings;
    final theme = settings.nightMode
        ? AppTheme.dark(highContrast: experience.highContrastMode, largerText: experience.largerTextMode)
        : AppTheme.light(highContrast: experience.highContrastMode, largerText: experience.largerTextMode);
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => Theme(data: theme,
        child: _ReaderManualPinEditor(pages: pages, settings: settings))));
  }

  Future<void> _openCompareSheet() {
    if (!widget.controller.isCompareEnabled) {
      _showUnavailablePackMessage(
        'Download at least one more Quran edition to compare pages.',
      );
      return Future<void>.value();
    }
    return Navigator.of(context).push(
      buildReaderPageRoute<void>(
        builder: (context) => QuranCompareScreen(
          controller: widget.controller,
        ),
      ),
    );
  }

  Future<void> _openKanzulStudySheet() {
    if (!widget.controller.isKanzulStudyEnabled) {
      _showUnavailablePackMessage(
        'Download the Kanzul Iman pack first to open Kanzul study mode.',
      );
      return Future<void>.value();
    }
    return Navigator.of(context).push(
      buildReaderPageRoute<void>(
        builder: (context) => QuranKanzulImanStudyScreen(
          controller: widget.controller,
        ),
      ),
    );
  }

  void _showUnavailablePackMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr(context, message))),
    );
  }

  void _schedulePrefetchNearbyPages({bool force = false}) {
    _prefetchTimer?.cancel();
    late final Timer request;
    _prefetchTimer = request = Timer(
      force ? Duration.zero : const Duration(milliseconds: 110),
      () {
        if (!mounted) {
          return;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || request != _prefetchTimer) {
            return;
          }
          _prefetchNearbyPages(force: force);
        });
        WidgetsBinding.instance.ensureVisualUpdate();
      },
    );
  }

  void _prefetchNearbyPages({bool force = false}) {
    final currentPageNumber = widget.controller.currentPageNumber;
    final lowMemoryMode = widget.controller.settings.lowMemoryMode;
    final preferImageMode = widget.controller.settings.preferImageMode;
    if (!preferImageMode || !widget.controller.hasImageAssets) {
      _lastPrefetchedPageNumber = null;
      _lastPrefetchedLowMemoryMode = null;
      _lastPrefetchedPreferImageMode = preferImageMode;
      _lastWebPrefetchKey = null;
      return;
    }
    final mediaQuery = MediaQuery.maybeOf(context);
    final viewportWidth = mediaQuery?.size.width ?? 1080;
    final devicePixelRatio = mediaQuery?.devicePixelRatio ?? 1.0;
    var pageWidth = viewportWidth;
    {
      double? renderedPageWidth;
      void findPageImage(RenderObject object) {
        if (renderedPageWidth != null) return;
        if (object is RenderImage && object.hasSize &&
            object.size.width.isFinite && object.size.width > 0) {
          renderedPageWidth = object.size.width;
          return;
        }
        object.visitChildren(findPageImage);
      }
      final viewport = _readerViewportKey.currentContext?.findRenderObject();
      if (viewport != null) findPageImage(viewport);
      pageWidth = renderedPageWidth ?? viewportWidth;
    }
    final cacheWidth = (pageWidth * devicePixelRatio)
        .round()
        .clamp(lowMemoryMode ? 360 : 480, lowMemoryMode ? 640 : 900)
        .toInt();
    final isPortrait = _pageController.hasClients;
    final webPrefetchKey = '${widget.controller.settings.mushafEdition.storageValue}|'
            '${widget.controller.currentPage.assetPath}|$cacheWidth|$isPortrait|'
            '${widget.controller.settings.lowDataReading}';
    if (!force &&
        _lastPrefetchedPageNumber == currentPageNumber &&
        _lastPrefetchedLowMemoryMode == lowMemoryMode &&
        _lastPrefetchedPreferImageMode == preferImageMode &&
        _lastWebPrefetchKey == webPrefetchKey) {
      return;
    }

    _lastPrefetchedPageNumber = currentPageNumber;
    _lastPrefetchedLowMemoryMode = lowMemoryMode;
    _lastPrefetchedPreferImageMode = preferImageMode;
    _lastWebPrefetchKey = webPrefetchKey;

    final List<int> pagesToWarm;
    if (lowMemoryMode) {
      pagesToWarm = <int>[currentPageNumber];
    } else if (kIsWeb && !isPortrait) {
      final spread = widget.controller.currentSpread;
      final nextSpreadIndex = widget.controller.currentSpreadIndex + 1;
      final nextSpread = nextSpreadIndex < widget.controller.totalSpreads
          ? widget.controller.spreadAt(nextSpreadIndex) : null;
      pagesToWarm = <int>[
        spread.rightPage.number,
        spread.leftPage.number,
        if (nextSpread != null) nextSpread.rightPage.number,
        if (nextSpread != null) nextSpread.leftPage.number,
      ];
    } else {
      pagesToWarm = <int>[
        currentPageNumber,
        currentPageNumber + 1,
        currentPageNumber - 1,
      ];
    }
    _precachePagesSequentially(
      pagesToWarm
          .where((page) => page >= 1 && page <= widget.controller.totalPages)
          .toList(growable: false),
      cacheWidth: cacheWidth,
    );
  }

  void _precachePagesSequentially(
    List<int> pageNumbers, {
    required int cacheWidth,
  }) {
    _deferredPrefetchTimer?.cancel();
    if (pageNumbers.isEmpty || !mounted) {
      return;
    }

    final pageNumber = pageNumbers.first;
    final remaining = pageNumbers.skip(1).toList(growable: false);
    try {
      final page = widget.controller.pageForNumber(pageNumber);
      final assetPath = page.assetPath;
      if (assetPath != null && !(widget.controller.settings.lowDataReading &&
          (assetPath.startsWith('https://') || assetPath.startsWith('http://')))) {
        unawaited(precacheImage(
          buildQuranPageImageProvider(
            page,
            cacheWidth: cacheWidth,
          ),
          context,
        ).catchError((_) {}));
      }
    } catch (_) {
      // Prefetching is opportunistic; the reader should never pause for it.
    }

    if (remaining.isEmpty) {
      return;
    }
    final sourcePage = widget.controller.currentPageNumber;
    final edition = widget.controller.settings.mushafEdition;
    _deferredPrefetchTimer = Timer(const Duration(milliseconds: 90), () {
      if (!mounted || widget.controller.currentPageNumber != sourcePage ||
          widget.controller.settings.mushafEdition != edition ||
          ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      _precachePagesSequentially(remaining, cacheWidth: cacheWidth);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(canPop: !_touchLocked, onPopInvokedWithResult: (didPop, _) { if (!didPop && _touchLocked) setState(() => _touchLocked = false); },
      child: ReaderTouchGuard(locked: _touchLocked, onUnlock: () => setState(() => _touchLocked = false),
      audioControls: ValueListenableBuilder<ReaderAudioState>(valueListenable: widget.controller.audioListenable, builder: (context, audio, _) => audio.isPlaying || audio.isLoading
        ? Tooltip(
          message: tr(context, 'Stop'),
          excludeFromSemantics: true,
          child: IconButton(onPressed: widget.controller.stopAudio, icon: Icon(Icons.stop_rounded, semanticLabel: tr(context, 'Stop'))),
        ) : const SizedBox.shrink()),
      child: ReaderAnalyticsScreen(name: 'quran_reader', child: AnimatedBuilder(animation:_voice,builder:(context,child)=>ReaderAssistScope(
      resetGeneration:_assistReset,controls:(context)=>[
        IconButton(tooltip: tr(context, 'Lock reading controls'), icon: const Icon(Icons.lock_outline_rounded), onPressed: () => setState(() => _touchLocked = true)),
        if (ReaderVoiceCommands.toggleAssistant == null) IconButton(tooltip:tr(context,_voice.listening?'Stop microphone':'Hands-free reading'),
          onPressed:ReaderAnalyticsService.instance.action('quran_reader_screen.toggle_voice', _toggleVoice),icon:Icon(_voice.listening?Icons.mic:Icons.mic_none,
            color:_voice.listening?Theme.of(context).colorScheme.error:null)),
        if(_voice.error!=null) IconButton(tooltip:tr(context,_voice.error!),icon:const Icon(Icons.info_outline),
          onPressed:ReaderAnalyticsService.instance.action('quran_reader_screen.on_pressed_3', ()=>showDialog<void>(context:context,builder:(context)=>AlertDialog(
            content:Text(tr(context,_voice.error!)),actions:[TextButton(onPressed:ReaderAnalyticsService.instance.action('quran_reader_screen.on_pressed_4', ()=>Navigator.pop(context)),child:Text(tr(context,'Close')))])))),
      ],child:child!),child:ValueListenableBuilder<bool>(
      valueListenable: widget.controller.loadingListenable,
      builder: (context, isLoading, _) {
        if (isLoading) {
          return ValueListenableBuilder<ReaderSettings>(
            valueListenable: widget.controller.settingsListenable,
            builder: (context, settings, _) {
              return BootstrapSplash(nightMode: settings.nightMode);
            },
          );
        }

        return AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[
            widget.controller.settingsListenable,
            widget.controller.experienceListenable,
            widget.controller.contentListenable,
          ]),
          builder: (context, _) {
            final settings = widget.controller.settings;
            final experience = widget.controller.experienceSettings;
            return ReaderOfflineActions(
              onOpenDownloads: _openDownloads,
              onReadBundledEdition: widget.controller.isBundledPackForEdition(MushafEdition.lines16)
                  ? _readBundledEdition : null,
              child: LayoutBuilder(
              builder: (context, constraints) {
                final isPortrait = constraints.maxHeight > constraints.maxWidth;
                final compactPortrait = isPortrait &&
                    (constraints.maxHeight < 760 || constraints.maxWidth < 430);
                final effectiveTheme = settings.nightMode
                    ? AppTheme.dark(
                        highContrast: experience.highContrastMode,
                        largerText: experience.largerTextMode,
                      )
                    : AppTheme.light(
                        highContrast: experience.highContrastMode,
                        largerText: experience.largerTextMode,
                      );

                return Theme(
                  data: effectiveTheme,
                  child: Builder(
                    builder: (context) {
                      final theme = Theme.of(context);
                      final zoomNotifier = isPortrait
                          ? _portraitZoomNotifier
                          : _landscapeZoomNotifier;
                      final readerViewport = AnimatedBuilder(
                        animation: widget.controller.viewportListenable,
                        builder: (context, _) {
                          return isPortrait
                              ? _PortraitPageReader(
                                  controller: _pageController,
                                  turnEffect: _turnEffect,
                                  readerController: widget.controller,
                                  onZoomChanged: _setPortraitZoomActive,
                                  onPageChanged: ReaderAnalyticsService.instance.change('quran_reader_screen.set_current_page_number', (index) {
                                    _lastKnownPageViewIndex = index;
                                    widget.controller.setCurrentPageNumber(
                                      index + 1,
                                    );
                                  })!,
                                )
                              : _LandscapeSpreadReader(
                                  controller: _spreadController,
                                  turnEffect: _turnEffect,
                                  readerController: widget.controller,
                                  onZoomChanged: _setLandscapeZoomActive,
                                  onPageChanged: ReaderAnalyticsService.instance.change('quran_reader_screen.set_current_spread_index', (index) {
                                    _lastKnownSpreadIndex = index;
                                    widget.controller.setCurrentSpreadIndex(
                                      index,
                                    );
                                  })!,
                                );
                        },
                      );

                      return ValueListenableBuilder<bool>(
                        valueListenable: zoomNotifier,
                        child: ValueListenableBuilder<int>(
                          valueListenable: widget.controller.pageListenable,
                          child: _filteredPage(readerViewport),
                          builder: (context, page, child) => ReaderPageHifzCover(
                            pageKey: '${settings.mushafEdition.storageValue}-$page',
                            enabled: _pageHifzMode, child: child!),
                        ),
                        builder: (context, zoomActive, readerViewport) {
                          return AnimatedBuilder(
                            animation: widget.controller.controlsListenable,
                            child: readerViewport,
                            builder: (context, readerViewport) {
                              final showControls =
                                  widget.controller.controlsVisible &&
                                  (isPortrait || _landscapeControlsRevealed);
                              final fullscreenReading =
                                  widget.controller.settings.fullscreenReading;
                              final expandedReading =
                                  !isPortrait || fullscreenReading;
                              final assistiveNavigation = MediaQuery.accessibleNavigationOf(context);
                              final showAppBar = assistiveNavigation || showControls ||
                                  (isPortrait && !fullscreenReading);
                              final showBottomDock = !assistiveNavigation && isPortrait &&
                                  !showControls &&
                                  !fullscreenReading &&
                                  !zoomActive;
                              final insets = MediaQuery.paddingOf(context);
                              final sideInset = isPortrait ? 0.0
                                  : (insets.left > insets.right ? insets.left : insets.right);
                              final bodyTopPadding = !expandedReading && showAppBar
                                  ? (isPortrait
                                      ? (compactPortrait ? 2.0 : 4.0)
                                      : 2.0)
                                  : 0.0;
                              final bodyBottomPadding = showBottomDock
                                  ? (compactPortrait ? 74.0 : 84.0)
                                  : (expandedReading ? 0.0 : 6.0);

                              return Scaffold(
                                extendBodyBehindAppBar: false,
                                bottomNavigationBar: assistiveNavigation ? _accessibleReaderControls(isPortrait) : null,
                                appBar: showAppBar
                                    ? ReaderAppBar(
                                        controller: widget.controller,
                                        portraitMode: isPortrait,
                                        onToggleFullscreen: _toggleReaderFullscreen,
                                        pageHifzActive: _pageHifzMode,
                                        onMoreMenuOpened: () => _landscapeControlsTimer?.cancel(),
                                        onMoreMenuClosed: () {
                                          if (mounted && !isPortrait) _toggleReaderControls(false, forceReveal: true);
                                        },
                                        onTogglePageHifz: () => setState(() => _pageHifzMode = !_pageHifzMode),
                                        onOpenSearch: _openSearchSheet,
                                        onOpenDashboard: _openDashboardSheet,
                                        onOpenGrowthHub: _openGrowthHub,
                                        onOpenInsights: _openInsightsSheet,
                                        onOpenAudio: _openAudioSheet,
                                        onOpenAiStudio: _openAiStudio,
                                        onOpenPageStrip: _openPageStripSheet,
                                        onOpenCompare: _openCompareSheet,
                                        onOpenKanzulStudy:
                                            _openKanzulStudySheet,
                                        onOpenSettings: _openSettingsSheet,
                                        onOpenManualPins: _openManualPins,
                                        onReadingComfort: _comfort,
                                        onOpenPageReport: settings.preferImageMode
                                            ? () => _openPageReport(context, isPortrait: isPortrait) : null,
                                        bottom: !fullscreenReading || !widget.controller.isMushafEditionStoredOffline(settings.mushafEdition)
                                            ? PreferredSize(
                                                preferredSize: Size.fromHeight(
                                                  (MediaQuery.textScalerOf(context).scale(theme.textTheme.bodyMedium?.fontSize ?? 14) *
                                                      (theme.textTheme.bodyMedium?.height ?? 1.4) * 2)
                                                      .clamp(48.0, double.infinity).toDouble(),
                                                ),
                                                child: _ReaderAvailabilityNotice(
                                                  controller: widget.controller,
                                                  embedded: true,
                                                ),
                                              )
                                            : null,
                                      )
                                    : null,
                                body: Semantics(container: true, label: tr(context, 'Quran reader'),
                                  customSemanticsActions: {
                                    CustomSemanticsAction(label: tr(context, 'Previous page')): () => unawaited(_turnAccessiblePage(false)),
                                    CustomSemanticsAction(label: tr(context, 'Next page')): () => unawaited(_turnAccessiblePage(true)),
                                    if (widget.controller.isAudioEnabled) CustomSemanticsAction(label: tr(context, 'Listen')): () => unawaited(_openAudioSheet()),
                                  },
                                  child: LayoutBuilder(builder: (context, bodyConstraints) => Column(children: [
                                  if (!showAppBar && !expandedReading && (!fullscreenReading || !widget.controller.isMushafEditionStoredOffline(settings.mushafEdition)))
                                    ConstrainedBox(
                                      constraints: BoxConstraints(maxHeight: bodyConstraints.maxHeight * 0.4),
                                      child: SingleChildScrollView(child: _ReaderAvailabilityNotice(
                                      controller: widget.controller,
                                    ))),
                                  Expanded(child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        theme.scaffoldBackgroundColor,
                                        theme.colorScheme.surface
                                            .withValues(alpha: 0.98),
                                        theme.colorScheme.surface,
                                      ],
                                    ),
                                  ),
                                  child: Stack(
                                    children: [
                                      Positioned.fill(
                                        child: _ReaderBackdrop(
                                          lowMemoryMode: settings.lowMemoryMode,
                                        ),
                                      ),
                                      SafeArea(
                                        top: !showAppBar,
                                        minimum: EdgeInsets.symmetric(horizontal: sideInset),
                                        bottom: true,
                                        child: Stack(
                                          children: [
                                            AnimatedPadding(
                                              duration: const Duration(
                                                  milliseconds: 220),
                                              curve: Curves.easeOutCubic,
                                              padding: EdgeInsets.fromLTRB(
                                                0,
                                                bodyTopPadding,
                                                0,
                                                bodyBottomPadding,
                                              ),
                                              child: GestureDetector(
                                                behavior: HitTestBehavior.translucent,
                                                excludeFromSemantics: true,
                                                onTap: ReaderAnalyticsService.instance.action('quran_reader_screen.toggle_reader_controls', settings.hifzFocusMode || zoomActive
                                                    ? null
                                                    : () => _toggleReaderControls(isPortrait)),
                                                child: _DesktopPageNavigation(
                                                  controller: widget.controller,
                                                  portraitMode: isPortrait,
                                                  child: KeyedSubtree(
                                                    key: _readerViewportKey,
                                                    child: readerViewport!,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            Positioned(
                                              left: 0,
                                              right: 0,
                                              bottom: 0,
                                              child: IgnorePointer(
                                                ignoring: !showBottomDock,
                                                child: AnimatedSlide(
                                                  duration: const Duration(
                                                      milliseconds: 220),
                                                  curve: Curves.easeOutCubic,
                                                  offset: showBottomDock
                                                      ? Offset.zero
                                                      : const Offset(0, 0.2),
                                                  child: AnimatedOpacity(
                                                    duration: const Duration(
                                                        milliseconds: 180),
                                                    opacity:
                                                        showBottomDock ? 1 : 0,
                                                    child: ReaderBottomDock(
                                                      controller:
                                                          widget.controller,
                                                      onOpenAudio:
                                                          _openAudioSheet,
                                                      onOpenInsights:
                                                          _openInsightsSheet,
                                                      compact: compactPortrait,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            if (!showAppBar && expandedReading)
                                              PositionedDirectional(
                                                top: 8,
                                                end: 8,
                                                child: ReaderFullscreenButton(
                                                  fullscreenReading: fullscreenReading,
                                                  onPressed: ReaderAnalyticsService.instance.action('quran_reader_screen.toggle_reader_fullscreen', _toggleReaderFullscreen)!,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                )),
                                ]))),
                              );
                            },
                          );
                        },
                      );
                    },
                  ),
                );
              },
            ));
          },
        );
      },
    )))));
  }
}

class _ReaderAvailabilityNotice extends StatefulWidget {
  const _ReaderAvailabilityNotice({
    required this.controller,
    this.embedded = false,
  });

  final QuranReaderController controller;
  final bool embedded;

  @override
  State<_ReaderAvailabilityNotice> createState() => _ReaderAvailabilityNoticeState();
}

class _ReaderAvailabilityNoticeState extends State<_ReaderAvailabilityNotice>
    with WidgetsBindingObserver {
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  bool? _connectionAvailable;
  int _connectionGeneration = 0;
  final _starting = <MushafEdition>{};

  Future<void> _download(MushafEdition edition) async {
    final controller = widget.controller;
    if (controller.settings.mushafEdition != edition ||
        controller.isMushafEditionStoredOffline(edition) ||
        controller.isOfflinePackDownloading(edition) ||
        !_starting.add(edition)) return;
    setState(() {});
    try {
      await QuranAssetPacksScreen.downloadEdition(context, controller, edition);
    } finally {
      if (mounted) setState(() => _starting.remove(edition));
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscription = _connectivity.onConnectivityChanged.listen(
      _updateConnection,
      onError: (Object _) {},
    );
    _checkConnection();
  }

  void _checkConnection() {
    final generation = ++_connectionGeneration;
    _connectivity.checkConnectivity().then((connections) {
      if (mounted && generation == _connectionGeneration) {
        _updateConnection(connections);
      }
    }).catchError((Object _) {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkConnection();
    }
  }

  void _updateConnection(List<ConnectivityResult> connections) {
    _connectionGeneration += 1;
    if (!mounted) return;
    final connected = connections.any((result) => result != ConnectivityResult.none);
    if (_connectionAvailable != connected) {
      setState(() => _connectionAvailable = connected);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final edition = controller.settings.mushafEdition;
        final stored = controller.isMushafEditionStoredOffline(edition);
        final downloading = !stored && (_starting.contains(edition) ||
            controller.isOfflinePackDownloading(edition));
        final progress = downloading ? controller.offlinePackProgressForEdition(edition) : 0.0;
        final disconnected = _connectionAvailable == false;
        final theme = Theme.of(context);
        final label = stored
            ? 'Available offline'
            : disconnected ? 'No internet connection' : 'Reading online';
        final content = Padding(
              padding: widget.embedded ? EdgeInsets.zero
                  : const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 36),
                child: Row(children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: disconnected && !stored
                        ? theme.colorScheme.errorContainer
                        : theme.colorScheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(stored ? Icons.offline_pin_rounded : disconnected
                      ? Icons.cloud_off_rounded : Icons.cloud_outlined,
                    size: 16,
                    color: disconnected && !stored
                        ? theme.colorScheme.onErrorContainer
                        : theme.colorScheme.onPrimaryContainer),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(downloading
                    ? ReaderMessages.of(context).downloadingEdition(tr(context, edition.label),
                        (progress * 100).floor().clamp(0, 99))
                    : tr(context, label),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ))),
                if (downloading)
                  SizedBox.square(dimension: 18, child: CircularProgressIndicator(
                    strokeWidth: 2,
                    value: progress > 0 ? progress : null,
                  ))
                else if (!stored)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 12),
                    child: FilledButton.tonalIcon(
                    onPressed: ReaderAnalyticsService.instance.action('quran_reader_screen.on_pressed_5', () => _download(edition)),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      backgroundColor: theme.colorScheme.primaryContainer,
                      foregroundColor: theme.colorScheme.onPrimaryContainer,
                    ),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text(tr(context, 'Download')),
                    ),
                  ),
                ]),
              ),
            );
        if (widget.embedded) {
          return content;
        }
        final size = MediaQuery.sizeOf(context);
        final compact = size.width < 420 || size.height < 720;
        return SafeArea(
          top: false,
          bottom: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(compact ? 8 : 12, 4, compact ? 8 : 12, 8),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadii.lg),
                boxShadow: AppDecor.of(context).cardShadow,
              ),
              child: Material(
                color: theme.colorScheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.lg),
                  side: BorderSide(
                    color: theme.dividerColor.withValues(alpha: 0.7),
                  ),
                ),
                child: content,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DesktopPageNavigation extends StatelessWidget {
  const _DesktopPageNavigation({required this.controller,
    required this.portraitMode, required this.child});

  final QuranReaderController controller;
  final bool portraitMode;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final desktop = switch (Theme.of(context).platform) {
      TargetPlatform.linux || TargetPlatform.macOS || TargetPlatform.windows => true,
      _ => false,
    };
    if (!desktop) return child;
    return AnimatedBuilder(animation: controller.pageListenable, builder: (context, _) {
      void next() => unawaited(portraitMode ? controller.nextPage() : controller.nextSpread());
      void previous() => unawaited(portraitMode ? controller.previousPage() : controller.previousSpread());
      final canNext = portraitMode ? controller.canGoNextPage : controller.canGoNextSpread;
      final canPrevious = portraitMode ? controller.canGoPreviousPage : controller.canGoPreviousSpread;
      return CallbackShortcuts(bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft, includeRepeats: false): next,
        const SingleActivator(LogicalKeyboardKey.arrowRight, includeRepeats: false): previous,
      }, child: Focus(autofocus: true, child: Stack(fit: StackFit.expand, children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 56), child: child),
        Align(alignment: Alignment.centerLeft, child: IconButton.filledTonal(
          tooltip: tr(context, 'Next'), onPressed: ReaderAnalyticsService.instance.action('quran_reader_screen.on_pressed_6', canNext ? next : null),
          icon: const Icon(Icons.chevron_left, textDirection: TextDirection.ltr))),
        Align(alignment: Alignment.centerRight, child: IconButton.filledTonal(
          tooltip: tr(context, 'Previous'), onPressed: ReaderAnalyticsService.instance.action('quran_reader_screen.on_pressed_7', canPrevious ? previous : null),
          icon: const Icon(Icons.chevron_right, textDirection: TextDirection.ltr))),
      ])));
    });
  }
}

Widget _turningPage(BuildContext context, PageController controller, int index, bool enabled, Widget child) {
  if (!enabled || MediaQuery.disableAnimationsOf(context)) return child;
  return AnimatedBuilder(animation: controller, child: child, builder: (context, page) {
    if (controller.positions.length != 1 || !controller.position.hasContentDimensions) return page!;
    final delta = ((controller.page ?? index.toDouble()) - index).clamp(-1.0, 1.0);
    if (delta == 0) return page!;
    final direction = controller.position.axisDirection == AxisDirection.left ? -1 : 1;
    return Transform(alignment: delta * direction > 0 ? Alignment.centerRight : Alignment.centerLeft,
      transform: Matrix4.identity()..setEntry(3, 2, .001)..rotateY(-delta * direction * .55),
      child: page);
  });
}

class _LandscapeSpreadReader extends StatelessWidget {
  final bool turnEffect;
  const _LandscapeSpreadReader({
    required this.turnEffect,
    required this.controller,
    required this.readerController,
    required this.onZoomChanged,
    required this.onPageChanged,
  });

  final PageController controller;
  final QuranReaderController readerController;
  final ValueChanged<bool> onZoomChanged;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ReaderMagnifierPageLock(builder: (physics) => PageView.builder(
        physics: physics,
        controller: controller,
        reverse: true,
        padEnds: false,
        allowImplicitScrolling: false,
        itemCount: readerController.totalSpreads,
        onPageChanged: ReaderAnalyticsService.instance.change('quran_reader_screen.on_page_changed', onPageChanged),
        itemBuilder: (context, index) {
          final spread = readerController.spreadAt(index);
          return _turningPage(context, controller, index, turnEffect, ReaderZoomViewport(
            key: ValueKey('spread-$index'),
            rememberZoomKey: 'landscape',
            rulerPage: '${readerController.settings.mushafEdition.storageValue}:$index',
            visibilityListenable: readerController.pageListenable,
            isCurrent: () => readerController.currentSpreadIndex == index,
            onZoomChanged: onZoomChanged,
            child: DualPageSpread(
              spread: spread,
              settings: readerController.settings,
              leftSmartHifzHiddenLines:
                  readerController.smartHifzHiddenLinesForPage(
                spread.leftPage.number,
              ),
              rightSmartHifzHiddenLines:
                  readerController.smartHifzHiddenLinesForPage(
                spread.rightPage.number,
              ),
              leftSmartHifzManualMaskAnchors:
                  readerController.smartHifzManualMaskAnchorsForPage(
                spread.leftPage.number,
              ),
              rightSmartHifzManualMaskAnchors:
                  readerController.smartHifzManualMaskAnchorsForPage(
                spread.rightPage.number,
              ),
              onLeftSmartHifzManualMaskAnchorChanged: readerController
                      .smartHifzAppliesToPage(spread.leftPage.number)
                  ? readerController.updateSmartHifzManualMaskAnchor
                  : null,
              onRightSmartHifzManualMaskAnchorChanged: readerController
                      .smartHifzAppliesToPage(spread.rightPage.number)
                  ? readerController.updateSmartHifzManualMaskAnchor
                  : null,
              leftSmartHifzRevealed: readerController.smartHifzRevealedForPage(
                spread.leftPage.number,
              ),
              rightSmartHifzRevealed: readerController.smartHifzRevealedForPage(
                spread.rightPage.number,
              ),
              leftSmartHifzEdition: readerController.smartHifzEditionForPage(
                spread.leftPage.number,
              ),
              rightSmartHifzEdition: readerController.smartHifzEditionForPage(
                spread.rightPage.number,
              ),
              leftSmartHifzLineCount:
                  readerController.smartHifzLineCountForPage(
                spread.leftPage.number,
              ),
              rightSmartHifzLineCount:
                  readerController.smartHifzLineCountForPage(
                spread.rightPage.number,
              ),
            ),
          ));
        },
      )),
      ),
    );
  }
}

class _PortraitPageReader extends StatelessWidget {
  final bool turnEffect;
  const _PortraitPageReader({
    required this.turnEffect,
    required this.controller,
    required this.readerController,
    required this.onZoomChanged,
    required this.onPageChanged,
  });

  final PageController controller;
  final QuranReaderController readerController;
  final ValueChanged<bool> onZoomChanged;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ReaderMagnifierPageLock(builder: (physics) => PageView.builder(
        physics: physics,
        controller: controller,
        reverse: true,
        padEnds: false,
        allowImplicitScrolling: false,
        itemCount: readerController.totalPages,
        onPageChanged: ReaderAnalyticsService.instance.change('quran_reader_screen.on_page_changed_2', onPageChanged),
        itemBuilder: (context, index) {
          final page = readerController.pageForNumber(
            index + 1,
            isLeftPage: false,
          );
          return _turningPage(context, controller, index, turnEffect, ReaderZoomViewport(
            key: ValueKey('page-$index'),
            rememberZoomKey: 'portrait',
            rulerPage: '${readerController.settings.mushafEdition.storageValue}:$index',
            visibilityListenable: readerController.pageListenable,
            isCurrent: () => readerController.currentPageViewIndex == index,
            onZoomChanged: onZoomChanged,
            child: SinglePageReader(
              page: page,
              settings: readerController.settings,
              smartHifzHiddenLines:
                  readerController.smartHifzHiddenLinesForPage(page.number),
              smartHifzManualMaskAnchors: readerController
                  .smartHifzManualMaskAnchorsForPage(page.number),
              onSmartHifzManualMaskAnchorChanged:
                  readerController.smartHifzAppliesToPage(page.number)
                      ? readerController.updateSmartHifzManualMaskAnchor
                      : null,
              smartHifzRevealed:
                  readerController.smartHifzRevealedForPage(page.number),
              smartHifzEdition:
                  readerController.smartHifzEditionForPage(page.number),
              smartHifzLineCount:
                  readerController.smartHifzLineCountForPage(page.number),
            ),
          ));
        },
      )),
      ),
    );
  }
}

class _ReaderManualPinEditor extends StatefulWidget {
  const _ReaderManualPinEditor({required this.pages, required this.settings});
  final List<QuranPage> pages;
  final ReaderSettings settings;
  @override
  State<_ReaderManualPinEditor> createState() => _ReaderManualPinEditorState();
}

class _ReaderManualPinEditorState extends State<_ReaderManualPinEditor> {
  int _selected = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr(context, 'Reading position, notes & pins'))),
    body: SafeArea(child: Column(children: [
      if (widget.pages.length > 1) Padding(padding: const EdgeInsets.all(10), child: Wrap(
        spacing: 10, runSpacing: 10, children: [for (var index = 0; index < widget.pages.length; index++)
          ChoiceChip(label: Text(tr(context, 'Page {page}', args: {'page': widget.pages[index].number})),
            selected: _selected == index, onSelected: ReaderAnalyticsService.instance.change('quran_reader_screen.on_selected', (_) => setState(() => _selected = index))),
        ])),
      Expanded(child: ReaderZoomViewport(key: ValueKey(widget.pages[_selected].number),
        onZoomChanged: (_) {}, child: ReaderPinEditingScope(initialKind: ReaderPagePinKind.readingPosition, child: MushafPageWidget(
          page: widget.pages[_selected], settings: widget.settings, showPageNumbers: false)))),
    ])),
  );
}

class _ReaderBackdrop extends StatelessWidget {
  const _ReaderBackdrop({
    required this.lowMemoryMode,
  });

  final bool lowMemoryMode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (lowMemoryMode) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              theme.colorScheme.surface.withValues(alpha: 0.06),
              Colors.transparent,
            ],
          ),
        ),
      );
    }

    return Stack(
      children: [
        Positioned(
          top: -120,
          left: -60,
          child: _BackdropOrb(
            size: 340,
            color: theme.colorScheme.primary.withValues(alpha: 0.08),
          ),
        ),
        Positioned(
          right: -80,
          bottom: -120,
          child: _BackdropOrb(
            size: 380,
            color: theme.colorScheme.secondary.withValues(alpha: 0.07),
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.topCenter,
                radius: 1.22,
                colors: [
                  theme.colorScheme.surface.withValues(alpha: 0.14),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    theme.colorScheme.primary.withValues(alpha: 0.025),
                    Colors.transparent,
                    theme.colorScheme.secondary.withValues(alpha: 0.025),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BackdropOrb extends StatelessWidget {
  const _BackdropOrb({
    required this.size,
    required this.color,
  });

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color,
              color.withValues(alpha: 0.02),
              Colors.transparent,
            ],
          ),
        ),
      ),
    );
  }
}

String _pageReportText(BuildContext context, String english, String urdu, String arabic) =>
    switch (ReaderLocalizationScope.of(context).language) {
      ReaderLanguage.urdu => urdu,
      ReaderLanguage.arabic => arabic,
      _ => english,
    };

class _ReaderPageReportDialog extends StatefulWidget {
  const _ReaderPageReportDialog({required this.profileId, required this.baseUrl,
    required this.editionKey, required this.editionLabel, required this.pages});
  final String profileId;
  final String baseUrl;
  final String editionKey;
  final String editionLabel;
  final List<int> pages;
  @override
  State<_ReaderPageReportDialog> createState() => _ReaderPageReportDialogState();
}

class _ReaderPageReportDialogState extends State<_ReaderPageReportDialog> {
  final _description = TextEditingController();
  ReaderPageReportService? _service;
  late int _page;
  String _issue = 'missing';
  bool _busy = true;
  bool _queueReady = false;
  bool _saved = false;
  bool _sent = false;
  String? _clientReportId;
  String? _error;
  List<ReaderPageReport> _pending = const [];

  String _t(String english, String urdu, String arabic) => _pageReportText(context, english, urdu, arabic);
  String _issueLabel(String issue) => switch (issue) {
    'missing' => _t('Missing page', 'صفحہ غائب ہے', 'صفحة مفقودة'),
    'blurred' => _t('Blurred or unreadable', 'دھندلا یا پڑھنے کے قابل نہیں', 'ضبابية أو غير مقروءة'),
    'wrong_page' => _t('Wrong page', 'غلط صفحہ', 'صفحة غير صحيحة'),
    _ => _t('Other problem', 'دوسرا مسئلہ', 'مشكلة أخرى'),
  };

  String _errorLabel(String error) {
    if (error.startsWith('http_')) {
      return _t('Server response ${error.substring(5)}. Still pending.',
        'سرور کا جواب ${error.substring(5)}۔ اطلاع ابھی باقی ہے۔', 'استجابة الخادم ${error.substring(5)}. لا يزال البلاغ معلقًا.');
    }
    return switch (error) {
      'invalid_report' => _t('Check the page and problem selection. Details must be within 1,000 characters and contain no hidden control characters.',
        'صفحہ اور مسئلہ دوبارہ دیکھیں۔ تفصیل ۱۰۰۰ حروف تک ہونی چاہیے اور اس میں پوشیدہ کنٹرول حروف نہیں ہونے چاہییں۔',
        'تحقق من الصفحة ونوع المشكلة. يجب ألا تتجاوز التفاصيل 1000 حرف وألا تحتوي على محارف تحكم مخفية.'),
      'queue_full' => _t('The saved queue is full (20 reports). Retry the pending reports first.',
        'محفوظ فہرست میں ۲۰ اطلاعات ہیں۔ پہلے باقی اطلاعات دوبارہ بھیجیں۔', 'قائمة الحفظ ممتلئة (20 بلاغًا). أعد إرسال البلاغات المعلقة أولًا.'),
      'invalid_queue' => _t('Saved reports could not be read. They have not been deleted.',
        'محفوظ اطلاعات نہیں پڑھی جاسکیں۔ انہیں حذف نہیں کیا گیا۔', 'تعذّرت قراءة البلاغات المحفوظة. لم يتم حذفها.'),
      'timeout' => _t('Connection timed out. Still pending.', 'رابطے کا وقت ختم ہوگیا۔ اطلاع ابھی باقی ہے۔', 'انتهت مهلة الاتصال. لا يزال البلاغ معلقًا.'),
      'invalid_receipt' => _t('The server did not confirm this report. Still pending.',
        'سرور نے اس اطلاع کی تصدیق نہیں کی۔ اطلاع ابھی باقی ہے۔', 'لم يؤكد الخادم هذا البلاغ. لا يزال معلقًا.'),
      'network' || 'cancelled' => _t('Could not connect. Still pending.', 'رابطہ نہیں ہوسکا۔ اطلاع ابھی باقی ہے۔', 'تعذّر الاتصال. لا يزال البلاغ معلقًا.'),
      'insecure_server' || 'server_unavailable' => _t('Reporting needs a valid HTTPS server. Your reading is unchanged.',
        'اطلاع بھیجنے کے لیے درست HTTPS سرور درکار ہے۔ آپ کی تلاوت میں تبدیلی نہیں ہوئی۔', 'يتطلب الإبلاغ خادم HTTPS صالحًا. لم تتغير قراءتك.'),
      _ => _t('Could not save the report status. Keep this form open and try again.',
        'اطلاع کی حالت محفوظ نہیں ہوسکی۔ یہ فارم کھلا رکھیں اور دوبارہ کوشش کریں۔', 'تعذّر حفظ حالة البلاغ. أبقِ النموذج مفتوحًا وحاول مجددًا.'),
    };
  }

  String _failure(Object error) => error is StateError ? error.message
      : error is ArgumentError ? 'invalid_report' : error is FormatException ? 'invalid_queue' : 'save_failed';

  @override
  void initState() {
    super.initState();
    _page = widget.pages.first;
    _initializeReports();
  }

  Future<void> _initializeReports() async {
    try {
      _service = ReaderPageReportService(profileId: widget.profileId, baseUrl: widget.baseUrl);
      await _retryPending();
    } catch (_) {
      if (mounted) setState(() { _busy = false; _error = 'server_unavailable'; });
    }
  }

  Future<void> _retryPending() async {
    final service = _service;
    if (service == null || (_busy && _queueReady)) return;
    setState(() { _busy = true; _error = null; });
    try {
      final pending = await service.pending();
      if (!mounted) return;
      setState(() { _pending = pending; _queueReady = true; });
      for (final report in pending) {
        if (!mounted) return;
        final receipt = await service.send(report.clientReportId);
        if (!mounted) return;
        final remaining = await service.pending();
        if (!mounted) return;
        setState(() {
          _pending = remaining;
          if (receipt != null && report.clientReportId == _clientReportId) _sent = true;
        });
        if (receipt == null && remaining.any((entry) => entry.clientReportId == report.clientReportId &&
            (const {'network', 'timeout', 'cancelled', 'invalid_receipt', 'insecure_server'}.contains(entry.lastError) ||
                (entry.lastError?.startsWith('http_5') ?? false)))) {
          break;
        }
      }
    } catch (error) {
      if (mounted) setState(() { _error = _failure(error); });
    } finally {
      if (mounted) setState(() { _busy = false; });
    }
  }

  Future<void> _submit() async {
    final service = _service;
    if (_busy || _saved || !_queueReady || service == null) return;
    final confirmed = await showDialog<bool>(context: context, builder: (preview) => AlertDialog(
      title: Text(tr(preview, 'Review report before sending')),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${widget.editionLabel} · ${widget.editionKey}'),
        Text('${tr(preview, 'Page')}: $_page'), Text(_issueLabel(_issue)),
        if (_description.text.trim().isNotEmpty) Text(_description.text.trim()),
        const SizedBox(height: 12), Text(tr(preview, 'Only this edition, page, problem and the details you entered will be sent.')),
      ])), actions: [TextButton(onPressed: () => Navigator.pop(preview, false), child: Text(tr(preview, 'Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(preview, true), child: Text(tr(preview, 'Send report')))],
    ));
    if (confirmed != true || !mounted || _busy || _saved) return;
    setState(() { _busy = true; _error = null; });
    try {
      final report = await service.enqueue(editionKey: widget.editionKey, pageNumber: _page,
        issueType: _issue, description: _description.text);
      if (!mounted) return;
      setState(() { _saved = true; _clientReportId = report.clientReportId; });
      final receipt = await service.send(report.clientReportId);
      if (!mounted) return;
      setState(() { _sent = receipt != null; });
      final pending = await service.pending();
      if (mounted) setState(() { _pending = pending; });
    } catch (error) {
      if (mounted) setState(() { _error = _failure(error); });
    } finally {
      if (mounted) setState(() { _busy = false; });
    }
  }

  @override
  void dispose() {
    _service?.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editable = !_busy && !_saved && _queueReady;
    return Directionality(textDirection: ReaderLocalizationScope.of(context).textDirection,
      child: AlertDialog(
        title: Text(_t('Report a page problem', 'صفحے کے مسئلے کی اطلاع', 'الإبلاغ عن مشكلة في الصفحة')),
        content: SizedBox(width: 540, child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${widget.editionLabel} · ${widget.editionKey}', textDirection: TextDirection.ltr),
            const SizedBox(height: 12),
            ReaderSearchableDropdown<int>(initialValue: _page, isExpanded: true,
              decoration: InputDecoration(labelText: _t('Visible page', 'نظر آنے والا صفحہ', 'الصفحة المعروضة'), border: const OutlineInputBorder()),
              items: widget.pages.map((page) => DropdownMenuItem(value: page,
                child: Text(_t('Page $page', 'صفحہ $page', 'الصفحة $page')))).toList(),
              onChanged: ReaderAnalyticsService.instance.change('quran_reader_screen.on_changed', editable ? (value) { if (value != null) setState(() { _page = value; }); } : null)),
            const SizedBox(height: 14),
            ReaderSearchableDropdown<String>(initialValue: _issue, isExpanded: true,
              decoration: InputDecoration(labelText: _t('Problem', 'مسئلہ', 'المشكلة'), border: const OutlineInputBorder()),
              items: ReaderPageReportService.issueTypes.map((issue) => DropdownMenuItem(value: issue,
                child: Text(_issueLabel(issue), maxLines: 2, overflow: TextOverflow.ellipsis))).toList(),
              onChanged: ReaderAnalyticsService.instance.change('quran_reader_screen.on_changed_2', editable ? (value) { if (value != null) setState(() { _issue = value; }); } : null)),
            const SizedBox(height: 14),
            TextField(controller: _description, enabled: editable, minLines: 3, maxLines: 5,
              maxLength: 1000, maxLengthEnforcement: MaxLengthEnforcement.enforced,
              decoration: InputDecoration(labelText: _t('Details (optional)', 'تفصیل (اختیاری)', 'التفاصيل (اختياري)'), border: const OutlineInputBorder())),
            Text(_t('Include page details only. Reports do not change the Quran automatically.',
              'صرف صفحے کی تفصیل دیں۔ اطلاع بھیجنے سے قرآن میں خودکار تبدیلی نہیں ہوتی۔',
              'أضف تفاصيل الصفحة فقط. لا تؤدي البلاغات إلى تغيير القرآن تلقائيًا.'), style: Theme.of(context).textTheme.bodySmall),
            if (_saved) ...[
              const SizedBox(height: 12),
              Text(_sent ? _t('Sent. The server confirmed your report.', 'بھیج دی گئی۔ سرور نے اطلاع کی تصدیق کردی۔', 'تم الإرسال. أكد الخادم بلاغك.')
                : _t('Saved on this device. Reopen this form or tap Retry to send pending reports.',
                    'اس ڈیوائس پر محفوظ ہے۔ باقی اطلاعات بھیجنے کے لیے یہ فارم دوبارہ کھولیں یا دوبارہ کوشش دبائیں۔',
                    'محفوظ على هذا الجهاز. أعد فتح النموذج أو اضغط إعادة المحاولة لإرسال البلاغات المعلقة.')),
              TextButton(onPressed: ReaderAnalyticsService.instance.action('quran_reader_screen.on_pressed_8', _busy ? null : () => setState(() {
                _saved = false; _sent = false; _clientReportId = null; _error = null; _description.clear();
              })), child: Text(_t('New report', 'نئی اطلاع', 'بلاغ جديد'))),
            ],
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 12),
              child: Text(_errorLabel(_error!), style: TextStyle(color: Theme.of(context).colorScheme.error))),
            if (_pending.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(_t('Pending reports: ${_pending.length}', 'باقی اطلاعات: ${_pending.length}', 'البلاغات المعلقة: ${_pending.length}'),
                style: Theme.of(context).textTheme.titleSmall),
              for (final report in _pending) Padding(padding: const EdgeInsets.only(top: 10), child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${report.editionKey} · ${report.pageNumber} · ${_issueLabel(report.issueType)}'),
                  if (report.lastError != null) Text(_errorLabel(report.lastError!), style: Theme.of(context).textTheme.bodySmall),
                ])),
              const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: ReaderAnalyticsService.instance.action('quran_reader_screen.on_pressed_9', _busy ? null : _retryPending), icon: const Icon(Icons.refresh),
                label: Text(_t('Retry pending reports', 'باقی اطلاعات دوبارہ بھیجیں', 'إعادة إرسال البلاغات المعلقة'))),
            ],
            if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          ]))),
        actions: [
          TextButton(onPressed: ReaderAnalyticsService.instance.action('quran_reader_screen.on_pressed_10', () => Navigator.pop(context)), child: Text(_t('Close', 'بند کریں', 'إغلاق'))),
          FilledButton(onPressed: ReaderAnalyticsService.instance.action('quran_reader_screen.on_pressed_11', editable ? _submit : null), child: Text(_t('Send report', 'اطلاع بھیجیں', 'إرسال البلاغ'))),
        ],
      ));
  }
}

class _ReaderLifecycleObserver extends WidgetsBindingObserver {
  _ReaderLifecycleObserver({
    required this.onSavePosition,
  });

  final VoidCallback onSavePosition;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      onSavePosition();
    }
  }
}
