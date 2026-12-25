import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import '../widgets/reader_voice_assistant.dart';
import '../widgets/reader_searchable_dropdown.dart';
import 'package:flutter/material.dart';

import '../../../../app/app_theme.dart';
import '../../../../app/reader_localization.dart';
import '../../../../app/reader_messages.dart';
import '../../../../core/services/reader_file_export.dart';
import '../../data/services/quran_study_data_source.dart';
import '../../domain/models/reader_growth_models.dart';
import '../../domain/models/reader_settings.dart';
import '../controllers/quran_reader_controller.dart';
import '../widgets/app_motion.dart';
import '../widgets/reader_reminder_settings.dart';
import '../widgets/reader_local_data_settings.dart';
import 'reader_utilities_screen.dart';
import 'reader_companion_screen.dart';

class QuranGrowthHubScreen extends StatefulWidget {
  const QuranGrowthHubScreen({
    super.key,
    required this.controller,
    this.onSelectPage,
    this.initialTab = 0,
  });

  final QuranReaderController controller;
  final Future<void> Function(int pageNumber)? onSelectPage;
  final int initialTab;
  @override
  State<QuranGrowthHubScreen> createState() => _QuranGrowthHubScreenState();
}

class _QuranGrowthHubScreenState extends State<QuranGrowthHubScreen> with SingleTickerProviderStateMixin {
  QuranReaderController get controller => widget.controller;
  Future<void> Function(int pageNumber)? get onSelectPage => widget.onSelectPage;
  late int _section = widget.initialTab.clamp(0, 4);
  late final TabController _tabs = TabController(length: 5, vsync: this, initialIndex: _section);
  @override
  void dispose() { _tabs.dispose(); super.dispose(); }


  int _revisionSurah = 1;
  int _revisionDays = 7;
  bool _savingRevision = false;

  Future<void> _saveSurahRevision(int chapter, int days) async {
    if (_savingRevision) return;
    setState(() => _savingRevision = true);
    try {
      await controller.scheduleSurahRevision(chapter, days);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr(context, 'Unable to save revision schedule.'))));
      }
    } finally {
      if (mounted) setState(() => _savingRevision = false);
    }
  }

  Widget _readingTimeCard(BuildContext context) {
    final time = controller.readingTime;
    final now = DateTime.now();
    final today = now.toIso8601String().substring(0, 10);
    String report(int days) {
      final start = DateTime(now.year, now.month, now.day - days + 1).toIso8601String().substring(0, 10);
      final entries = time.entries.where((e) => e.key.compareTo(start) >= 0 &&
          e.key.compareTo(today) <= 0 && e.value > 0);
      final ms = entries.fold<int>(0, (total, e) => total + e.value);
      return tr(context, 'Last {days} days · {active} active · {minutes} min',
          args: {'days': days, 'active': entries.length, 'minutes': ms ~/ 60000});
    }
    final seconds = (time[today] ?? 0) ~/ 1000;
    final dates = time.keys.toList()..sort((a, b) => b.compareTo(a));
    return Padding(padding: const EdgeInsets.only(bottom: 16), child: _HubCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr(context, 'Reading time'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(tr(context, 'Today: {minutes} min {seconds} sec',
          args: {'minutes': seconds ~/ 60, 'seconds': seconds % 60}),
          style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(report(7)),
        Text(report(30)),
        const SizedBox(height: 8),
        Text(tr(context, 'Time with the Quran reader open. Pauses when you leave the reader or background the app.')),
        for (final date in dates.where((date) => date != today).take(6))
          ListTile(contentPadding: EdgeInsets.zero,
            title: Text(MaterialLocalizations.of(context).formatMediumDate(DateTime.parse(date))),
            trailing: Text(tr(context, '{minutes} min', args: {'minutes': time[date]! ~/ 60000}))),
      ]),
    ));
  }

  Widget _surahRevisionCard(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16), child: _HubCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr(context, 'Surah revision schedule'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(tr(context, 'Choose a memorized Surah and how often you want to revise it.')),
        const SizedBox(height: 16),
        ReaderSearchableDropdown<int>(
          initialValue: controller.surahEntries.any((entry) => entry.id == _revisionSurah) ? _revisionSurah : null,
          decoration: InputDecoration(labelText: tr(context, 'Surah')),
          items: [for (final chapter in controller.surahEntries)
            DropdownMenuItem(value: chapter.id, child: Text(
              '${chapter.id}. ${ReaderMessages.of(context).surahName(simple: chapter.nameSimple, arabic: chapter.nameArabic)}',
              maxLines: 1, overflow: TextOverflow.ellipsis))],
          onChanged: ReaderAnalyticsService.instance.change('quran_growth_hub_screen.on_changed', _savingRevision ? null : (value) {
            if (value != null) setState(() => _revisionSurah = value);
          }),
        ),
        const SizedBox(height: 12),
        ReaderSearchableDropdown<int>(initialValue: _revisionDays,
          decoration: InputDecoration(labelText: tr(context, 'Repeat revision')),
          items: [for (final days in ReaderSurahRevision.intervals)
            DropdownMenuItem(value: days,
              child: Text(tr(context, 'Every {days} days', args: {'days': days})))],
          onChanged: ReaderAnalyticsService.instance.change('quran_growth_hub_screen.on_changed_2', _savingRevision ? null : (value) {
            if (value != null) setState(() => _revisionDays = value);
          }),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.surah_entries', _savingRevision || controller.surahEntries.isEmpty
            ? null : () => _saveSurahRevision(_revisionSurah, _revisionDays)),
          icon: const Icon(Icons.event_repeat_outlined),
          label: Text(tr(context, 'Schedule revision'))),
        const SizedBox(height: 12),
        if (controller.surahRevisions.isEmpty)
          Text(tr(context, 'No Surah revision scheduled yet.')),
        for (final entry in controller.surahRevisions) ...[
          const Divider(),
          ListTile(contentPadding: EdgeInsets.zero,
            leading: Icon(entry.isDue(DateTime.now()) ? Icons.event_available : Icons.event_outlined),
            title: Text(controller.surahEntries.where((chapter) => chapter.id == entry.chapterId)
              .map((chapter) => ReaderMessages.of(context).surahName(simple: chapter.nameSimple, arabic: chapter.nameArabic))
              .firstOrNull ?? '${entry.chapterId}'),
            subtitle: Text(entry.isDue(DateTime.now()) ? tr(context, 'Due for revision')
              : tr(context, 'Next revision: {date}', args: {'date': MaterialLocalizations.of(context).formatMediumDate(entry.dueDate)})),
            trailing: const Icon(Icons.chevron_right),
            onTap: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.surah_entries_2', _savingRevision ? null : () async {
              try {
                final surah = controller.surahEntries.firstWhere((chapter) => chapter.id == entry.chapterId);
                await controller.jumpToSurah(surah);
                if (context.mounted) await _openPage(context, controller.currentPageNumber);
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(tr(context, 'Unable to open revision.'))));
                }
              }
            }),
          ),
          Align(alignment: AlignmentDirectional.centerEnd, child: TextButton.icon(
            onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.save_surah_revision', _savingRevision ? null : () => _saveSurahRevision(entry.chapterId, entry.intervalDays)),
            icon: const Icon(Icons.done_rounded), label: Text(tr(context, 'Mark revised')))),
        ],
      ]),
    ));

  Future<void> _openPage(BuildContext context, int pageNumber) async {
    if (onSelectPage != null) {
      await onSelectPage!(pageNumber);
      return;
    }
    Navigator.of(context).pop(pageNumber);
  }

  Future<void> _openRevision(
    BuildContext context,
    ReaderHifzReviewEntry entry,
  ) async {
    try {
      await controller.openHifzReviewEntry(entry);
      if (context.mounted) await _openPage(context, entry.pageNumber);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'Unable to open revision: {error}', args: {'error': error}))),
        );
      }
    }
  }

  String _revisionDueLabel(
    BuildContext context,
    ReaderHifzReviewEntry entry,
    DateTime now,
  ) {
    final days = entry.daysUntilReview(now: now);
    if (days < 0) {
      return tr(context, days == -1 ? '{days} day overdue' : '{days} days overdue',
          args: {'days': -days});
    }
    if (days == 0) return tr(context, 'Due today');
    if (days == 1) return tr(context, 'Due tomorrow');
    return tr(context, 'Due in {days} days', args: {'days': days});
  }

  Future<void> _shareBackup(BuildContext context) async {
    try {
      await exportReaderFile(
        fileName: 'quran_dual_page_backup.json',
        contents: controller.buildStateBackupJson(),
        mimeType: 'application/json',
        subject: tr(context, 'Quran Pak 16 Line: Dual Page backup'),
        text: tr(context, 'Bookmarks, notes, reading plans and hifz tracking.'),
      );
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'Backup export failed: $error'))));
    }
  }

  Future<void> _restoreBackup(BuildContext context) async {
    final input = TextEditingController();
    String? error;
    bool busy = false;
    try {
      await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (context, setState) => AlertDialog(
        title: Text(tr(context, 'Restore reader backup')),
        content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr(context, 'Choose a saved backup file. Restoring replaces this profile’s reading data.')),
          const SizedBox(height: 16),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.file_open_outlined),
            label: Text(tr(context, 'Choose backup file')),
            onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed', busy ? null : () async {
              setState(() { busy = true; error = null; });
              try {
                final contents = await importReaderFile();
                if (dialogContext.mounted && contents != null) input.text = contents;
              } catch (_) {
                if (dialogContext.mounted) setState(() => error = 'Unable to read backup (maximum 4 MB).');
              } finally {
                if (dialogContext.mounted) setState(() => busy = false);
              }
            }),
          ),
          if (input.text.trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12),
            child: Text(tr(context, 'Backup ready to restore.'))),
          ExpansionTile(title: Text(tr(context, 'Paste backup text instead')), children: [
            TextField(controller: input, minLines: 3, maxLines: 6, enabled: !busy,
              onChanged: ReaderAnalyticsService.instance.change('quran_growth_hub_screen.on_changed_3', (_) => setState(() {})),
              decoration: InputDecoration(labelText: tr(context, 'Backup text'))),
          ]),
          if (error != null) Text(tr(context, error!), style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ]))),
        actions: [
          TextButton(onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed_2', busy ? null : () => Navigator.of(dialogContext).pop()), child: Text(tr(context, 'Cancel'))),
          FilledButton(onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.restore_state_backup_json', busy || input.text.trim().isEmpty ? null : () async {
            setState(() { busy = true; error = null; });
            try {
              await controller.restoreStateBackupJson(input.text);
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'Reader backup restored.'))));
            } catch (failure) {
              if (dialogContext.mounted) setState(() { busy = false; error = failure.toString().replaceFirst('FormatException: ', ''); });
            }
          }), child: Text(tr(context, busy ? 'Restoring…' : 'Restore backup'))),
        ],
      )));
    } finally { input.dispose(); }
  }

  @override
  Widget build(BuildContext context) {
    return ReaderAnalyticsScreen(name: 'quran_growth_hub', child: AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        controller.settingsListenable,
        controller.aiSettingsListenable,
        controller.experienceListenable,
        controller.pageListenable,
        controller.contentListenable,
      ]),
      builder: (context, _) {
        final settings = controller.settings;
        final experience = controller.experienceSettings;
        final themeData = settings.nightMode
            ? AppTheme.dark(
                highContrast: experience.highContrastMode,
                largerText: experience.largerTextMode,
              )
            : AppTheme.light(
                highContrast: experience.highContrastMode,
                largerText: experience.largerTextMode,
              );
        final now = DateTime.now();
        final revisionQueue = controller.hifzRevisionQueue;
        final overdueCount = revisionQueue
            .where((entry) => entry.daysUntilReview(now: now) < 0).length;
        final dueTodayCount = revisionQueue
            .where((entry) => entry.daysUntilReview(now: now) == 0).length;
        final upcomingCount = revisionQueue.length - overdueCount - dueTodayCount;
        final pageReference = controller.buildCurrentPageReference();
        final plan = controller.readingPlan;
        final planPagesPerDay = plan.pagesPerDay(
          remainingPages: controller.remainingPages,
          fallbackDailyTarget: controller.dailyTargetPages,
        );
        final targetDays = plan.effectiveTargetDays(
          fallbackDailyTarget: controller.dailyTargetPages,
        );

        return Theme(
          data: themeData,
          child: Scaffold(
            backgroundColor: themeData.scaffoldBackgroundColor,
            appBar: AppBar(title: Text(tr(context, 'My reading')),
              actions: const [ReaderVoiceControlButton()],
              bottom: TabBar(controller: _tabs, isScrollable: true,
                onTap: ReaderAnalyticsService.instance.change('quran_growth_hub_screen.on_tap', (index) => setState(() => _section = index)),
                tabs: [for (final label in ['Progress', 'Reading plan', 'Hifz', 'Reminders', 'Profiles & backup']) Tab(text: tr(context, label))])),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 940),
                child: ListView(
              key: PageStorageKey('reading-section-$_section'),
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
              children: [
                if (_section == 0) Card(child: ListTile(
                  leading: const Icon(Icons.travel_explore),
                  title: Text(tr(context, 'Reading companion')),
                  subtitle: Text(tr(context, 'Safar, Hifz, collections & family challenges')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_tap_2', () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ReaderCompanionScreen(controller: controller)))))),
                if (_section == 0) _readingTimeCard(context),
                if (_section == 0) Card(child: ListTile(
                  minVerticalPadding: 16,
                  leading: const Icon(Icons.auto_stories_outlined),
                  title: Text(tr(context, 'History, Tajweed & audio downloads')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.open_page', () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => ReaderUtilitiesScreen(controller: controller,
                      onOpenPage: (page) => _openPage(context, page))))),
                )),
                if (_section == 0) AppStagger(index: 0, child: _HubCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, 'Your progress'),
                        style: themeData.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        tr(context, 'See your reading progress and choose a daily goal.'),
                        style: themeData.textTheme.bodyMedium?.copyWith(
                          color: themeData.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _Pill(
                            icon: Icons.menu_book_rounded,
                            label: pageReference,
                          ),
                          _Pill(
                            icon: Icons.flag_circle_outlined,
                            label:
                                tr(context, '{plan} · {pages}/day', args: {'plan': tr(context, plan.finishDate != null ? 'By date' : plan.preset.label), 'pages': planPagesPerDay}),
                          ),
                          _Pill(
                            icon: Icons.school_outlined,
                            label:
                                ReaderMessages.of(context).hifzPages(
                                  controller.hifzReviewEntries.length,
                                ),
                          ),
                        ],
                      ),
                    ],
                  ),
                )),
                const SizedBox(height: 18),
                if (_section == 1) AppStagger(index: 1, child: _HubCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, 'Reading plan'),
                        style: themeData.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        tr(context, 'Choose a reading goal and keep a clear daily pace.'),
                        style: themeData.textTheme.bodyMedium?.copyWith(
                          color: themeData.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ReadingGoalPreset.values.map((preset) {
                          return ChoiceChip(
                            label: Text(tr(context, preset.label)),
                            selected: plan.preset == preset,
                            onSelected: ReaderAnalyticsService.instance.change('quran_growth_hub_screen.set_reading_plan_preset', (_) {
                              controller.setReadingPlanPreset(preset);
                            }),
                          );
                        }).toList(growable: false),
                      ),
                      const SizedBox(height: 12),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        OutlinedButton.icon(
                          icon: const Icon(Icons.event_outlined),
                          label: Text(plan.finishDate == null ? tr(context, 'Choose a Khatam date') : tr(context, 'Finish by {date}', args: {'date': MaterialLocalizations.of(context).formatMediumDate(plan.finishDate!)})),
                          onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.set_reading_plan_deadline', () async {
                            final now = DateUtils.dateOnly(DateTime.now());
                            final last = now.add(const Duration(days: 365));
                            final saved = plan.finishDate;
                            final selected = await showDatePicker(context: context,
                              initialDate: saved != null && !saved.isBefore(now) && !saved.isAfter(last) ? saved : now.add(const Duration(days: 29)),
                              firstDate: now, lastDate: last);
                            if (selected == null || !context.mounted) return;
                            try { await controller.setReadingPlanDeadline(selected); }
                            catch (_) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'Unable to update reading plan.')))); }
                          })),
                        if (plan.finishDate != null) TextButton(
                          onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.set_reading_plan_deadline_2', () async {
                            try { await controller.setReadingPlanDeadline(null); }
                            catch (_) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'Unable to update reading plan.')))); }
                          }), child: Text(tr(context, 'Clear date'))),
                      ]),
                      if (plan.finishDate != null && (plan.daysUntilFinish() ?? 0) > 0)
                        Padding(padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(tr(context, 'The daily portion adjusts to your remaining pages and days, including missed days.'))),
                      if ((plan.daysUntilFinish() ?? 1) <= 0) Padding(padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(tr(context, 'Your target date has passed. Choose a new date.'), style: TextStyle(color: themeData.colorScheme.error))),
                      const SizedBox(height: 12),
                      _MetricGrid(
                        metrics: [
                          _MetricItem(
                              label: tr(context, 'Target'), value: tr(context, plan.finishDate != null ? 'By date' : plan.preset.label)),
                          _MetricItem(label: tr(context, 'Days'), value: '$targetDays'),
                          _MetricItem(
                              label: tr(context, 'Pages/day'), value: '$planPagesPerDay'),
                          _MetricItem(
                            label: tr(context, 'Remaining'),
                            value: '${controller.remainingPages}',
                          ),
                        ],
                      ),
                      if (plan.preset == ReadingGoalPreset.custom && plan.finishDate == null) ...[
                        const SizedBox(height: 14),
                        Text(
                          tr(context, 'Custom target days'),
                          style: themeData.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Slider(
                          value: plan.targetDays.toDouble(),
                          min: 1,
                          max: 365,
                          divisions: 364,
                          label: ReaderMessages.of(context).days(
                            plan.targetDays.round(),
                          ),
                          onChanged: ReaderAnalyticsService.instance.change('quran_growth_hub_screen.set_custom_reading_plan', (value) {
                            controller.setCustomReadingPlan(
                              targetDays: value.round(),
                            );
                          }),
                        ),
                        Text(
                          tr(context, 'Custom pages per day'),
                          style: themeData.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Slider(
                          value: plan.customPagesPerDay.toDouble(),
                          min: 1,
                          max: 40,
                          divisions: 39,
                          label: ReaderMessages.of(context).pages(
                            plan.customPagesPerDay.round(),
                          ),
                          onChanged: ReaderAnalyticsService.instance.change('quran_growth_hub_screen.set_custom_reading_plan_2', (value) {
                            controller.setCustomReadingPlan(
                              pagesPerDay: value.round(),
                            );
                          }),
                        ),
                      ],
                    ],
                  ),
                )),
                const SizedBox(height: 18),
                if (_section == 2) OutlinedButton.icon(
                  onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed_3', () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ReaderCompanionScreen(controller: controller, initialTab: 1)))),
                  icon: const Icon(Icons.grid_view_outlined), label: Text(tr(context, 'Hifz progress map'))),
                if (_section == 2) _surahRevisionCard(context),
                if (_section == 2) AppStagger(index: 2, child: _HubCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, 'Hifz planner'),
                        style: themeData.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        tr(context, 'Track weak pages, schedule revision, and jump back into review quickly.'),
                        style: themeData.textTheme.bodyMedium?.copyWith(
                          color: themeData.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 14),
                      // On phones the planner actions share one full-width
                      // column instead of a ragged stack of mixed widths.
                      LayoutBuilder(builder: (context, hifzBox) {
                      final stackActions = hifzBox.maxWidth < 480;
                      Widget action(Widget button) => stackActions
                          ? SizedBox(width: hifzBox.maxWidth, child: button)
                          : button;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      action(OutlinedButton.icon(
                        onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed_4', () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          useSafeArea: true,
                          builder: (_) => Theme(
                            data: themeData,
                            child: const FractionallySizedBox(
                              heightFactor: 0.94,
                              child: _RandomHifzSession(),
                            ),
                          ),
                        )),
                        icon: const Icon(Icons.quiz_outlined),
                        label: Text(_hifzText(context, 'Random Hifz test', 'حفظ کا اتفاقی امتحان', 'اختبار حفظ عشوائي')),
                      )),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          action(FilledButton.tonal(
                            onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.mark_current_page_for_hifz', () {
                              controller.markCurrentPageForHifz(
                                HifzPageStrength.weak,
                              );
                            }),
                            child: Text(tr(context, 'Mark current as weak')),
                          )),
                          action(FilledButton.tonal(
                            onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.mark_current_page_for_hifz_2', () {
                              controller.markCurrentPageForHifz(
                                HifzPageStrength.steady,
                              );
                            }),
                            child: Text(tr(context, 'Mark current as steady')),
                          )),
                          action(FilledButton.tonal(
                            onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.mark_current_page_for_hifz_3', () {
                              controller.markCurrentPageForHifz(
                                HifzPageStrength.strong,
                              );
                            }),
                            child: Text(tr(context, 'Mark current as strong')),
                          )),
                          action(OutlinedButton(
                            onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.clear_hifz_review_entry', () {
                              controller.clearHifzReviewEntry(
                                controller.currentPageNumber,
                              );
                            }),
                            child: Text(tr(context, 'Clear current')),
                          )),
                        ],
                      ),
                        ],
                      );
                      }),
                      const SizedBox(height: 18),
                      Text(
                        tr(context, 'Revision reminders'),
                        style: themeData.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        tr(context, 'Weak pages return after 1 day, steady after 3, strong after 7. After reading, mark the page again to schedule its next review. Reminders appear here while you use the app.'),
                        style: themeData.textTheme.bodySmall?.copyWith(
                          color: themeData.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _Pill(icon: Icons.history_rounded,
                              label: tr(context, '{count} overdue', args: {'count': overdueCount})),
                          _Pill(icon: Icons.today_rounded,
                              label: tr(context, '{count} due today', args: {'count': dueTodayCount})),
                          _Pill(icon: Icons.event_outlined,
                              label: tr(context, '{count} upcoming', args: {'count': upcomingCount})),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (revisionQueue.isEmpty)
                        Text(
                          tr(context, 'Mark a page above to start your revision queue.'),
                          style: themeData.textTheme.bodyMedium?.copyWith(
                            color: themeData.colorScheme.onSurfaceVariant,
                          ),
                        )
                      else
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 420),
                          child: ListView.separated(
                            shrinkWrap: true,
                            primary: false,
                            itemCount: revisionQueue.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final entry = revisionQueue[index];
                              final days = entry.daysUntilReview(now: now);
                              final color = days < 0
                                  ? themeData.colorScheme.error
                                  : days == 0
                                      ? themeData.colorScheme.primary
                                      : themeData.colorScheme.onSurfaceVariant;
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  days <= 0
                                      ? Icons.auto_stories_outlined
                                      : Icons.event_outlined,
                                  color: color,
                                ),
                                title: Text(
                                  tr(context, 'Page {page} · {edition}', args: {'page': entry.pageNumber, 'edition': tr(context, entry.edition.label)}),
                                ),
                                subtitle: Text(
                                  '${_revisionDueLabel(context, entry, now)} · ${tr(context, entry.strength.label)}',
                                  style: TextStyle(color: color),
                                ),
                                trailing: const Icon(Icons.chevron_right_rounded),
                                onTap: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.open_revision', () => _openRevision(context, entry)),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                )),
                const SizedBox(height: 18),
                if (_section == 3) _HubCard(child: ReaderReminderSettings(baseUrl: controller.adminSyncBaseUrl)),
                const SizedBox(height: 18),
                if (_section == 4) _HubCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, 'Profiles & backup'),
                        style: themeData.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ListTile(contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.people_outline),
                        title: Text(tr(context, 'Family profiles')),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_tap_3', () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => Scaffold(
                          appBar: AppBar(title: Text(tr(context, 'Family profiles')), actions: const [ReaderVoiceControlButton()]),
                          body: SingleChildScrollView(padding: const EdgeInsets.all(20),
                            child: ReaderLocalDataSettings(controller: controller))))))),
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.share_backup', () {
                          _shareBackup(context);
                        }),
                        icon: const Icon(Icons.upload_file_outlined),
                        label: Text(tr(context, 'Save backup')),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed_5', () => _restoreBackup(context)), icon: const Icon(Icons.restore_rounded), label: Text(tr(context, 'Restore backup'))),
                      ExpansionTile(key: const PageStorageKey('reading-more-preferences'), title: Text(tr(context, 'More preferences')), children: [
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        value: experience.tajweedMode,
                        onChanged: ReaderAnalyticsService.instance.change('quran_growth_hub_screen.set_tajweed_mode', controller.setTajweedMode),
                        title: Text(tr(context, 'Tajweed mode')),
                        subtitle: Text(
                            tr(context, 'Keep tajweed-ready reading mode enabled.')),
                      ),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        value: experience.recitationSyncEnabled,
                        onChanged: ReaderAnalyticsService.instance.change('quran_growth_hub_screen.set_recitation_sync_enabled', controller.setRecitationSyncEnabled),
                        title: Text(tr(context, 'Recitation sync')),
                        subtitle: Text(
                            tr(context, 'Follow timed ayahs during recitation when timing data is available.')),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ReaderSyncMode.values.map((mode) {
                          return ChoiceChip(
                            label: Text(tr(context, mode.label)),
                            selected: experience.syncMode == mode,
                            onSelected: ReaderAnalyticsService.instance.change('quran_growth_hub_screen.set_sync_mode', (_) {
                              controller.setSyncMode(mode);
                            }),
                          );
                        }).toList(growable: false),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        tr(context, experience.syncMode.subtitle),
                        style: themeData.textTheme.bodyMedium?.copyWith(
                          color: themeData.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        tr(context, controller.readerSyncStatusLabel),
                        style: themeData.textTheme.bodySmall?.copyWith(
                          color: themeData.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 20),
                      ]),
                    ],
                  ),
                ),
              ],
            ),
              ),
            ),
          ),
        );
      },
    ));
  }
}

String _hifzText(BuildContext context, String english, String urdu, String arabic) =>
    switch (ReaderLocalizationScope.of(context).language) {
      ReaderLanguage.urdu => urdu,
      ReaderLanguage.arabic => arabic,
      _ => english,
    };

class _RandomHifzSession extends StatefulWidget {
  const _RandomHifzSession();

  @override
  State<_RandomHifzSession> createState() => _RandomHifzSessionState();
}

class _RandomHifzSessionState extends State<_RandomHifzSession> {
  final _source = QuranStudyDataSource();
  bool _loading = true;
  bool _loadFailed = false;
  bool _useJuz = false;
  int _chapter = 1;
  int _juz = 1;
  List<String> _remaining = [];
  String? _reference;
  int _total = 0;
  int _remembered = 0;
  final _needsReview = <String>[];
  bool _revealed = false;
  bool _marked = false;
  bool _finished = false;

  String _t(String english, String urdu, String arabic) =>
      _hifzText(context, english, urdu, arabic);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _loadFailed = false; });
    try {
      await _source.initialize();
      if (mounted) setState(() { _loading = false; });
    } catch (_) {
      if (mounted) setState(() { _loading = false; _loadFailed = true; });
    }
  }

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  void _clearSession() {
    _remaining = [];
    _reference = null;
    _total = 0;
    _remembered = 0;
    _needsReview.clear();
    _revealed = false;
    _marked = false;
    _finished = false;
  }

  void _nextQuestion() {
    _revealed = false;
    _marked = false;
    _reference = _remaining.isEmpty ? null : _remaining.removeLast();
    _finished = _reference == null;
  }

  void _start() {
    final references = _source.referencesForScope(
      chapterId: _useJuz ? null : _chapter,
      juzNumber: _useJuz ? _juz : null,
    );
    setState(() {
      _clearSession();
      _remaining = List<String>.of(references)..shuffle();
      _total = _remaining.length;
      _nextQuestion();
    });
  }

  void _mark(bool remembered) {
    if (_reference == null || !_revealed || _marked || _finished) return;
    setState(() {
      _marked = true;
      if (remembered) {
        _remembered++;
      } else {
        _needsReview.add(_reference!);
      }
    });
  }

  Future<void> _review(String reference) async {
    final verse = _source.verse(reference);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${verse.chapterName} · ${verse.reference}'),
        content: SingleChildScrollView(
          child: SelectableText(
            verse.arabic,
            textDirection: TextDirection.rtl,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              height: 1.9,
              fontFamilyFallback: AppTheme.sourceArabicFontFallback,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed_6', () => Navigator.of(context).pop()),
            child: Text(_hifzText(context, 'Close', 'بند کریں', 'إغلاق')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final verse = _reference == null ? null : _source.verse(_reference!);
    final completed = _remembered + _needsReview.length;
    final clue = verse == null || verse.words.length < 2
        ? ''
        : verse.words
            .take(verse.words.length > 3 ? 3 : verse.words.length - 1)
            .map((word) => word.arabic).join(' ');
    return Directionality(
      textDirection: ReaderLocalizationScope.of(context).textDirection,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 8, 0),
            child: Row(
              children: [
                Expanded(child: Text(
                  _t('Random Hifz test', 'حفظ کا اتفاقی امتحان', 'اختبار حفظ عشوائي'),
                  style: theme.textTheme.titleLarge,
                )),
                IconButton(
                  tooltip: _t('Close', 'بند کریں', 'إغلاق'),
                  onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed_7', () => Navigator.of(context).pop()),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                Text(
                  _t(
                    'Self-assessment only. Closing, resetting or changing the selection discards these session marks. Your page revision queue stays unchanged.',
                    'یہ صرف خود جائزہ لینے کے لیے ہے۔ بند کرنے، دوبارہ شروع کرنے یا انتخاب بدلنے سے اس نشست کے نتائج مٹ جائیں گے۔ صفحات کی دہرائی کی فہرست تبدیل نہیں ہوگی۔',
                    'للتقييم الذاتي فقط. تُحذف نتائج الجلسة عند الإغلاق أو إعادة الضبط أو تغيير الاختيار. لا تتغير قائمة مراجعة الصفحات.',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                if (_loading)
                  Center(child: Semantics(
                    label: _t('Loading Quran text', 'قرآن کا متن کھل رہا ہے', 'جارٍ تحميل النص القرآني'),
                    child: const CircularProgressIndicator(),
                  ))
                else if (_loadFailed) ...[
                  Text(_t(
                    'Quran text could not be opened. Please try again.',
                    'قرآن کا متن نہیں کھل سکا۔ دوبارہ کوشش کریں۔',
                    'تعذّر فتح النص القرآني. يُرجى المحاولة مجددًا.',
                  )),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed_8', _load),
                    icon: const Icon(Icons.refresh),
                    label: Text(_t('Try again', 'دوبارہ کوشش کریں', 'حاول مجددًا')),
                  ),
                ] else ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: Text(_t('Surah', 'سورت', 'سورة')),
                        selected: !_useJuz,
                        onSelected: ReaderAnalyticsService.instance.change('quran_growth_hub_screen.clear_session', (selected) {
                          if (!selected) return;
                          setState(() {
                            _useJuz = false;
                            _clearSession();
                          });
                        }),
                      ),
                      ChoiceChip(
                        label: Text(_t('Juz', 'پارہ', 'جزء')),
                        selected: _useJuz,
                        onSelected: ReaderAnalyticsService.instance.change('quran_growth_hub_screen.clear_session_2', (selected) {
                          if (!selected) return;
                          setState(() {
                            _useJuz = true;
                            _clearSession();
                          });
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ReaderSearchableDropdown<int>(
                    key: ValueKey('$_useJuz:$_chapter:$_juz'),
                    initialValue: _useJuz ? _juz : _chapter,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: _useJuz
                          ? _t('Choose Juz', 'پارہ منتخب کریں', 'اختر الجزء')
                          : _t('Choose Surah', 'سورت منتخب کریں', 'اختر السورة'),
                      border: const OutlineInputBorder(),
                    ),
                    items: List.generate(_useJuz ? 30 : 114, (index) =>
                      DropdownMenuItem(
                        value: index + 1,
                        child: Text(
                          _useJuz
                              ? '${_t('Juz', 'پارہ', 'جزء')} ${index + 1}'
                              : _source.chapterLabels[index],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      )),
                    onChanged: ReaderAnalyticsService.instance.change('quran_growth_hub_screen.clear_session_3', (value) {
                      if (value == null || value == (_useJuz ? _juz : _chapter)) return;
                      setState(() {
                        if (_useJuz) { _juz = value; } else { _chapter = value; }
                        _clearSession();
                      });
                    }),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed_9', _total == 0 || _finished ? _start : null),
                        icon: const Icon(Icons.shuffle),
                        label: Text(_t('Start test', 'امتحان شروع کریں', 'ابدأ الاختبار')),
                      ),
                      if (_total > 0)
                        OutlinedButton(
                          onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed_10', () => setState(_clearSession)),
                          child: Text(_t('Reset session', 'نشست دوبارہ شروع کریں', 'إعادة ضبط الجلسة')),
                        ),
                      if (_reference != null && !_finished)
                        TextButton(
                          onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed_11', () => setState(() {
                            _reference = null;
                            _finished = true;
                            _remaining.clear();
                          })),
                          child: Text(_t('Finish session', 'نشست ختم کریں', 'إنهاء الجلسة')),
                        ),
                    ],
                  ),
                  if (_total > 0) ...[
                    const SizedBox(height: 16),
                    Text(
                      '${_t('This session', 'اس نشست میں', 'هذه الجلسة')}: '
                      '$completed / $_total',
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(value: completed / _total),
                    const SizedBox(height: 10),
                    Text(
                      '${_t('Remembered', 'یاد تھا', 'تمّ الحفظ')}: $_remembered  ·  '
                      '${_t('Needs review', 'دہرائی درکار', 'بحاجة إلى مراجعة')}: ${_needsReview.length}',
                    ),
                  ],
                  if (verse != null && !_finished) ...[
                    const SizedBox(height: 20),
                    _HubCard(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '${verse.chapterName} · ${verse.reference}',
                          textDirection: TextDirection.ltr,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 12),
                        Text(_t(
                          'Recite this Ayah from memory, then reveal the answer.',
                          'یہ آیت زبانی پڑھیں، پھر جواب ظاہر کریں۔',
                          'اقرأ هذه الآية من حفظك، ثم أظهر الإجابة.',
                        )),
                        if (!_revealed && clue.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(_t('Starting words', 'ابتدائی الفاظ', 'بداية الآية'),
                            style: theme.textTheme.labelMedium),
                          const SizedBox(height: 6),
                          Text(
                            '$clue …',
                            textDirection: TextDirection.rtl,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              height: 1.9,
                              fontFamilyFallback: AppTheme.sourceArabicFontFallback,
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        if (!_revealed)
                          FilledButton.tonal(
                            onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed_12', () => setState(() { _revealed = true; })),
                            child: Text(_t('Reveal answer', 'جواب ظاہر کریں', 'إظهار الإجابة')),
                          )
                        else ...[
                          SelectableText(
                            verse.arabic,
                            textDirection: TextDirection.rtl,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              height: 1.9,
                              fontFamilyFallback: AppTheme.sourceArabicFontFallback,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.tonalIcon(
                                onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed_13', _marked ? null : () => _mark(true)),
                                icon: const Icon(Icons.check),
                                label: Text(_t('I remembered', 'مجھے یاد تھا', 'حفظتها')),
                              ),
                              OutlinedButton.icon(
                                onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed_14', _marked ? null : () => _mark(false)),
                                icon: const Icon(Icons.replay),
                                label: Text(_t('Needs review', 'دہرائی درکار', 'بحاجة إلى مراجعة')),
                              ),
                            ],
                          ),
                          if (_marked) ...[
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.next_question', () => setState(() {
                                if (_marked) _nextQuestion();
                              })),
                              icon: const Icon(Icons.navigate_next),
                              label: Text(_remaining.isEmpty
                                  ? _t('Show results', 'نتائج دیکھیں', 'عرض النتائج')
                                  : _t('Next Ayah', 'اگلی آیت', 'الآية التالية')),
                            ),
                          ],
                        ],
                      ],
                    )),
                  ],
                  if (_finished) ...[
                    const SizedBox(height: 16),
                    Text(_t(
                      _total == 0 ? 'No Ayahs were found in this selection.' : 'Session finished. Results are kept here until you close, reset or start again.',
                      _total == 0 ? 'اس انتخاب میں کوئی آیت نہیں ملی۔' : 'نشست ختم ہوگئی۔ نتائج صرف بند کرنے، دوبارہ ترتیب دینے یا نیا امتحان شروع کرنے تک یہاں رہیں گے۔',
                      _total == 0 ? 'لم يُعثر على آيات ضمن هذا الاختيار.' : 'انتهت الجلسة. تبقى النتائج هنا حتى الإغلاق أو إعادة الضبط أو بدء اختبار جديد.',
                    )),
                  ],
                  if (_needsReview.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      _t('Review these Ayahs', 'ان آیات کی دہرائی کریں', 'راجع هذه الآيات'),
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _needsReview.map((reference) => ActionChip(
                        label: Text(reference, textDirection: TextDirection.ltr),
                        tooltip: _t('Show answer', 'جواب دیکھیں', 'عرض الإجابة'),
                        onPressed: ReaderAnalyticsService.instance.action('quran_growth_hub_screen.on_pressed_15', () => _review(reference)),
                      )).toList(growable: false),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HubCard extends StatelessWidget {
  const _HubCard({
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
        border: Border.all(color: theme.dividerColor),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: child,
        ),
      ),
    );
  }
}

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.metrics});

  final List<_MetricItem> metrics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 640 ? 4 : 2;
        final tiles = metrics
              .map((metric) {
                return ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 84),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: theme.dividerColor),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            tr(context, metric.label),
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            tr(context, metric.value),
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              })
              .toList(growable: false);
        // Tiles in a row share the tallest height, so a value that wraps
        // (longer translations) does not leave its neighbour shorter.
        final rows = <Widget>[];
        for (var start = 0; start < tiles.length; start += columns) {
          if (rows.isNotEmpty) {
            rows.add(const SizedBox(height: 10));
          }
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = start; i < start + columns; i++) ...[
                    if (i > start) const SizedBox(width: 10),
                    Expanded(
                      child: i < tiles.length
                          ? tiles[i]
                          : const SizedBox.shrink(),
                    ),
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

class _MetricItem {
  const _MetricItem({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: theme.colorScheme.secondary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                tr(context, label),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
