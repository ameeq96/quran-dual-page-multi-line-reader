import '../../../../core/services/reader_voice_commands.dart';
import 'reader_voice_assistant.dart';
import '../../data/services/quran_juz_audio.dart';
import '../../data/services/quran_audio_service.dart';
import '../screens/reader_listening_tools_screen.dart';
import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'reader_searchable_dropdown.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../../../app/reader_localization.dart';
import 'reader_translation_drawer.dart' show ReaderStudySources;
import '../../../../app/reader_messages.dart';

import '../../../../app/app_theme.dart';
import '../../data/services/quran_study_data_source.dart';
import '../../domain/models/quran_page_verse.dart';
import '../controllers/quran_reader_controller.dart';
import '../models/reader_audio_state.dart';
import 'app_motion.dart';
import 'reader_app_bar.dart';
import 'reader_sheet_frame.dart';
import 'reader_audio_practice_panel.dart';

Future<void> showReaderAudioSheet(
  BuildContext context, {
  required QuranReaderController controller,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: false,
    builder: (context) {
      return FractionallySizedBox(
        heightFactor: 0.74,
        child: ReaderSheetFrame(
          child: ReaderAudioContent(
            controller: controller,
            showHandle: true,
          ),
        ),
      );
    },
  );
}

class QuranAudioScreen extends StatelessWidget {
  const QuranAudioScreen({
    super.key,
    required this.controller,
  });

  final QuranReaderController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        controller.settingsListenable,
        controller.experienceListenable,
      ]),
      builder: (context, _) {
        final settings = controller.settings;
        final experience = controller.experienceSettings;
        return Theme(
          data: settings.nightMode
              ? AppTheme.dark(
                  highContrast: experience.highContrastMode,
                  largerText: experience.largerTextMode,
                )
              : AppTheme.light(
                  highContrast: experience.highContrastMode,
                  largerText: experience.largerTextMode,
                ),
          child: Scaffold(
            appBar: AppBar(
              title: Text(tr(context, 'Recitation')),
              actions: const [ReaderVoiceControlButton()],
              centerTitle: false,
            ),
            body: SafeArea(
              child: ReaderAudioContent(
                controller: controller,
                showHandle: false,
              ),
            ),
          ),
        );
      },
    );
  }
}

class ReaderAudioContent extends StatefulWidget {
  const ReaderAudioContent({
    super.key,
    required this.controller,
    this.showHandle = true,
    this.voiceActive = true,
    this.surahOnly = false,
  });

  final QuranReaderController controller;
  final bool showHandle;
  final bool voiceActive;
  final bool surahOnly;
  @override
  State<ReaderAudioContent> createState() => _ReaderAudioContentState();
}

class _ReaderAudioContentState extends State<ReaderAudioContent> {
  QuranReaderController get controller => widget.controller;
  bool get showHandle => widget.showHandle;
  int _section = 0;
  bool _juzMode = false;
  int _selectedJuz = 1;
  List<Object?>? _selectionInputs;
  Widget? _selectionCard;

  Widget _selection(BuildContext context, int? chapterId, int? reciterId, Widget Function() build) {
    final inputs = <Object?>[
      controller, ReaderMessages.of(context).language, _juzMode, _selectedJuz,
      chapterId, reciterId, ...controller.chapters, ...controller.reciters,
      if (_juzMode) ...controller.juzEntries,
    ];
    if (_selectionCard == null || !listEquals(_selectionInputs, inputs)) {
      _selectionCard = build();
      _selectionInputs = inputs;
    }
    return _selectionCard!;
  }
  late final ReaderVoiceHandler _voiceHandler = _handleVoice;
  Future<bool> _handleVoice(ReaderVoiceIntent intent) async {
    if (!mounted || !widget.voiceActive || ModalRoute.of(context)?.isCurrent == false) return false;
    final target = intent.target;
    if (widget.surahOnly && (target == 'juzs' || target == 'listenJuz' || intent.command == ReaderVoiceCommand.juz)) return false;
    if (target == 'juzs' || target == 'surahs') {
      await controller.stopAudio();
      if (mounted) setState(() => _juzMode = target == 'juzs');
      return true;
    }
    if (intent.command == ReaderVoiceCommand.juz || target == 'listenJuz') {
      final number = intent.number;
      if (number == null || number < 1 || number > 30) return false;
      setState(() { _juzMode = true; _selectedJuz = number; });
      if (target == 'listenJuz') await controller.playSelectedJuz(number);
      return true;
    }
    if (target == 'playAudio' && _juzMode) { await controller.playSelectedJuz(_selectedJuz); return true; }
    if (intent.command == ReaderVoiceCommand.surah) {
      final matches = controller.chapters.where((c) => c.id == intent.number).toList();
      if (matches.length == 1) { setState(() => _juzMode = false); await controller.selectAudioChapter(matches.single); return true; }
    }
    return false;
  }
  @override
  void dispose() { ReaderVoiceCommands.unregisterReader(_voiceHandler); super.dispose(); }
  @override
  void initState() {
    super.initState();
    ReaderVoiceCommands.registerReader(_voiceHandler);
    final active = QuranJuzPlayback.forPlayer(controller.audioPracticeService);
    _juzMode = !widget.surahOnly && active != null;
    _selectedJuz = active?.juz ?? 1;
  }
  String _juzLabel(BuildContext context, int number) {
    final entries = controller.juzEntries.where((entry) => entry.number == number);
    if (entries.isEmpty) return '${tr(context,'Sipara / Juz')} $number';
    final entry = entries.first;
    return '$number. ${entry.name} · ${entry.nameArabic}';
  }


  Future<void> _skipAudio(int seconds) async {
    final audio = controller.audioState;
    if (audio.durationMillis <= 0 || audio.isLoading || audio.isBuffering) return;
    final target = (audio.positionMillis + seconds * 1000).clamp(0, audio.durationMillis);
    try { await controller.seekAudio(target / audio.durationMillis); }
    catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'Unable to seek. Please try again.')))); }
  }



  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DefaultTabController(length: 3, child: SafeArea(
      top: false,
      child: Column(children: [
        if (showHandle) ReaderSheetHeader(title: tr(context, 'Listen')),
        TabBar(isScrollable: true, onTap: ReaderAnalyticsService.instance.change('reader_audio_sheet.on_tap', (index) => setState(() => _section = index)),
          tabs: [Tab(text: tr(context, 'Listen')), Tab(text: tr(context, 'Repeat & timer')), Tab(text: tr(context, 'Offline'))]),
        Expanded(child: LayoutBuilder(
        builder: (context, constraints) {
          final compact =
              constraints.maxHeight < 520 || constraints.maxWidth < 600;
          final sectionGap = compact ? 12.0 : 16.0;
          final contentInset = constraints.maxWidth > 808
              ? (constraints.maxWidth - 760) / 2
              : 16.0;

          return AnimatedBuilder(
            animation: controller.pageListenable,
            builder: (context, _) {
              return ValueListenableBuilder<ReaderAudioState>(
                valueListenable: controller.audioListenable,
                builder: (context, audio, _) {
                  final chapter =
                      controller.chapterForId(audio.currentChapterId) ??
                          controller.selectedAudioChapter;
                  final hasError = audio.errorMessage != null &&
                      audio.errorMessage!.trim().isNotEmpty;

                  final translated = audio.selectedReciter?.id == QuranAudioService.kanzulIman.id;
                  final activeJuz = widget.surahOnly ? null : QuranJuzPlayback.forPlayer(controller.audioPracticeService);
                  final canSeek = audio.durationMillis > 0 && !audio.isLoading && !audio.isBuffering;
                  final playButton = Tooltip(
                    message: tr(context, audio.isPlaying ? 'Pause' : 'Play'),
                    excludeFromSemantics: true,
                    child: IconButton.filled(
                      style: IconButton.styleFrom(
                        minimumSize: const Size.square(60),
                        shape: const CircleBorder(),
                        backgroundColor: theme.colorScheme.primary,
                        foregroundColor: theme.colorScheme.onPrimary,
                      ),
                      iconSize: 34,
                      onPressed: ReaderAnalyticsService.instance.action('reader_audio_sheet.play_selected_surah', audio.isLoading || (!_juzMode && chapter == null)
                          ? null
                          : () {
                              if (_juzMode) { controller.playSelectedJuz(_selectedJuz); }
                              else { controller.playSelectedSurah(); }
                            }),
                      icon: Icon(
                        audio.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        semanticLabel: tr(context, audio.isPlaying ? 'Pause' : 'Play'),
                      ),
                    ),
                  );
                  final stopButton = Tooltip(
                    message: tr(context, 'Stop'),
                    excludeFromSemantics: true,
                    child: IconButton(
                      onPressed: ReaderAnalyticsService.instance.action('reader_audio_sheet.stop_audio', audio.currentChapterId == null && !audio.isLoading
                          ? null
                          : () {
                              controller.stopAudio();
                            }),
                      icon: Icon(Icons.stop_rounded, semanticLabel: tr(context, 'Stop')),
                    ),
                  );
                  final bookmarksButton = Tooltip(
                    message: tr(context, 'Audio bookmarks'),
                    excludeFromSemantics: true,
                    child: IconButton(
                      icon: Icon(Icons.bookmarks_outlined, semanticLabel: tr(context, 'Audio bookmarks')),
                      onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
                        builder: (_) => ReaderListeningToolsScreen(controller: controller, initialTab: 1))),
                    ),
                  );
                  final downloadButton = FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: ReaderAnalyticsService.instance.action('reader_audio_sheet.is_selected_audio_downloaded', chapter == null ||
                            audio.isDownloading ||
                            controller.isSelectedAudioDownloaded
                        ? null
                        : () {
                            controller.downloadSelectedAudio();
                          }),
                    icon: const Icon(Icons.download_rounded),
                    label: Text(
                      tr(context, audio.isDownloading
                          ? 'Downloading...'
                          : 'Download offline'),
                    ),
                  );
                  final removeDownloadButton = OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed:
                        ReaderAnalyticsService.instance.action('reader_audio_sheet.is_selected_audio_downloaded_2', chapter == null || !controller.isSelectedAudioDownloaded
                            ? null
                            : () {
                                controller.deleteSelectedAudioDownload();
                              }),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                    ),
                    label: Text(tr(context, 'Remove download')),
                  );

                  return SingleChildScrollView(
                    key: PageStorageKey('audio-section-$_section'),
                    padding: EdgeInsets.fromLTRB(
                      contentInset,
                      12,
                      contentInset,
                      MediaQuery.of(context).viewInsets.bottom + 24,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_section == 0) _selection(context, chapter?.id, audio.selectedReciter?.id, () => AppStagger(
                          index: 1,
                          child: ReaderSheetCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _AudioSectionLabel(label: tr(context, 'Your recitation')),
                                const SizedBox(height: 12),
                                if (!widget.surahOnly) SegmentedButton<bool>(
                                  segments: [ButtonSegment(value:false,label:Text(tr(context,'Surah'))),
                                    ButtonSegment(value:true,label:Text(tr(context,'Sipara / Juz')))],
                                  selected:{_juzMode}, onSelectionChanged:(selection) async {
                                    await controller.stopAudio();
                                    if (mounted) setState(()=>_juzMode=selection.single);
                                  }),
                                if (!widget.surahOnly) const SizedBox(height:12),
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(tr(context, 'With Urdu translation')),
                                  subtitle: Text(tr(context, 'Kanzul Iman')),
                                  value: translated,
                                  onChanged: controller.setKanzulAudio,
                                ),
                                if (translated)
                                  Text(_juzMode ? "${tr(context, 'Kanzul Iman')} · Alahazrat.net"
                                      : tr(context, 'Kanzul Iman · Abdul Razaq · Online only'))
                                else
                                  Text(tr(context, 'Search a name or number, choose a Qari, then press Play.')),
                                Text(tr(context, 'Calls or unplugging headphones pause recitation. Press Play when you are ready.')),
                                const SizedBox(height:12),
                                if (_juzMode) ReaderSearchableDropdown<int>(
                                  initialValue:_selectedJuz,
                                  decoration:InputDecoration(labelText:tr(context,'Sipara / Juz')),
                                  items:[for (var j=1;j<=30;j++) DropdownMenuItem(value:j,child:Text(_juzLabel(context,j),maxLines:2,overflow:TextOverflow.ellipsis))],
                                  onChanged:(value) async {
                                    if (value==null) return;
                                    await controller.stopAudio();
                                    if (mounted) setState(()=>_selectedJuz=value);
                                  }) else

                                ReaderSearchableDropdown<int>(
                                  initialValue: chapter?.id,
                                  isExpanded: true,
                                  menuMaxHeight: 360,
                                  decoration: InputDecoration(
                                    labelText: tr(context, 'Surah'),
                                    prefixIcon: const Icon(Icons.menu_book_outlined),
                                  ),
                                  selectedItemBuilder: (context) {
                                    return controller.chapters.map((entry) {
                                      return Align(
                                        alignment:
                                            AlignmentDirectional.centerStart,
                                        child: Text(
                                          '${entry.id}. ${ReaderMessages.of(context).surahName(simple: entry.nameSimple, arabic: entry.nameArabic)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      );
                                    }).toList(growable: false);
                                  },
                                  items: controller.chapters.map((entry) {
                                    return DropdownMenuItem<int>(
                                      value: entry.id,
                                      child: Text(
                                        '${entry.id}. ${ReaderMessages.of(context).surahName(simple: entry.nameSimple, arabic: entry.nameArabic)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    );
                                  }).toList(growable: false),
                                  onChanged: ReaderAnalyticsService.instance.change('reader_audio_sheet.chapters', (value) async {
                                    if (value == null) {
                                      return;
                                    }
                                    final selectedChapter =
                                        controller.chapters.firstWhere(
                                      (entry) => entry.id == value,
                                    );
                                    controller.selectAudioChapter(
                                      selectedChapter,
                                    );
                                  }),
                                ),
                                const SizedBox(height: 12),
                                if (!translated) ReaderSearchableDropdown<int>(
                                  initialValue: audio.selectedReciter?.id,
                                  isExpanded: true,
                                  menuMaxHeight: 320,
                                  decoration: InputDecoration(
                                    labelText: tr(context, 'Qari'),
                                    prefixIcon: const Icon(Icons.person_outline_rounded),
                                  ),
                                  selectedItemBuilder: (context) {
                                    return controller.reciters.map((reciter) {
                                      return Align(
                                        alignment:
                                            AlignmentDirectional.centerStart,
                                        child: Text(
                                          tr(context, reciter.displayName),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      );
                                    }).toList(growable: false);
                                  },
                                  items: controller.reciters.map((reciter) {
                                    return DropdownMenuItem<int>(
                                      value: reciter.id,
                                      child: Text(
                                        tr(context, reciter.displayName),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    );
                                  }).toList(growable: false),
                                  onChanged: ReaderAnalyticsService.instance.change('reader_audio_sheet.reciters', (value) async {
                                    if (value == null) {
                                      return;
                                    }
                                    final reciter =
                                        controller.reciters.firstWhere(
                                      (entry) => entry.id == value,
                                    );
                                    if (_juzMode) await controller.stopAudio();
                                    await controller.selectReciter(reciter);
                                  }),
                                ),
                              ],
                            ),
                          ),
                        )),
                        SizedBox(height: sectionGap),
                        if (_section == 0) AppStagger(
                          index: 2,
                          child: ReaderSheetCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _AudioSectionLabel(label: tr(context, 'Playback')),
                                if (!translated && audio.selectedReciter != null)
                                  Text('Quran Foundation · ${tr(context, audio.selectedReciter!.displayName)}',
                                      style: Theme.of(context).textTheme.bodySmall),
                                if (activeJuz != null && translated) Text(_juzLabel(context, activeJuz.juz)),
                                if (activeJuz != null && !translated) Text('${tr(context, 'Sipara / Juz')} ${activeJuz.juz} · ${chapter == null ? '' : ReaderMessages.of(context).surahName(simple: chapter.nameSimple, arabic: chapter.nameArabic)}'),
                                if (activeJuz != null && !translated) Text(tr(context,'Position within the current Surah section')),
                                const SizedBox(height: 4),
                                Directionality(textDirection: TextDirection.ltr,
                                  child: Semantics(label: tr(context, 'Audio position'), child: Slider(
                                  value: audio.progress,
                                  semanticFormatterCallback: (value) => tr(context, '{position} of {duration}', args: {
                                    'position': _spokenDuration(context, (value * audio.durationMillis).round()),
                                    'duration': _spokenDuration(context, audio.durationMillis),
                                  }),
                                  onChanged: ReaderAnalyticsService.instance.change('reader_audio_sheet.seek_audio', !canSeek
                                      ? null
                                      : (value) {
                                          controller.seekAudio(value);
                                        }),
                                ))),
                                Row(
                                  textDirection: TextDirection.ltr,
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      tr(context, _formatMillis(audio.positionMillis)),
                                      style: theme.textTheme.labelMedium?.copyWith(
                                        color: theme.colorScheme.primary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      tr(context, _formatMillis(audio.durationMillis)),
                                      style: theme.textTheme.labelMedium?.copyWith(
                                        color: theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                LayoutBuilder(builder: (context, bounds) {
                                  final narrow = bounds.maxWidth < 260;
                                  final transport = Wrap(
                                    textDirection: TextDirection.ltr,
                                    alignment: WrapAlignment.center,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    spacing: narrow ? 4 : ((bounds.maxWidth - 252) / 4).clamp(2.0, 18.0).toDouble(),
                                    children: [
                                      if (!narrow) stopButton,
                                      Tooltip(
                                        message: tr(context, 'Back 10 seconds'),
                                        excludeFromSemantics: true,
                                        child: IconButton(
                                          icon: Icon(Icons.replay_10_rounded, size: 28, semanticLabel: tr(context, 'Back 10 seconds')),
                                          onPressed: canSeek ? () => _skipAudio(-10) : null,
                                        ),
                                      ),
                                      playButton,
                                      Tooltip(
                                        message: tr(context, 'Forward 10 seconds'),
                                        excludeFromSemantics: true,
                                        child: IconButton(
                                          icon: Icon(Icons.forward_10_rounded, size: 28, semanticLabel: tr(context, 'Forward 10 seconds')),
                                          onPressed: canSeek ? () => _skipAudio(10) : null,
                                        ),
                                      ),
                                      if (!narrow) bookmarksButton,
                                    ],
                                  );
                                  if (!narrow) return transport;
                                  return Column(children: [
                                    transport,
                                    Wrap(spacing: 16, children: [stopButton, bookmarksButton]),
                                  ]);
                                }),
                                if (audio.isLoading || audio.isBuffering) ...[
                                  const SizedBox(height: 12),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(999),
                                    child: const LinearProgressIndicator(
                                      minHeight: 3,
                                    ),
                                  ),
                                ],
                                if (hasError) ...[
                                  const SizedBox(height: 12),
                                  Wrap(spacing: 8, runSpacing: 8, children: [
                                    FilledButton.tonalIcon(icon: const Icon(Icons.refresh_rounded), label: Text(tr(context, 'Retry')),
                                      onPressed: audio.isLoading ? null : () {
                                        if (_juzMode) { controller.playSelectedJuz(_selectedJuz); }
                                        else { controller.playSelectedSurah(forceReload: true); }
                                      }),
                                    if (!translated) TextButton.icon(icon: const Icon(Icons.offline_pin_outlined), label: Text(tr(context, 'Choose offline audio')),
                                      onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => ReaderListeningToolsScreen(controller: controller, initialTab: 2)))),
                                  ]),

                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.errorContainer,
                                      borderRadius:
                                          BorderRadius.circular(AppRadii.md),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Icon(
                                            Icons.error_outline_rounded,
                                            size: 20,
                                            color: theme
                                                .colorScheme.onErrorContainer,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              tr(context, _audioFailureMessage(audio.errorMessage!)),
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                color: theme.colorScheme
                                                    .onErrorContainer,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                if (!translated) Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.surfaceContainerLow,
                                    borderRadius:
                                        BorderRadius.circular(AppRadii.md),
                                    border: Border.all(
                                      color: theme.dividerColor
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                                  child: Row(children: [
                                    Icon(Icons.sync_rounded, size: 20, color: theme.colorScheme.primary),
                                    const SizedBox(width: 10),
                                    Expanded(child: Text(tr(context, controller.recitationFollowStatus), style: theme.textTheme.bodySmall)),
                                  ]),
                                ),
                                if (!translated) ReaderAudioVersePanel(verse: controller.currentAudioVerse),
                                if (!_juzMode) const SizedBox(height: 4),
                                if (!_juzMode) SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  value: !_juzMode && audio.repeatEnabled,
                                  onChanged: _juzMode ? null : ReaderAnalyticsService.instance.change('reader_audio_sheet.toggle_audio_repeat', (value) {
                                    controller.toggleAudioRepeat(value);
                                  }),
                                  title: Text(tr(context, 'Repeat selected surah')),
                                  subtitle: Text(
                                    tr(context, controller.hasAudioResumePoint
                                        ? 'Resume point: ${_formatMillis(controller.audioResumePositionMillis)}'
                                        : 'Playback will continue from the beginning.'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(height: sectionGap),
                        if (translated && _section != 0)
                          ReaderSheetCard(child: Text(tr(context, 'Switch to recitation only for offline audio and Ayah practice.'))),
                        if (_section == 1 && !_juzMode && !translated) AppStagger(
                          index: 3,
                          child: ReaderSheetCard(
                            child: ReaderAudioPracticePanel(
                              key: ValueKey('${audio.currentChapterId}:${audio.selectedReciter?.id}'),
                              service: controller.audioPracticeService,
                              audio: audio,
                              verseKey: controller.currentRecitationVerseKey,
                            ),
                          ),
                        ),
                        SizedBox(height: sectionGap),
                        if (_section == 1 && _juzMode) Text(tr(context,'Repeat and practice controls are available in Surah mode.')),
                        if (_section == 2 && _juzMode && !translated) ReaderSheetCard(child:Column(children:[
                          Text(tr(context,'Download the constituent Surahs with the same Qari in Travel mode before listening to a Sipara offline. Exact Ayah timings are required.')),
                          TextButton(onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>ReaderListeningToolsScreen(controller:controller,initialTab:2))),child:Text(tr(context,'Choose offline audio')))])),
                        if (_section == 2 && !_juzMode && !translated) AppStagger(
                          index: 4,
                          child: ReaderSheetCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: _AudioSectionLabel(
                                        label: tr(context, 'Listen offline'),
                                      ),
                                    ),
                                    if (controller.isSelectedAudioDownloaded)
                                      Chip(
                                        avatar: const Icon(
                                          Icons.offline_pin_rounded,
                                          size: 18,
                                        ),
                                        label: Text(tr(context, 'Available offline')),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                if (compact) ...[
                                  downloadButton,
                                  const SizedBox(height: 10),
                                  removeDownloadButton,
                                ] else
                                  Row(
                                    children: [
                                      Expanded(child: downloadButton),
                                      const SizedBox(width: 12),
                                      Expanded(child: removeDownloadButton),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          );
        },
      )),
    ])));
  }

  String _spokenDuration(BuildContext context, int millis) {
    final duration = Duration(milliseconds: millis);
    return tr(context, '{minutes} minutes {seconds} seconds', args: {
      'minutes': '${duration.inMinutes}', 'seconds': '${duration.inSeconds.remainder(60)}',
    });
  }

  String _formatMillis(int millis) {
    final duration = Duration(milliseconds: millis);
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hours = duration.inHours;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }
}

class ReaderAudioVersePanel extends StatefulWidget {
  const ReaderAudioVersePanel({super.key, required this.verse});

  final QuranPageVerse? verse;

  @override
  State<ReaderAudioVersePanel> createState() => _ReaderAudioVersePanelState();
}

class _ReaderAudioVersePanelState extends State<ReaderAudioVersePanel> {
  final _source = QuranStudyDataSource();
  bool _arabicReady = false;

  @override
  void initState() {
    super.initState();
    _loadArabic();
  }

  Future<void> _loadArabic() async {
    try {
      await _source.initialize();
      if (mounted) setState(() => _arabicReady = true);
    } catch (_) {
      // Keep the existing translations available if bundled Arabic cannot load.
    }
  }

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.verse;
    if (current == null) return const SizedBox.shrink();
    String? arabic;
    if (_arabicReady) {
      try {
        arabic = _source.verse(current.verseKey).arabic;
      } on FormatException {
        // An unavailable reference must never show the previous Ayah's Arabic.
      }
    }
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer.withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(AppRadii.md),
          border: Border.all(
            color: theme.colorScheme.primary.withValues(alpha: 0.16),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr(context, 'Audio Ayah'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  current.verseKey,
                  key: const ValueKey('audio-ayah-reference'),
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.titleSmall,
                ),
              ],
            ),
            if (arabic != null && arabic.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              SelectableText(
                arabic,
                key: const ValueKey('audio-ayah-ar'),
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.right,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontFamily: AppTheme.arabicFontFamily,
                  fontFamilyFallback: AppTheme.sourceArabicFontFallback,
                  height: 1.8,
                ),
              ),
            ],
            if (current.translationEn.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(tr(context, 'English'), style: theme.textTheme.labelMedium),
              const SizedBox(height: 4),
              SelectableText(
                current.translationEn,
                key: const ValueKey('audio-ayah-en'),
                textDirection: TextDirection.ltr,
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
              ),
            ],
            if (current.translationUr.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(tr(context, 'Urdu'), style: theme.textTheme.labelMedium),
              const SizedBox(height: 4),
              SelectableText(
                current.translationUr,
                key: const ValueKey('audio-ayah-ur'),
                textDirection: TextDirection.rtl,
                style: theme.textTheme.bodyMedium?.copyWith(height: AppTheme.scriptLineHeight(1.8)),
              ),
            ],
            if (current.translationEn.trim().isEmpty &&
                current.translationUr.trim().isEmpty) ...[
              const SizedBox(height: 10),
              const ReaderStudySources(),
            ],
          ],
        ),
      ),
    );
  }
}

class _AudioSectionLabel extends StatelessWidget {
  const _AudioSectionLabel({
    required this.label,
  });

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Text(
      tr(context, label),
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.secondary,
        fontWeight: FontWeight.w700,
        letterSpacing: AppTheme.scriptLetterSpacing(1.4),
      ),
    );
  }
}

String _audioFailureMessage(String error) {
  final message = error.toLowerCase();
  if (message.contains('ayah timings')) return 'Exact Ayah timings are unavailable for this Qari. Choose another Qari.';
  if (message.contains('quota') || message.contains('storage')) return 'Storage is full or unavailable. Free some space and try again.';
  if (message.contains('timeout') || message.contains('timed out')) return 'Audio took too long to load. Try again.';
  if (message.contains('socket') || message.contains('host lookup') || message.contains('xmlhttprequest') || message.contains('network')) return 'Check your internet connection and try again.';
  if (message.contains('missingplugin') || message.contains('unsupported')) return 'This audio feature is unavailable on this device.';
  return 'Unable to play or download this recitation. Try again or choose another Qari.';
}
