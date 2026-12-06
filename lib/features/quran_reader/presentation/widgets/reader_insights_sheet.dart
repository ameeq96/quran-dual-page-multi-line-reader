import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'reader_bookmarks_sheet.dart';
import 'package:flutter/material.dart';

import '../../../../app/reader_localization.dart';
import '../../../../app/reader_messages.dart';
import 'package:flutter/scheduler.dart';

import '../../../../app/app_theme.dart';
import '../../domain/models/reader_bookmark.dart';
import '../../domain/models/reader_settings.dart';
import '../controllers/quran_reader_controller.dart';
import 'app_motion.dart';
import 'reader_app_bar.dart';
import 'reader_skeleton.dart';
import 'reader_sheet_frame.dart';

enum _StudySection { translation, tafsir, notes }

enum _TranslationPane {
  english('English'),
  urdu('Urdu');

  const _TranslationPane(this.label);

  final String label;
}

Future<void> showReaderInsightsSheet(
  BuildContext context, {
  required QuranReaderController controller,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: false,
    builder: (context) {
      return FractionallySizedBox(
        heightFactor: 0.94,
        child: ReaderSheetFrame(
          child: ReaderInsightsContent(
            controller: controller,
            showHandle: true,
          ),
        ),
      );
    },
  );
}

class QuranInsightsScreen extends StatelessWidget {
  const QuranInsightsScreen({
    super.key,
    required this.controller,
    this.onSelectPage,
  });

  final QuranReaderController controller;
  final Future<void> Function(int pageNumber)? onSelectPage;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ReaderSettings>(
      valueListenable: controller.settingsListenable,
      builder: (context, settings, _) {
        return Theme(
          data: settings.nightMode ? AppTheme.dark() : AppTheme.light(),
          child: Scaffold(
            body: SafeArea(
              child: ReaderInsightsContent(
                controller: controller,
                showHandle: false,
                onSelectPage: onSelectPage ??
                    (pageNumber) async {
                      Navigator.of(context).pop(pageNumber);
                    },
              ),
            ),
          ),
        );
      },
    );
  }
}

class ReaderInsightsContent extends StatefulWidget {
  const ReaderInsightsContent({
    super.key,
    required this.controller,
    this.showHandle = true,
    this.onSelectPage,
  });

  final QuranReaderController controller;
  final bool showHandle;
  final Future<void> Function(int pageNumber)? onSelectPage;

  @override
  State<ReaderInsightsContent> createState() => _ReaderInsightsContentState();
}

class _ReaderInsightsContentState extends State<ReaderInsightsContent> {
  late Future<String?> _chapterInfoFuture;
  late Future<String?> _tafsirFuture;
  late final TextEditingController _noteController;
  late String _studyContextKey;
  final Map<String, String> _noteDrafts = <String, String>{};
  bool _contextRefreshScheduled = false;
  late double _dailyTargetDraft;
  String _selectedBookmarkFolder = 'General';
  _TranslationPane _pane = _TranslationPane.english;
  _StudySection _section = _StudySection.translation;

  @override
  void initState() {
    super.initState();
    _studyContextKey = _currentStudyContextKey;
    _chapterInfoFuture = widget.controller.loadCurrentChapterInfo();
    _tafsirFuture = widget.controller.loadCurrentTafsirExcerpt();
    _noteController = TextEditingController(
      text:
          widget.controller.noteForPage(widget.controller.currentPageNumber) ??
              '',
    );
    _dailyTargetDraft = widget.controller.dailyTargetPages.toDouble();
    _listenForContextChanges(widget.controller);
  }

  String get _currentStudyContextKey {
    final controller = widget.controller;
    final settings = controller.settings;
    return '${settings.mushafEdition.storageValue}|${settings.preferImageMode}|${controller.currentPageNumber}';
  }

  void _listenForContextChanges(QuranReaderController controller) {
    controller.pageListenable.addListener(_handleStudyContextChanged);
    controller.settingsListenable.addListener(_handleStudyContextChanged);
  }

  void _stopListeningForContextChanges(QuranReaderController controller) {
    controller.pageListenable.removeListener(_handleStudyContextChanged);
    controller.settingsListenable.removeListener(_handleStudyContextChanged);
  }

  void _handleStudyContextChanged() {
    if (!mounted) return;
    if (WidgetsBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      if (_contextRefreshScheduled) return;
      _contextRefreshScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _contextRefreshScheduled = false;
        _refreshStudyContext();
      });
      return;
    }
    _refreshStudyContext();
  }

  void _refreshStudyContext() {
    if (!mounted) return;
    final nextKey = _currentStudyContextKey;
    if (nextKey == _studyContextKey) return;
    _noteDrafts[_studyContextKey] = _noteController.text;
    setState(() {
      _studyContextKey = nextKey;
      _chapterInfoFuture = widget.controller.loadCurrentChapterInfo();
      _tafsirFuture = widget.controller.loadCurrentTafsirExcerpt();
      _noteController.text = _noteDrafts[nextKey] ??
          widget.controller.noteForPage(widget.controller.currentPageNumber) ?? '';
    });
  }

  Future<void> _saveCurrentNote() async {
    if (_studyContextKey != _currentStudyContextKey) {
      _handleStudyContextChanged();
      return;
    }
    _noteDrafts[_studyContextKey] = _noteController.text;
    await widget.controller.saveNoteForCurrentPage(_noteController.text);
  }

  @override
  void didUpdateWidget(covariant ReaderInsightsContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _stopListeningForContextChanges(oldWidget.controller);
      _noteDrafts.clear();
      _studyContextKey = _currentStudyContextKey;
      _chapterInfoFuture = widget.controller.loadCurrentChapterInfo();
      _tafsirFuture = widget.controller.loadCurrentTafsirExcerpt();
      _noteController.text =
          widget.controller.noteForPage(widget.controller.currentPageNumber) ?? '';
      _dailyTargetDraft = widget.controller.dailyTargetPages.toDouble();
      _listenForContextChanges(widget.controller);
    }
  }

  @override
  void dispose() {
    _stopListeningForContextChanges(widget.controller);
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        widget.controller.pageListenable,
        widget.controller.audioListenable,
        widget.controller.contentListenable,
      ]),
      builder: (context, _) {
        final theme = Theme.of(context);
        final size = MediaQuery.of(context).size;
        final compact = size.width < 420 || size.height < 760;
        const pagePadding = 16.0;
        final sectionGap = compact ? 12.0 : 14.0;
        final controller = widget.controller;
        final insight = controller.currentPageInsight;
        final chapter = controller.currentChapterSummary;
        final currentBookmark =
            controller.bookmarkForPage(controller.currentPageNumber);
        final translation = _pane == _TranslationPane.english
            ? insight?.translationEn ?? ''
            : insight?.translationUr ?? '';

        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
            ),
            // Built eagerly (the section count is small) so entrance animations
            // play once instead of replaying when a card scrolls back in.
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                pagePadding,
                widget.showHandle ? 12 : 8,
                pagePadding,
                compact ? 16 : 20,
              ),
              child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ReaderSheetHeader(
                  title: chapter == null
                      ? tr(context, 'Reading insights')
                      : ReaderMessages.of(context).surahName(
                          simple: chapter.nameSimple,
                          arabic: chapter.nameArabic,
                        ),
                  subtitle: tr(context, controller.studyScopeLabel),
                  showHandle: widget.showHandle,
                ),
                if (controller.isStudySurahScoped) ...[
                  const SizedBox(height: 8),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(AppRadii.md),
                      border: Border.all(
                        color: theme.dividerColor.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              tr(context, controller.scanMappingNotice),
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                SegmentedButton<_StudySection>(showSelectedIcon: false, segments: [
                  ButtonSegment(value: _StudySection.translation, label: Text(tr(context, 'Translation'))),
                  ButtonSegment(value: _StudySection.tafsir, label: Text(tr(context, 'Tafsir'))),
                  ButtonSegment(value: _StudySection.notes, label: Text(tr(context, 'Notes'))),
                ], selected: {_section}, onSelectionChanged: (value) => setState(() { _section = value.first; })),
                const SizedBox(height: 14),
                if (_section == _StudySection.notes) ...[
                _SectionCard(
                  staggerIndex: 0,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, 'Current page actions'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: ReaderAnalyticsService.instance.action('reader_insights_sheet.toggle_favorite_page', () {
                              controller.toggleFavoritePage();
                            }),
                            icon: Icon(
                              controller.isCurrentPageFavorite
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                            ),
                            label: Text(
                              tr(context, controller.isCurrentPageFavorite
                                  ? 'Favorited page'
                                  : 'Favorite page'),
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: ReaderAnalyticsService.instance.action('reader_insights_sheet.toggle_bookmark_current_page', () {
                              controller.toggleBookmarkCurrentPage(
                                _selectedBookmarkFolder,
                              );
                            }),
                            icon: Icon(
                              controller.isCurrentPageBookmarked
                                  ? Icons.bookmark_rounded
                                  : Icons.bookmark_add_outlined,
                            ),
                            label: Text(
                              tr(context, controller.isCurrentPageBookmarked
                                  ? 'Bookmarked page'
                                  : 'Bookmark page'),
                            ),
                          ),
                          if (controller.hasActiveAudioSelection)
                            Chip(
                              avatar: const Icon(
                                Icons.headphones_rounded,
                                size: 18,
                              ),
                              label: Text(
                                tr(context, controller.hasAudioResumePoint
                                    ? 'Resume audio at ${_formatMillis(controller.audioResumePositionMillis)}'
                                    : 'Audio ready for this recitation'),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        tr(context, currentBookmark == null
                            ? 'Bookmark shelf'
                            : 'Saved in ${currentBookmark.folder}'),
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [...controller.bookmarkFolders.map((folder) {
                          return ChoiceChip(
                            label: Text(folder),
                            selected: _selectedBookmarkFolder == folder,
                            onSelected: ReaderAnalyticsService.instance.change('reader_insights_sheet.on_selected', (_) {
                              setState(() {
                                _selectedBookmarkFolder = folder;
                              });
                            }),
                          );
                        }),
                          ActionChip(avatar: const Icon(Icons.create_new_folder_outlined, size: 18),
                            label: Text(tr(context, 'New bookmark folder')),
                            onPressed: ReaderAnalyticsService.instance.action('reader_insights_sheet.on_pressed', () async {
                              final folder = await showReaderBookmarkFolderDialog(context, controller);
                              if (mounted && folder != null) setState(() => _selectedBookmarkFolder = folder);
                            })),
                        ],
                      ),
                    ],
                  ),
                ),
                SizedBox(height: sectionGap),
                _SectionCard(
                  staggerIndex: 1,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, 'Daily reading target'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        tr(context, 'Set your target, then use the khatam plans below to pace your reading.'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Slider(
                        value: _dailyTargetDraft.clamp(1, 40),
                        min: 1,
                        max: 40,
                        divisions: 39,
                        label: ReaderMessages.of(context).pages(
                          _dailyTargetDraft.round(),
                        ),
                        onChanged: ReaderAnalyticsService.instance.change('reader_insights_sheet.on_changed', (value) {
                          setState(() {
                            _dailyTargetDraft = value;
                          });
                        }),
                        onChangeEnd: ReaderAnalyticsService.instance.change('reader_insights_sheet.set_daily_target_pages', (value) {
                          widget.controller.setDailyTargetPages(value.round());
                        }),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [7, 15, 30, 60].map((days) {
                          return _PlanChip(
                            days: days,
                            pagesPerDay: controller.plannedPagesPerDay(days),
                          );
                        }).toList(growable: false),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: sectionGap),
                if (insight != null)
                  _SectionCard(
                    staggerIndex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(context, controller.isStudySurahScoped ? 'Surah markers' : 'Mushaf markers'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ...insight.juzNumbers.map(
                              (value) => _MarkerChip(label: tr(context, 'Juz $value')),
                            ),
                            ...insight.hizbNumbers.map(
                              (value) => _MarkerChip(label: tr(context, 'Hizb $value')),
                            ),
                            ...insight.rubElHizbNumbers.map(
                              (value) => _MarkerChip(label: tr(context, 'Rub $value')),
                            ),
                            ...insight.rukuNumbers.map(
                              (value) => _MarkerChip(label: tr(context, 'Ruku $value')),
                            ),
                            ...insight.manzilNumbers.map(
                              (value) => _MarkerChip(label: tr(context, 'Manzil $value')),
                            ),
                            if (insight.hasSajdah)
                              _MarkerChip(label: tr(context, 'Sajdah ayah')),
                          ],
                        ),
                      ],
                    ),
                  ),
                SizedBox(height: sectionGap),
                _SectionCard(
                  staggerIndex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, 'Saved pages'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        tr(context, 'Bookmarks and favorite pages stay available across sessions.'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _SavedGroup(
                        title: tr(context, 'Bookmarks'),
                        emptyLabel: 'No bookmarks added yet.',
                        children: controller.bookmarksByFolder.entries
                            .where((entry) => entry.value.isNotEmpty)
                            .map((entry) {
                          return _FolderBookmarkGroup(
                            folder: entry.key,
                            bookmarks: entry.value,
                            onOpenPage: _openPage,
                            onDelete: controller.removeBookmark,
                          );
                        }).toList(growable: false),
                      ),
                      const SizedBox(height: 12),
                      _SavedGroup(
                        title: tr(context, 'Favorites'),
                        emptyLabel: 'No favorite pages yet.',
                        children: controller.favoritePages.map((pageNumber) {
                          return InputChip(
                            label: Text(tr(context, 'Page $pageNumber')),
                            onPressed: ReaderAnalyticsService.instance.action('reader_insights_sheet.open_page', () => _openPage(pageNumber)),
                            onDeleted: () {
                              controller.toggleFavoritePage(pageNumber);
                            },
                          );
                        }).toList(growable: false),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: sectionGap),
                ],
                if (_section == _StudySection.translation) ...[
                _SectionCard(
                  staggerIndex: 0,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, controller.isStudySurahScoped ? 'Surah translation' : 'Page translation'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SegmentedButton<_TranslationPane>(
                        showSelectedIcon: false,
                        segments: _TranslationPane.values
                            .map(
                              (value) => ButtonSegment<_TranslationPane>(
                                value: value,
                                label: Text(tr(context, value.label)),
                              ),
                            )
                            .toList(growable: false),
                        selected: <_TranslationPane>{_pane},
                        onSelectionChanged: (selection) {
                          setState(() {
                            _pane = selection.first;
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      SelectableText(
                        translation.isEmpty ? tr(context, 'Translation is unavailable for this selection.') : translation,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          height: _pane == _TranslationPane.urdu ? 1.8 : 1.6,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: sectionGap),
                ],
                if (_section == _StudySection.tafsir) ...[
                _FutureTextSection(
                  title: tr(context, 'Surah overview'),
                  future: _chapterInfoFuture,
                  staggerIndex: 0,
                ),
                SizedBox(height: sectionGap),
                _FutureTextSection(
                  title: tr(context, 'Tafsir excerpt'),
                  future: _tafsirFuture,
                  staggerIndex: 1,
                ),
                SizedBox(height: sectionGap),
                ],
                if (_section == _StudySection.notes) ...[
                _SectionCard(
                  staggerIndex: 4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, 'Page note'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _noteController,
                        minLines: 3,
                        maxLines: 5,
                        decoration: InputDecoration(
                          hintText: tr(context, 'Add a personal note for this page'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                          ),
                          onPressed: ReaderAnalyticsService.instance.action('reader_insights_sheet.save_current_note', _saveCurrentNote),
                          icon: const Icon(Icons.edit_note_rounded),
                          label: Text(tr(context, 'Save note')),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: sectionGap),
                _SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, 'Recent pages'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: controller.readingHistory.map((entry) {
                          return ActionChip(
                            label: Text(tr(context, 'Page ${entry.pageNumber}')),
                            onPressed: ReaderAnalyticsService.instance.action('reader_insights_sheet.open_page_2', () => _openPage(entry.pageNumber)),
                          );
                        }).toList(growable: false),
                      ),
                    ],
                  ),
                ),
                ],
              ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openPage(int pageNumber) async {
    if (widget.onSelectPage != null) {
      await widget.onSelectPage!(pageNumber);
      return;
    }
    Navigator.of(context).pop();
    await widget.controller.jumpToPage(pageNumber);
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

class _PlanChip extends StatelessWidget {
  const _PlanChip({
    required this.days,
    required this.pagesPerDay,
  });

  final int days;
  final int pagesPerDay;

  @override
  Widget build(BuildContext context) {
    return Chip(
      label: Text(
        ReaderMessages.of(context).dayPlanPace(days, pagesPerDay),
      ),
    );
  }
}

class _SavedGroup extends StatelessWidget {
  const _SavedGroup({
    required this.title,
    required this.emptyLabel,
    required this.children,
  });

  final String title;
  final String emptyLabel;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(context, title),
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        if (children.isEmpty)
          Text(
            tr(context, emptyLabel),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: children,
          ),
      ],
    );
  }
}

class _FolderBookmarkGroup extends StatelessWidget {
  const _FolderBookmarkGroup({
    required this.folder,
    required this.bookmarks,
    required this.onOpenPage,
    required this.onDelete,
  });

  final String folder;
  final List<ReaderBookmark> bookmarks;
  final Future<void> Function(int pageNumber) onOpenPage;
  final Future<void> Function(int pageNumber) onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              folder,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: bookmarks.map((bookmark) {
                return InputChip(
                  label: Text(bookmark.label),
                  onPressed: ReaderAnalyticsService.instance.action('reader_insights_sheet.on_pressed_2', () {
                    onOpenPage(bookmark.pageNumber);
                  }),
                  onDeleted: () {
                    onDelete(bookmark.pageNumber);
                  },
                );
              }).toList(growable: false),
            ),
          ],
        ),
      ),
    );
  }
}

class _FutureTextSection extends StatelessWidget {
  const _FutureTextSection({
    required this.title,
    required this.future,
    this.staggerIndex,
  });

  final String title;
  final Future<String?> future;
  final int? staggerIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return _SectionCard(
      staggerIndex: staggerIndex,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(context, title),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          FutureBuilder<String?>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const ReaderSkeletonLines(
                  lineCount: 4,
                  lineHeight: 12,
                  spacing: 10,
                  lastLineWidthFactor: 0.68,
                );
              }
              final text = snapshot.data;
              if (text == null || text.trim().isEmpty) {
                return Text(
                  tr(context, 'No additional content is available right now.'),
                  style: theme.textTheme.bodyMedium,
                );
              }
              return SelectableText(
                text,
                style: theme.textTheme.bodyMedium?.copyWith(height: AppTheme.scriptLineHeight(1.6)),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.child,
    this.staggerIndex,
  });

  final Widget child;

  /// Entrance order for the first few cards of a tab; null leaves the card
  /// static.
  final int? staggerIndex;

  @override
  Widget build(BuildContext context) {
    final card = ReaderSheetCard(child: child);
    final index = staggerIndex;
    return index == null ? card : AppStagger(index: index, child: card);
  }
}

class _MarkerChip extends StatelessWidget {
  const _MarkerChip({
    required this.label,
  });

  final String label;

  @override
  Widget build(BuildContext context) {
    return Chip(
      label: Text(tr(context, label)),
      visualDensity: VisualDensity.compact,
    );
  }
}
