import '../widgets/reader_voice_assistant.dart';
import '../../../../core/services/system_ui_service.dart';
import '../../../../core/services/reader_file_export.dart';
import '../../data/services/reader_offline_audit_service.dart';
import '../../data/services/quran_juz_audio.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../app/reader_localization.dart';
import '../../../../core/services/reader_spoken_guide.dart';
import '../../../../core/services/reader_voice_commands.dart';
import '../../../../core/storage/reader_profile_store.dart';
import '../../data/services/reader_listening_store.dart';
import '../controllers/quran_reader_controller.dart';
import '../widgets/reader_audio_sheet.dart';
import 'reader_companion_screen.dart';

const readerListeningGuideText =
    'Welcome. Use Listen to choose a Surah and Qari, then press Play. Pause and Stop are always available in the audio controls. Use Resume listening to return to your saved position. Save an audio bookmark to name an exact place. Download your chosen Surahs before listening offline. With TalkBack, swipe to hear a control and double-tap to activate it. Enable the microphone only when you want to speak a command. Pause recitation before using voice control.';

class ReaderListeningToolsScreen extends StatefulWidget {
  const ReaderListeningToolsScreen(
      {super.key,
      required this.controller,
      this.initialTab = 0,
      this.store,
      this.guide,
      this.voice});
  final QuranReaderController controller;
  final int initialTab;
  final ReaderListeningStore? store;
  final ReaderSpokenGuide? guide;
  final ReaderVoiceCommands? voice;
  @override
  State<ReaderListeningToolsScreen> createState() =>
      _ReaderListeningToolsScreenState();
}

class _ReaderListeningToolsScreenState extends State<ReaderListeningToolsScreen>
    with WidgetsBindingObserver {
  late final _store = widget.store ??
      ReaderListeningStore(profileId: ReaderProfileStore.instance.activeId);
  late final _guide = widget.guide ?? ReaderSpokenGuide();
  late final _voice = widget.voice ?? ReaderVoiceCommands();
  late Future<void> _loading = _store.load();
  late int _tab = widget.initialTab.clamp(0, 3);
  bool _busy = false, _speakerTried = false;
  String? _status, _error;
  int? _offlineCount;
  Timer? _micLimit;
  bool get _active =>
      mounted && _store.profileId == ReaderProfileStore.instance.activeId;
  String _t(String key) => tr(context, key);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(_voice.stop());
      unawaited(_guide.stop());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _micLimit?.cancel();
    if (widget.voice == null) {
      _voice.dispose();
    } else {
      unawaited(_voice.stop());
    }
    if (widget.guide == null) {
      _guide.dispose();
    } else {
      unawaited(_guide.stop());
    }
    if (widget.store == null) _store.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || !_active) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (_active) {
        setState(() => _error = error is FormatException
            ? error.message
            : 'Unable to complete this action. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _quiet({bool stopMicrophone = false}) async {
    if (stopMicrophone) await ReaderVoiceCommands.stopActive();
    await ReaderSpokenGuide.stopActive();
    final audio = widget.controller.audioState;
    if (audio.isPlaying || audio.isLoading || audio.isBuffering) {
      await widget.controller.pauseAudio();
    }
  }

  Future<void> _say(bool test) => _run(() async {
        await _quiet(stopMicrophone: true);
        if (!_active || !mounted) return;
        if (test) setState(() => _speakerTried = true);
        final code = ReaderLocalizationScope.of(context).locale.languageCode;
        try {
          final completed = await _guide.speak(
              _t(test
                  ? 'This is the speaker test. If you can hear this guide, choose Heard it.'
                  : readerListeningGuideText),
              code == 'ur'
                  ? 'ur-PK'
                  : code == 'ar'
                      ? 'ar-SA'
                      : 'en-US');
          if (_active && completed && !test) await _store.markGuideSeen();
        } catch (_) {
          if (_active) {
            setState(() => _error =
                'Device speech is unavailable. Install a local voice for this language or use TalkBack.');
          }
        }
      });
  Future<void> _testMic() async {
    if (_voice.listening) {
      await _voice.stop();
      return;
    }
    await _run(() async {
      await _quiet(stopMicrophone: true);
      if (!_active || !mounted) return;
      setState(
          () => _status = 'Say Next page. This test will not change the page.');
      final code = ReaderLocalizationScope.of(context).locale.languageCode;
      await _voice.startIntent(
          code == 'ur'
              ? 'ur-PK'
              : code == 'ar'
                  ? 'ar-SA'
                  : 'en-US', (_) {
        if (_active) {
          setState(() => _status =
              'Supported command heard. No navigation was performed.');
        }
        unawaited(_voice.stop());
      });
      _micLimit?.cancel();
      _micLimit =
          Timer(const Duration(seconds: 20), () => unawaited(_voice.stop()));
    });
  }

  Future<void> _saveBookmark() async {
    final audio = widget.controller.audioState;
    final service = widget.controller.audioPracticeService;
    if (audio.currentChapterId == null ||
        audio.selectedReciter == null ||
        audio.durationMillis <= 0 ||
        audio.isLoading ||
        audio.isBuffering ||
        audio.errorMessage != null ||
        service.loadedChapterId != audio.currentChapterId ||
        service.loadedReciterId != audio.selectedReciter!.id) {
      setState(
          () => _error = 'Load a recitation before saving an audio bookmark.');
      return;
    }
    final originalPosition = audio.positionMillis + (QuranJuzPlayback.forPlayer(service)?.originalOffset.inMilliseconds ?? 0);
    await _quiet();
    if (!_active || !mounted) return;
    var name = '';
    String? label;
    label = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text(tr(context, 'Save audio bookmark')),
              content: TextField(
                  onChanged: (value) => name = value,
                  maxLength: 80,
                  autofocus: true,
                  decoration:
                      InputDecoration(labelText: tr(context, 'Bookmark name'))),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(tr(context, 'Cancel'))),
                FilledButton(
                    onPressed: () => Navigator.pop(context, name),
                    child: Text(tr(context, 'Save')))
              ],
            ));
    if (label == null || !_active) return;
    await _run(() => _store.addBookmark(
        name: label!,
        chapterId: audio.currentChapterId!,
        reciterId: audio.selectedReciter!.id,
        positionMillis: originalPosition));
  }

  Widget _button(String text, Future<void> Function() action,
          {bool enabled = true}) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52)),
              onPressed: enabled && !_busy ? action : null,
              child: Text(_t(text), textAlign: TextAlign.center)));
  List<Widget> _guideContent() => [
        SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(_t('Audio-first home')),
            subtitle: Text(_t(
                'Show simple Listen, Choose Surah and Resume listening buttons on Home.')),
            value:
                _store.audioFirst ?? MediaQuery.accessibleNavigationOf(context),
            onChanged: _busy
                ? null
                : (value) => _run(() => _store.setAudioFirst(value))),
        const SizedBox(height: 12),
        Text(_t(readerListeningGuideText)),
        const SizedBox(height: 16),
        _button(_store.guideSeen ? 'Replay guide' : 'Listen to guide',
            () => _say(false)),
        TextButton(
            onPressed: () async {
              await _guide.stop();
              if (!_active) return;
              try {
                await _store.markGuideSeen();
              } catch (_) {
                if (mounted) {
                  setState(() => _error =
                      'Unable to complete this action. Please try again.');
                }
              }
            },
            child: Text(_t('Skip guide'))),
        Text(_t('Hold the microphone to hear available controls. Hold again to stop.')),
        Text(_t(
            'The guide uses an installed local device voice. Quran recitation uses original recordings.')),
      ];
  List<Widget> _bookmarksContent() => [
        _button('Save audio bookmark', _saveBookmark),
        if (_store.bookmarks.isEmpty) Text(_t('No audio bookmarks yet.')),
        for (final mark in _store.bookmarks)
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(mark.name,
                            style: Theme.of(context).textTheme.titleMedium),
                        Text(tr(context,
                            'Surah {chapter} · Qari {reciter} · {time}',
                            args: {
                              'chapter': mark.chapterId,
                              'reciter': mark.reciterId,
                              'time':
                                  '${mark.positionMillis ~/ 60000}:${(mark.positionMillis ~/ 1000 % 60).toString().padLeft(2, '0')}'
                            })),
                        const SizedBox(height: 8),
                        _button(
                            'Resume listening',
                            () => _run(() async {
                                  await _quiet();
                                  if (_active) {
                                    await widget.controller.playAudioBookmark(
                                        chapterId: mark.chapterId,
                                        reciterId: mark.reciterId,
                                        positionMillis: mark.positionMillis);
                                  }
                                })),
                        _button('Delete bookmark', () async {
                          final remove = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                      title:
                                          Text(tr(context, 'Delete bookmark?')),
                                      content: Text(mark.name),
                                      actions: [
                                        TextButton(
                                            onPressed: () =>
                                                Navigator.pop(context, false),
                                            child: Text(tr(context, 'Cancel'))),
                                        FilledButton(
                                            onPressed: () =>
                                                Navigator.pop(context, true),
                                            child: Text(tr(context, 'Delete')))
                                      ]));
                          if (remove == true && _active) {
                            await _run(() => _store.removeBookmark(mark.id));
                          }
                        }),
                      ]))),
      ];
  Future<void> _duplicates() => _run(() async {
    final groups = await widget.controller.audioPracticeService.duplicateDownloads();
    if (!_active || !mounted) return;
    await showDialog<void>(context: context, builder: (dialog) => AlertDialog(
      title: Text(_t('Check duplicate audio')),
      content: SingleChildScrollView(child: Text(groups.isEmpty ? _t('No identical audio files found.') :
        [_t('Identical recordings · Qari:Surah'), ...groups.map((g) => g.join(' = ')),
          _t('Manage individual audio downloads in Travel mode. Reading progress and bookmarks are kept separately.')].join('\n\n'))),
      actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: Text(_t('Done')))]));
  });

  Future<void> _showAudioStorage() => _run(() async {
    final files = await widget.controller.audioPracticeService.downloadedAudioFiles();
    if (!_active || !mounted) return;
    final bytes = files.fold<int>(0, (sum, file) => sum + file.bytes);
    await showDialog<void>(context: context, builder: (dialog) => AlertDialog(
      title: Text(tr(dialog, 'Saved audio storage')),
      content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr(dialog, 'Audio downloads: {size} MB', args: {'size': (bytes / (1024 * 1024)).toStringAsFixed(1)})),
        const SizedBox(height: 12),
        for (final file in files) ListTile(contentPadding: EdgeInsets.zero,
          title: Text(widget.controller.chapterForId(file.chapterId)?.nameSimple ?? '${file.chapterId}'),
          subtitle: Text('${tr(dialog, 'Qari')} ${file.reciterId} · ${(file.bytes / (1024 * 1024)).toStringAsFixed(1)} MB')),
        Text(tr(dialog, 'Manage individual audio downloads in Travel mode. Reading progress and bookmarks are kept separately.')),
      ]))), actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: Text(tr(dialog, 'Done')))],
    ));
  });

  List<Widget> _offlineContent() => [
        _button('Saved audio storage', _showAudioStorage),
        _button('Check duplicate audio', _duplicates),
        Text(_t(
            'Choose Surahs and a Qari in Travel mode, download them, then check saved audio here.')),
        const SizedBox(height: 16),
        _button(
            'Choose offline audio',
            () => _run(() async {
                  await _quiet();
                  if (!_active || !mounted) return;
                  await Navigator.of(context).push<void>(MaterialPageRoute(
                      builder: (_) => ReaderCompanionScreen(
                          controller: widget.controller)));
                })),
        _button(
            'Check saved audio',
            () => _run(() async {
                  final keys = await widget.controller.audioPracticeService
                      .downloadedChapterKeys();
                  var available = 0;
                  for (final key in keys) {
                    final parts = key.split('-');
                    if (parts.length == 2 &&
                        await widget.controller.audioPracticeService
                            .isChapterDownloaded(
                                reciterId: int.parse(parts[0]),
                                chapterId: int.parse(parts[1]))) {
                      available++;
                    }
                  }
                  if (_active) setState(() => _offlineCount = available);
                })),
        if (_offlineCount != null)
          Text(tr(context, 'Saved audio files: {count}',
              args: {'count': _offlineCount!})),
        Text(_t(
            'Only saved files count as offline audio. Test playback with your connection off before travelling.')),
      ];
  Future<void> _showAppHealth() => _run(() async {
    final app = await SystemUiService.appInfo();
    int? scanBytes, audioCount;
    var currentScan = 'not checked';
    try { await widget.controller.refreshDownloadStorage(); scanBytes = widget.controller.packStorageInfo?.installedBytes; } catch (_) {}
    try { audioCount = (await widget.controller.audioPracticeService.downloadedAudioFiles()).length; } catch (_) {}
    try {
      final page = widget.controller.currentPage;
      if (page.usesImage) {
        final audit = await ReaderOfflineAuditService().check(pages: [page]);
        currentScan = audit.complete ? 'ready (current page only)' : 'missing or unreadable (current page only)';
      } else { currentScan = 'text mode; scan check not run'; }
    } catch (_) {}
    if (!_active || !mounted) return;
    final report = SystemUiService.healthSummary(app: app, scanBytes: scanBytes, audioFiles: audioCount, scanCheck: currentScan);
    await showDialog<void>(context: context, builder: (dialog) => AlertDialog(
      title: Text(tr(dialog, 'App health & support')),
      content: SizedBox(width: 520, child: SingleChildScrollView(child: SelectableText(report))),
      actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: Text(tr(dialog, 'Close'))),
        FilledButton.icon(icon: const Icon(Icons.share_outlined), label: Text(tr(dialog, 'Share health report')),
          onPressed: () async {
            try { await exportReaderFile(fileName: 'quran-app-health.txt', contents: report, mimeType: 'text/plain', subject: 'Quran app health'); }
            catch (_) { if (dialog.mounted) ScaffoldMessenger.of(dialog).showSnackBar(SnackBar(content: Text(tr(dialog, 'Unable to share health report. Please try again.')))); }
          })],
    ));
  });

  List<Widget> _checksContent() => [
        _button('App health & support', _showAppHealth),
        Text(_t(
            'These checks need your confirmation; they do not certify your screen reader or microphone automatically.')),
        const SizedBox(height: 16),
        _button('Test speaker', () => _say(true)),
        Wrap(spacing: 12, children: [
          TextButton(
              onPressed: _speakerTried
                  ? () => setState(() => _status = 'Sound confirmed by you.')
                  : null,
              child: Text(_t('Heard it'))),
          TextButton(
              onPressed: _speakerTried
                  ? () => setState(() => _status =
                      'Sound not heard. Check media volume and the installed voice.')
                  : null,
              child: Text(_t('Not heard')))
        ]),
        _button('Check labelled button', () async {
          setState(() => _status = 'Button activated.');
        }),
        _button(
            _voice.listening ? 'Stop microphone' : 'Test microphone', _testMic),
        Text(_t(
            'Enable TalkBack on your device, swipe to this button and double-tap. On the web, use your screen reader.')),
      ];
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: Listenable.merge([_store, _guide, _voice]),
      builder: (context, _) => DefaultTabController(
          length: 4,
          initialIndex: widget.initialTab.clamp(0, 3),
          child: Scaffold(
            appBar: AppBar(
                actions: const [ReaderVoiceControlButton()],
                title: Text(_t('Listening & accessibility')),
                bottom: TabBar(
                    isScrollable: true,
                    onTap: (tab) {
                      unawaited(_voice.stop());
                      unawaited(_guide.stop());
                      setState(() {
                        _tab = tab;
                        _status = null;
                        _error = null;
                      });
                    },
                    tabs: [
                      for (final title in [
                        'Guide',
                        'Audio bookmarks',
                        'Offline',
                        'Checks'
                      ])
                        Tab(text: _t(title))
                    ])),
            body: FutureBuilder<void>(
                future: _loading,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                        child: _button('Retry', () async {
                      setState(() => _loading = _store.load());
                    }));
                  }
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final message = _error ??
                      (_voice.error != null
                          ? 'Speech is unavailable. Check the installed speech language.'
                          : _status);
                  return Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 760),
                          child: LayoutBuilder(
                              builder:
                                  (context, constraints) => Column(children: [
                                        if (message != null)
                                          ConstrainedBox(
                                              constraints: BoxConstraints(
                                                  maxHeight:
                                                      constraints.maxHeight *
                                                          .35),
                                              child: SingleChildScrollView(
                                                  child: Padding(
                                                      padding:
                                                          const EdgeInsets.fromLTRB(
                                                              20, 12, 20, 4),
                                                      child: Semantics(
                                                          liveRegion: true,
                                                          child: Text(
                                                              _t(message),
                                                              style: TextStyle(
                                                                  color: _error ==
                                                                          null
                                                                      ? null
                                                                      : Theme.of(context)
                                                                          .colorScheme
                                                                          .error)))))),
                                        if (_guide.active)
                                          TextButton(
                                              onPressed: _guide.stop,
                                              child: Text(_t('Stop guide'))),
                                        Expanded(
                                            child: ListView(
                                                padding:
                                                    const EdgeInsets.all(20),
                                                children: [
                                              ...switch (_tab) {
                                                0 => _guideContent(),
                                                1 => _bookmarksContent(),
                                                2 => _offlineContent(),
                                                _ => _checksContent()
                                              },
                                              const SizedBox(height: 12),
                                              _button(
                                                  'Open recitation controls',
                                                  () => _run(() async {
                                                        await _voice.stop();
                                                        await _guide.stop();
                                                        if (!_active ||
                                                            !context.mounted) {
                                                          return;
                                                        }
                                                        await Navigator.of(context).push<
                                                                void>(
                                                            MaterialPageRoute(
                                                                builder: (_) =>
                                                                    QuranAudioScreen(
                                                                        controller:
                                                                            widget.controller)));
                                                      }),
                                                  enabled: widget.controller
                                                      .isAudioEnabled),
                                            ])),
                                      ]))));
                }),
            bottomNavigationBar: AnimatedBuilder(
                animation: widget.controller.audioListenable,
                builder: (context, _) => SafeArea(
                    top: false,
                    child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 12,
                            children: [
                              Tooltip(
                                message: _t('Pause'),
                                excludeFromSemantics: true,
                                child: IconButton(
                                    onPressed:
                                        widget.controller.audioState.isPlaying
                                            ? widget.controller.pauseAudio
                                            : null,
                                    icon: Icon(Icons.pause_rounded, semanticLabel: _t('Pause'))),
                              ),
                              Tooltip(
                                message: _t('Stop'),
                                excludeFromSemantics: true,
                                child: IconButton(
                                    onPressed: widget.controller.audioState
                                                .currentChapterId !=
                                            null
                                        ? widget.controller.stopAudio
                                        : null,
                                    icon: Icon(Icons.stop_rounded, semanticLabel: _t('Stop'))),
                              ),
                            ])))),
          )));
}
