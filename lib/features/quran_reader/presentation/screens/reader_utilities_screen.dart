import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import '../widgets/reader_voice_assistant.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/reader_localization.dart';
import '../../data/services/reader_tajweed_lessons.dart';
import '../../domain/models/reader_history_entry.dart';
import '../../domain/models/reader_settings.dart';
import '../controllers/quran_reader_controller.dart';
import 'quran_asset_packs_screen.dart';
import 'reader_companion_screen.dart';

List<ReaderHistoryEntry> readerHistoryForDays(
    Iterable<ReaderHistoryEntry> entries, int? days, DateTime now) {
  final cutoff = days == null
      ? null
      : DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: days - 1));
  final result = entries.where((entry) {
    final date = DateTime.tryParse(entry.viewedAtIso)?.toLocal();
    return date != null &&
        !date.isAfter(now) &&
        (cutoff == null || !date.isBefore(cutoff));
  }).toList();
  result.sort((a, b) =>
      DateTime.parse(b.viewedAtIso).compareTo(DateTime.parse(a.viewedAtIso)));
  return result;
}

class ReaderUtilitiesScreen extends StatefulWidget {
  const ReaderUtilitiesScreen(
      {super.key, required this.controller, required this.onOpenPage, this.initialTab = 0});
  final QuranReaderController controller;
  final Future<void> Function(int page) onOpenPage;
  final int initialTab;
  @override
  State<ReaderUtilitiesScreen> createState() => _ReaderUtilitiesScreenState();
}

class _ReaderUtilitiesScreenState extends State<ReaderUtilitiesScreen> {
  int? _days = 7;
  bool _busy = false;
  late var _audio =
      widget.controller.audioPracticeService.downloadedAudioFiles();
  String _t(String text) => tr(context, text);

  Future<void> _open(ReaderHistoryEntry entry) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.controller.openHistoryEntry(entry);
      if (!mounted) return;
      Navigator.of(context).pop();
      await widget.onOpenPage(entry.pageNumber);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(_t(
                'Download this Mushaf edition before opening its history.'))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(int reciter, int chapter) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text(_t('Remove download?')),
              content: Text(_t('You can download this audio again later.')),
              actions: [
                TextButton(
                    onPressed: ReaderAnalyticsService.instance.action('reader_utilities_screen.on_pressed', () => Navigator.pop(context, false)),
                    child: Text(_t('Cancel'))),
                FilledButton(
                    onPressed: ReaderAnalyticsService.instance.action('reader_utilities_screen.on_pressed_2', () => Navigator.pop(context, true)),
                    child: Text(_t('Remove download')))
              ],
            ));
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.controller.removeAudioDownload(reciter, chapter);
      if (mounted) {
        setState(() => _audio =
            widget.controller.audioPracticeService.downloadedAudioFiles());
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_t('Unable to remove download.'))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final history = readerHistoryForDays(
        widget.controller.allReadingHistory, _days, DateTime.now());
    return ReaderAnalyticsScreen(name: 'reader_utilities', child: DefaultTabController(
        length: 3,
        initialIndex: widget.initialTab.clamp(0, 2),
        child: Scaffold(
          appBar: AppBar(
              title: Text(_t('Reader tools')),
              actions: [const ReaderVoiceControlButton(), IconButton(tooltip: _t('Reading companion'), icon: const Icon(Icons.travel_explore),
                onPressed: ReaderAnalyticsService.instance.action('reader_utilities_screen.on_pressed_3', () => Navigator.push(context, MaterialPageRoute<void>(
                  builder: (_) => ReaderCompanionScreen(controller: widget.controller)))))],
              bottom: TabBar(isScrollable: true, tabs: [
                Tab(text: _t('Reading history')),
                Tab(text: _t('Tajweed guide')),
                Tab(text: _t('Audio downloads')),
              ])),
          body: ReaderAnalyticsTabs(source: 'reader_utilities_screen', child: TabBarView(children: [
            ListView(padding: const EdgeInsets.all(20), children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final days in <int?>[7, 30, null])
                  ChoiceChip(
                      label: Text(_t(days == 7
                          ? 'Last 7 days'
                          : days == 30
                              ? 'Last 30 days'
                              : 'All history')),
                      selected: _days == days,
                      onSelected: ReaderAnalyticsService.instance.change('reader_utilities_screen.on_selected', (_) => setState(() => _days = days))),
              ]),
              const SizedBox(height: 16),
              if (history.isEmpty)
                Text(_t('Your reading history will appear here.')),
              for (final entry in history)
                Card(
                    child: ListTile(
                  minVerticalPadding: 12,
                  leading: const Icon(Icons.history),
                  title: Text(
                      '${_t('Page')} ${entry.pageNumber} · ${_t(entry.edition.label)}'),
                  subtitle: Text(MaterialLocalizations.of(context)
                      .formatMediumDate(
                          DateTime.parse(entry.viewedAtIso).toLocal())),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: ReaderAnalyticsService.instance.action('reader_utilities_screen.open', _busy ? null : () => _open(entry)),
                )),
            ]),
            ListView(padding: const EdgeInsets.all(20), children: [
              Text(_t(
                  'Study prompts for practice with a qualified teacher. Letter patterns below are not Quran quotations. Original scans are unchanged.')),
              const SizedBox(height: 12),
              for (final lesson in readerTajweedLessons)
                Card(
                    child: ExpansionTile(
                  title: Text(_t(lesson.title)),
                  childrenPadding: const EdgeInsets.all(16),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_t(lesson.summary)),
                    const SizedBox(height: 12),
                    Semantics(
                        label: _t('Practice letters'),
                        child: Text(lesson.letters,
                            textDirection: TextDirection.rtl,
                            style: Theme.of(context).textTheme.headlineMedium)),
                    const SizedBox(height: 12),
                    Text(_t(
                        'Source: Understand Al-Qur’an Academy — Learn Tajweed, The Easy Way.')),
                    SelectableText(lesson.source),
                    TextButton.icon(
                        onPressed: ReaderAnalyticsService.instance.action('reader_utilities_screen.on_pressed_4', () async {
                          await Clipboard.setData(
                              ClipboardData(text: lesson.source));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                content: Text(_t('Source link copied.'))));
                          }
                        }),
                        icon: const Icon(Icons.copy),
                        label: Text(_t('Copy source link'))),
                  ],
                )),
            ]),
            FutureBuilder(
                future: _audio,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                        child: TextButton(
                            onPressed: ReaderAnalyticsService.instance.action('reader_utilities_screen.audio_practice_service', () => setState(() {
                                  _audio = widget
                                      .controller.audioPracticeService
                                      .downloadedAudioFiles();
                                })),
                            child: Text(_t('Retry'))));
                  }
                  final files = snapshot.data ?? const [];
                  final chapterNames = {
                    for (final chapter in widget.controller.chapters)
                      chapter.id: ReaderLocalizationScope.of(context)
                          .properName(chapter.nameSimple,
                              arabic: chapter.nameArabic)
                  };
                  final reciterNames = {
                    for (final reciter in widget.controller.reciters)
                      reciter.id: reciter.displayName
                  };
                  final bytes =
                      files.fold<int>(0, (sum, file) => sum + file.bytes);
                  return ListView(padding: const EdgeInsets.all(20), children: [
                    Text(
                        '${_t('Audio storage')}: ${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                        onPressed: ReaderAnalyticsService.instance.action('reader_utilities_screen.on_pressed_5', () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                                builder: (_) => QuranAssetPacksScreen(
                                    controller: widget.controller)))),
                        icon: const Icon(Icons.download_outlined),
                        label: Text(_t('Manage Quran editions'))),
                    const SizedBox(height: 12),
                    Text(_t('Only the recitations listed below are saved offline. Other audio needs internet.')),
                    const SizedBox(height: 12),
                    if (files.isEmpty) Text(_t('No downloaded audio.')),
                    for (final file in files)
                      Card(
                          child: ListTile(
                        minVerticalPadding: 12,
                        title: Text(chapterNames[file.chapterId] ??
                            '${_t('Surah')} ${file.chapterId}'),
                        isThreeLine: true,
                        subtitle: Text(
                            '${reciterNames[file.reciterId] ?? '${_t('Qari')} ${file.reciterId}'}\n${(file.bytes / (1024 * 1024)).toStringAsFixed(1)} MB'),
                        trailing: IconButton(
                            tooltip: _t('Remove download'),
                            onPressed: ReaderAnalyticsService.instance.action('reader_utilities_screen.remove', _busy
                                ? null
                                : () => _remove(file.reciterId, file.chapterId)),
                            icon: const Icon(Icons.delete_outline)),
                      )),
                  ]);
                }),
          ])),
        )));
  }
}
