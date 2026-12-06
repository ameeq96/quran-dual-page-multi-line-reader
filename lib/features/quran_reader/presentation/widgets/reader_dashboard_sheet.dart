import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'package:flutter/material.dart';

import '../../../../app/reader_localization.dart';
import '../../../../app/reader_messages.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../app/app_theme.dart';
import '../../../../core/services/reader_file_export.dart';
import '../controllers/quran_reader_controller.dart';
import 'app_motion.dart';
import 'app_page_header.dart';
import 'reader_sheet_frame.dart';

Future<void> showReaderDashboardSheet(
  BuildContext context, {
  required QuranReaderController controller,
  required VoidCallback onOpenGrowthHub,
  required VoidCallback onOpenSearch,
  required VoidCallback onOpenInsights,
  required VoidCallback onOpenAudio,
  required VoidCallback onOpenAiStudio,
  required VoidCallback onOpenPageStrip,
  required VoidCallback onOpenCompare,
  required VoidCallback onOpenKanzulStudy,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: false,
    builder: (context) {
      return FractionallySizedBox(
        heightFactor: 0.92,
        child: ReaderSheetFrame(
          child: ReaderDashboardContent(
            controller: controller,
            onOpenGrowthHub: onOpenGrowthHub,
            onOpenSearch: onOpenSearch,
            onOpenInsights: onOpenInsights,
            onOpenAudio: onOpenAudio,
            onOpenAiStudio: onOpenAiStudio,
            onOpenPageStrip: onOpenPageStrip,
            onOpenCompare: onOpenCompare,
            onOpenKanzulStudy: onOpenKanzulStudy,
            showHandle: true,
            closeOnAction: true,
          ),
        ),
      );
    },
  );
}

class QuranDashboardScreen extends StatelessWidget {
  const QuranDashboardScreen({
    super.key,
    required this.controller,
    required this.onOpenGrowthHub,
    required this.onOpenSearch,
    required this.onOpenInsights,
    required this.onOpenAudio,
    required this.onOpenAiStudio,
    required this.onOpenPageStrip,
    required this.onOpenCompare,
    required this.onOpenKanzulStudy,
    this.onSelectPage,
  });

  final QuranReaderController controller;
  final VoidCallback onOpenGrowthHub;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenInsights;
  final VoidCallback onOpenAudio;
  final VoidCallback onOpenAiStudio;
  final VoidCallback onOpenPageStrip;
  final VoidCallback onOpenCompare;
  final VoidCallback onOpenKanzulStudy;
  final Future<void> Function(int pageNumber)? onSelectPage;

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
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 940),
                  child: ReaderDashboardContent(
                    controller: controller,
                    onOpenGrowthHub: onOpenGrowthHub,
                    onOpenSearch: onOpenSearch,
                    onOpenInsights: onOpenInsights,
                    onOpenAudio: onOpenAudio,
                    onOpenAiStudio: onOpenAiStudio,
                    onOpenPageStrip: onOpenPageStrip,
                    onOpenCompare: onOpenCompare,
                    onOpenKanzulStudy: onOpenKanzulStudy,
                    showHandle: false,
                    closeOnAction: false,
                    onSelectPage:
                        onSelectPage ??
                        (pageNumber) async {
                          Navigator.of(context).pop(pageNumber);
                        },
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class ReaderDashboardContent extends StatelessWidget {
  const ReaderDashboardContent({
    super.key,
    required this.controller,
    required this.onOpenGrowthHub,
    required this.onOpenSearch,
    required this.onOpenInsights,
    required this.onOpenAudio,
    required this.onOpenAiStudio,
    required this.onOpenPageStrip,
    required this.onOpenCompare,
    required this.onOpenKanzulStudy,
    this.showHandle = true,
    this.closeOnAction = true,
    this.onSelectPage,
  });

  final QuranReaderController controller;
  final VoidCallback onOpenGrowthHub;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenInsights;
  final VoidCallback onOpenAudio;
  final VoidCallback onOpenAiStudio;
  final VoidCallback onOpenPageStrip;
  final VoidCallback onOpenCompare;
  final VoidCallback onOpenKanzulStudy;
  final bool showHandle;
  final bool closeOnAction;
  final Future<void> Function(int pageNumber)? onSelectPage;

  Future<void> _handleAction(BuildContext context, VoidCallback action) async {
    if (closeOnAction) {
      Navigator.of(context).pop();
    }
    action();
  }

  Future<void> _handlePageOpen(BuildContext context, int pageNumber) async {
    if (onSelectPage != null) {
      await onSelectPage!(pageNumber);
      return;
    }
    Navigator.of(context).pop();
    await controller.jumpToPage(pageNumber);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        controller.pageListenable,
        controller.contentListenable,
      ]),
      builder: (context, _) {
        final theme = Theme.of(context);
        final size = MediaQuery.of(context).size;
        final compact = size.width < 420 || size.height < 760;
        final pagePadding = compact ? 16.0 : 24.0;
        final sectionGap = compact ? 16.0 : 20.0;
        final chapter = controller.currentChapterSummary;
        final bookmarksByFolder = controller.bookmarksByFolder;
        final nonEmptyBookmarkFolders = bookmarksByFolder.entries
            .where((entry) => entry.value.isNotEmpty)
            .toList(growable: false);
        final activityKeys = controller.recentActivityDateKeys;
        final activityCounts = controller.readingActivityCounts;

        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              pagePadding,
              showHandle ? (compact ? 10 : 12) : 4,
              pagePadding,
              compact ? 12 : 14,
            ),
            child: ListView(
              children: [
                if (showHandle) ...[
                  Center(
                    child: Container(
                      width: 54,
                      height: 5,
                      decoration: BoxDecoration(
                        color: theme.dividerColor.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  SizedBox(height: sectionGap),
                ],
                AppPageHeader(
                  eyebrow: tr(context, 'YOUR READING JOURNAL'),
                  title: tr(context, 'A steady connection.'),
                  subtitle: chapter == null
                      ? ReaderMessages.of(context).continueFromPage(
                          controller.currentPageNumber,
                        )
                      : ReaderMessages.of(context).continueFromSurahPage(
                          ReaderMessages.of(context).surahName(
                            simple: chapter.nameSimple,
                            arabic: chapter.nameArabic,
                          ),
                          controller.currentPageNumber,
                        ),
                  icon: Icons.auto_stories_rounded,
                  compact: showHandle,
                  backTooltip: tr(context, 'Back'),
                  onBack: showHandle
                      ? null
                      : () => Navigator.of(context).maybePop(),
                ),
                SizedBox(height: sectionGap),
                AppStagger(index: 0, child: _DashboardCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _EvenGrid(
                        minItemWidth: 136,
                        children: [
                          if (controller.isPlansPacksEnabled)
                            _QuickActionButton(
                              icon: Icons.insights_outlined,
                              label: tr(context, 'Plans'),
                              onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.on_pressed', () =>
                                  _handleAction(context, onOpenGrowthHub))!,
                            ),
                          _QuickActionButton(
                            icon: Icons.search_rounded,
                            label: tr(context, 'Search'),
                            onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.on_pressed_2', () =>
                                _handleAction(context, onOpenSearch))!,
                          ),
                          if (controller.isInsightsEnabled)
                            _QuickActionButton(
                              icon: Icons.auto_stories_outlined,
                              label: tr(context, 'Insights'),
                              onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.on_pressed_3', () =>
                                  _handleAction(context, onOpenInsights))!,
                            ),
                          if (controller.isAudioEnabled)
                            _QuickActionButton(
                              icon: Icons.headphones_rounded,
                              label: tr(context, 'Audio'),
                              onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.on_pressed_4', () =>
                                  _handleAction(context, onOpenAudio))!,
                            ),
                          if (controller.isAiStudioEnabled)
                            _QuickActionButton(
                              icon: Icons.auto_awesome_rounded,
                              label: tr(context, 'AI Studio'),
                              onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.on_pressed_5', () =>
                                  _handleAction(context, onOpenAiStudio))!,
                            ),
                          if (controller.isPageStripEnabled)
                            _QuickActionButton(
                              icon: Icons.photo_library_outlined,
                              label: tr(context, 'Pages'),
                              onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.on_pressed_6', () =>
                                  _handleAction(context, onOpenPageStrip))!,
                            ),
                          if (controller.isCompareEnabled)
                            _QuickActionButton(
                              icon: Icons.compare_rounded,
                              label: tr(context, 'Compare'),
                              onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.on_pressed_7', () =>
                                  _handleAction(context, onOpenCompare))!,
                            ),
                          if (controller.isKanzulStudyEnabled)
                            _QuickActionButton(
                              icon: Icons.translate_rounded,
                              label: tr(context, 'Kanzul study'),
                              onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.on_pressed_8', () =>
                                  _handleAction(context, onOpenKanzulStudy))!,
                            ),
                        ],
                      ),
                    ],
                  ),
                )),
                SizedBox(height: sectionGap),
                AppStagger(index: 1, child: _DashboardCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, 'Reading rhythm'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _EvenGrid(
                        minItemWidth: 124,
                        children: [
                          _InfoPill(
                            label: tr(context, 'Streak'),
                            value: ReaderMessages.of(context).dayCount(
                              controller.readingStreakCount,
                            ),
                          ),
                          _InfoPill(
                            label: tr(context, 'Today'),
                            value: ReaderMessages.of(context).pagesOfTarget(
                              controller.dailyProgressPages,
                              controller.dailyTargetPages,
                            ),
                          ),
                          _InfoPill(
                            label: tr(context, 'Favorites'),
                            value: '${controller.favoritePages.length}',
                          ),
                          _InfoPill(
                            label: tr(context, 'Bookmarks'),
                            value: '${controller.bookmarks.length}',
                          ),
                          _InfoPill(
                            label: tr(context, 'Offline audio'),
                            value: '${controller.downloadedAudioCount}',
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        _dailyStatus(context),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: controller.isDailyTargetComplete
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: List<Widget>.generate(7, (index) {
                          final date = DateTime.now().subtract(
                            Duration(days: 6 - index),
                          );
                          final key = _dateKey(date);
                          return _DayDot(
                            label: _shortDay(context, date.weekday),
                            active: activityKeys.contains(key),
                            today: index == 6,
                          );
                        }),
                      ),
                      const SizedBox(height: 16),
                      _MonthHeatmap(activityCounts: activityCounts),
                    ],
                  ),
                )),
                SizedBox(height: sectionGap),
                AppStagger(index: 2, child: _DashboardCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, 'Khatam plans'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [7, 15, 30, 60].map((days) {
                          return Chip(
                            // Read-only: the compact size lets two plans
                            // share a row on a phone.
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            label: Text(
                              ReaderMessages.of(context).planPace(
                                days,
                                controller.plannedPagesPerDay(days),
                              ),
                            ),
                          );
                        }).toList(growable: false),
                      ),
                    ],
                  ),
                )),
                SizedBox(height: sectionGap),
                AppStagger(index: 3, child: _DashboardCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, 'Saved places'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (nonEmptyBookmarkFolders.isEmpty)
                        Text(
                          tr(context, 'No bookmarked pages yet.'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        )
                      else
                        ...nonEmptyBookmarkFolders.map((entry) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _FolderSection(
                              title: entry.key,
                              emptyLabel: 'No pages in this folder yet.',
                              children: entry.value.map((bookmark) {
                                return ActionChip(
                                  label: Text(
                                    bookmark.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.on_pressed_9', () => _handlePageOpen(
                                    context,
                                    bookmark.pageNumber,
                                  )),
                                );
                              }).toList(growable: false),
                            ),
                          );
                        }),
                      _FolderSection(
                        title: tr(context, 'Favorites'),
                        emptyLabel: 'No favorite pages yet.',
                        children: controller.favoritePages.map((pageNumber) {
                          return ActionChip(
                            label: Text(tr(context, 'Page $pageNumber')),
                            onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.on_pressed_10', () =>
                                _handlePageOpen(context, pageNumber)),
                          );
                        }).toList(growable: false),
                      ),
                    ],
                  ),
                )),
                SizedBox(height: sectionGap),
                _DashboardCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, 'Export'),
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
                            onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.copy_to_clipboard', () {
                              _copyToClipboard(
                                context,
                                controller.buildCurrentPageReference(),
                                'Current page reference copied.',
                              );
                            }),
                            icon: const Icon(Icons.copy_rounded),
                            label: Text(tr(context, 'Copy page ref')),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.copy_to_clipboard_2', () {
                              _copyToClipboard(
                                context,
                                controller.buildReadingSummary(),
                                'Reading summary copied.',
                              );
                            }),
                            icon: const Icon(Icons.summarize_outlined),
                            label: Text(tr(context, 'Copy summary')),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.share_text', () {
                              _shareText(
                                context,
                                controller.buildReadingSummary(),
                                subject: 'Mushaf Reader summary',
                              );
                            }),
                            icon: const Icon(Icons.share_outlined),
                            label: Text(tr(context, 'Share summary')),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.share_notes_export', () {
                              _shareNotesExport(context);
                            }),
                            icon: const Icon(Icons.upload_file_outlined),
                            label: Text(tr(context, 'Export notes')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _shareText(
    BuildContext context,
    String text, {
    required String subject,
  }) async {
    await Share.share(
      text,
      subject: subject,
    );
  }

  Future<void> _shareNotesExport(BuildContext context) async {
    final notes = controller.pageNotes.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final bookmarks = controller.bookmarks;
    final buffer = StringBuffer()
      ..writeln('Mushaf Reader Export')
      ..writeln()
      ..writeln(controller.buildReadingSummary())
      ..writeln()
      ..writeln('Bookmarks');

    if (bookmarks.isEmpty) {
      buffer.writeln('None');
    } else {
      for (final bookmark in bookmarks) {
        buffer.writeln(
          '- [${bookmark.folder}] ${bookmark.label} (Page ${bookmark.pageNumber})',
        );
      }
    }

    buffer
      ..writeln()
      ..writeln('Notes');

    if (notes.isEmpty) {
      buffer.writeln('None');
    } else {
      for (final entry in notes) {
        buffer
          ..writeln('Page ${entry.key}')
          ..writeln(entry.value)
          ..writeln();
      }
    }

    try {
      await exportReaderFile(fileName: 'mushaf_reader_export.txt', contents: buffer.toString(), mimeType: 'text/plain', subject: 'Mushaf Reader export');
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'Notes export failed: $error'))));
    }
  }

  void _copyToClipboard(
    BuildContext context,
    String text,
    String confirmation,
  ) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr(context, confirmation))),
    );
  }

  String _dateKey(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  String _shortDay(BuildContext context, int weekday) {
    return ReaderMessages.of(context).narrowWeekday(
      weekday,
      platform: MaterialLocalizations.of(context).narrowWeekdays[weekday % 7],
    );
  }

  /// Today's progress in words; mirrors the controller's status label.
  String _dailyStatus(BuildContext context) {
    final messages = ReaderMessages.of(context);
    if (controller.dailyProgressPages <= 0) {
      return tr(context, 'Not started yet');
    }
    if (controller.dailyProgressExtraPages > 0) {
      return messages.targetCompleteWithExtra(
        controller.dailyProgressExtraPages,
      );
    }
    if (controller.isDailyTargetComplete) {
      return tr(context, 'Target complete');
    }
    return messages.pagesLeft(controller.dailyProgressRemainingPages);
  }
}

class _MonthHeatmap extends StatelessWidget {
  const _MonthHeatmap({
    required this.activityCounts,
  });

  final Map<String, int> activityCounts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = DateTime.now();
    final cells = List<DateTime>.generate(
      28,
      (index) => today.subtract(Duration(days: 27 - index)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(context, 'Last 28 days'),
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: cells.map((date) {
            final key = _dateKeyForCell(date);
            final count = activityCounts[key] ?? 0;
            final active = count > 0;
            return Tooltip(
              message: '${date.day}/${date.month}: $count reading event(s)',
              child: Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: active
                      ? count >= 3
                          ? theme.colorScheme.primary
                          : count == 2
                              ? theme.colorScheme.primaryContainer
                              : theme.colorScheme.secondaryContainer
                      : theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  tr(context, '${date.day}'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: active
                        ? count >= 3
                            ? theme.colorScheme.onPrimary
                            : theme.colorScheme.onSurface
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            );
          }).toList(growable: false),
        ),
      ],
    );
  }

  String _dateKeyForCell(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }
}

class _DashboardCard extends StatelessWidget {
  const _DashboardCard({
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        boxShadow: AppDecor.of(context).cardShadow,
        border: Border.all(
          color: theme.dividerColor,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: child,
      ),
    );
  }
}

class _QuickActionButton extends StatelessWidget {
  const _QuickActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: ReaderAnalyticsService.instance.action('reader_dashboard_sheet.on_pressed_11', onPressed),
      style: OutlinedButton.styleFrom(
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 12, 12),
      ),
      icon: Icon(icon, size: 18),
      label: Text(
        tr(context, label),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// Lays its children out in equal-width columns so a group of actions or
/// stats reads as one tidy grid instead of a ragged wrap. An odd trailing
/// child takes the full row.
class _EvenGrid extends StatelessWidget {
  const _EvenGrid({required this.children, required this.minItemWidth});

  final List<Widget> children;
  final double minItemWidth;

  static const double _gap = 10;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final scaledMin =
            minItemWidth * MediaQuery.textScalerOf(context).scale(1);
        final columns = ((width + _gap) / (scaledMin + _gap))
            .floor()
            .clamp(1, children.isEmpty ? 1 : children.length);
        final rows = <Widget>[];
        for (var start = 0; start < children.length; start += columns) {
          final end = (start + columns).clamp(0, children.length);
          final cells = children.sublist(start, end);
          if (rows.isNotEmpty) {
            rows.add(const SizedBox(height: _gap));
          }
          rows.add(
            // Cells in a row share the tallest height, so a label that
            // needs two lines does not leave its neighbour shorter.
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, cell) in cells.indexed) ...[
                    if (index > 0) const SizedBox(width: _gap),
                    Expanded(child: cell),
                  ],
                  // Keep a short last row on the column grid, except a
                  // single leftover cell, which takes the full row.
                  if (cells.length > 1)
                    for (var i = cells.length; i < columns; i++) ...[
                      const SizedBox(width: _gap),
                      const Expanded(child: SizedBox.shrink()),
                    ],
                ],
              ),
            ),
          );
        }
        return Column(mainAxisSize: MainAxisSize.min, children: rows);
      },
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: 112,
        minHeight: 84,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.dividerColor),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr(context, label),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              // Keeps every tile one line tall so rows stay level.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  tr(context, value),
                  maxLines: 1,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayDot extends StatelessWidget {
  const _DayDot({
    required this.label,
    required this.active,
    required this.today,
  });

  final String label;
  final bool active;
  final bool today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = active
        ? theme.colorScheme.primary
        : theme.colorScheme.surfaceContainerHighest;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr(context, label),
          style: theme.textTheme.labelSmall?.copyWith(
            color: today ? theme.colorScheme.primary : null,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          width: today ? 20 : 16,
          height: today ? 20 : 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: today
                ? Border.all(
                    color: theme.colorScheme.primary,
                    width: 1.5,
                  )
                : null,
          ),
        ),
      ],
    );
  }
}

class _FolderSection extends StatelessWidget {
  const _FolderSection({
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
          title,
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
