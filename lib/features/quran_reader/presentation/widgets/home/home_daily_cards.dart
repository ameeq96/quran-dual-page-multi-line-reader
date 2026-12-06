import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../../../app/app_theme.dart';
import '../../../../../app/prayer_translations.dart';
import '../../../../../app/reader_localization.dart';
import '../../../../../app/reader_messages.dart';
import '../../../../../core/daily/daily_ayah.dart';
import '../../../../../core/daily/hijri_calendar.dart';
import '../../../../../core/daily/khatam_estimate.dart';
import '../../../../../core/daily/rating_prompt.dart';
import '../../../../../core/prayer/next_prayer.dart';
import '../../../../../core/prayer/prayer_calculator.dart';
import '../../../../../core/prayer/prayer_models.dart';
import '../../../../../core/prayer/prayer_reminder_service.dart';
import '../../../../../core/services/reader_store_link.dart';
import '../../../../../core/storage/reader_profile_store.dart';
import '../../../../../core/worship/worship_store.dart';
import '../../controllers/quran_reader_controller.dart';
import '../app_motion.dart';
import '../ayah_share.dart';
import 'home_sections.dart';

const List<FontFeature> _figures = <FontFeature>[FontFeature.tabularFigures()];

/// Supplies "now". Tests and the snapshot harness pass a fixed clock.
typedef HomeClock = DateTime Function();

/// Emerald rounded-square badge with a gold icon, as on the quick actions.
class _HeroBadge extends StatelessWidget {
  const _HeroBadge({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final decor = AppDecor.of(context);
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        gradient: decor.heroGradient,
        borderRadius: BorderRadius.circular(AppRadii.sm + 2),
        border: Border.all(color: decor.gold.withValues(alpha: 0.5)),
        boxShadow: decor.cardShadow,
      ),
      child: Icon(icon, color: decor.gold, size: 22),
    );
  }
}

/// A tappable home card surface: the shared card shape with an ink response
/// and the soft press-in.
class _TappableCard extends StatelessWidget {
  const _TappableCard({
    required this.onTap,
    required this.child,
    this.tooltip,
  });
  final VoidCallback onTap;
  final Widget child;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(AppRadii.lg);
    return AppPressable(
      pressedScale: 0.985,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: AppDecor.of(context).cardShadow,
        ),
        child: Material(
          color: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: theme.dividerColor.withValues(alpha: 0.7)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Semantics(
            button: true,
            hint: tooltip,
            child: InkWell(onTap: ReaderAnalyticsService.instance.action('home_daily_cards.on_tap', onTap), child: child),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Hijri date and Ramadan
// ---------------------------------------------------------------------------

/// Today's Hijri date with a "calculated" note, plus a Ramadan pill when
/// Ramadan is near or under way.
class HomeHijriStrip extends StatefulWidget {
  const HomeHijriStrip({super.key, this.clock});
  final HomeClock? clock;

  @override
  State<HomeHijriStrip> createState() => _HomeHijriStripState();
}

class _HomeHijriStripState extends State<HomeHijriStrip> {
  DateTime? _localRamadanStart;
  int? _localRamadanDays;

  @override
  void initState() {
    super.initState();
    unawaited(_loadLocalRamadan());
  }

  /// The Ramadan dates the reader entered in Worship companions, if any.
  /// They are that reader's own calendar, so they outrank the arithmetic.
  Future<void> _loadLocalRamadan() async {
    WorshipStore? store;
    try {
      store = WorshipStore(profileId: ReaderProfileStore.instance.activeId);
      await store.load();
      final plan = store.ramadan;
      final start = DateTime.tryParse(plan?['startDate'] as String? ?? '');
      final days = plan?['days'];
      if (start != null && mounted) {
        setState(() {
          _localRamadanStart = start;
          _localRamadanDays = days is int ? days : null;
        });
      }
    } catch (_) {
      // The calculated calendar is a complete fallback.
    } finally {
      store?.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final decor = AppDecor.of(context);
    final messages = ReaderMessages.of(context);
    final today = (widget.clock ?? DateTime.now)();
    final hijri = HijriCalendar.fromGregorian(today);
    final ramadan = HijriCalendar.ramadanStatus(
      today,
      localStart: _localRamadanStart,
      localDays: _localRamadanDays,
    );
    final dateLabel = messages.hijriDate(
      day: hijri.day,
      month: hijri.month,
      year: hijri.year,
    );

    final date = Tooltip(
      message: messages.hijriCalculatedNote,
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 6),
      margin: const EdgeInsets.symmetric(horizontal: 20),
      child: Semantics(
        label: '$dateLabel. ${messages.hijriCalculatedNote}',
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.calendar_month_outlined,
                size: 18,
                color: scheme.secondary,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  dateLabel,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurface,
                    fontFeatures: _figures,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsetsDirectional.fromSTEB(8, 2, 6, 2),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      messages.hijriCalculatedTag,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.info_outline_rounded,
                      size: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    Widget? pill;
    if (ramadan.phase != RamadanPhase.none) {
      pill = Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          gradient: decor.heroGradient,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: decor.gold.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.nightlight_round, size: 14, color: decor.gold),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                ramadan.phase == RamadanPhase.during
                    ? messages.ramadanDay(ramadan.days)
                    : messages.daysToRamadan(ramadan.days),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: decor.gold,
                  fontWeight: FontWeight.w600,
                  fontFeatures: _figures,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Wrap(
      spacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [date, if (pill != null) pill],
    );
  }
}

// ---------------------------------------------------------------------------
// Next prayer
// ---------------------------------------------------------------------------

/// The next prayer, a live countdown and the timetable of its day.
///
/// It reads the saved prayer settings only. The countdown is a one-shot
/// timer re-armed for each minute change; it rebuilds this card alone, stops
/// while the app is in the background and is cancelled on dispose.
class HomeNextPrayerCard extends StatefulWidget {
  const HomeNextPrayerCard({
    super.key,
    required this.onOpenSettings,
    this.clock,
    this.padding = EdgeInsets.zero,
  });

  final VoidCallback onOpenSettings;
  final HomeClock? clock;

  /// Space around the card, applied only once it has something to show.
  final EdgeInsetsGeometry padding;

  @override
  State<HomeNextPrayerCard> createState() => _HomeNextPrayerCardState();
}

class _HomeNextPrayerCardState extends State<HomeNextPrayerCard>
    with WidgetsBindingObserver {
  final PrayerReminderService _service = PrayerReminderService.instance;
  Timer? _timer;
  PrayerSettings _settings = const PrayerSettings();
  bool _loaded = false;
  bool _active = true;
  NextPrayer? _next;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _active = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _service.addListener(_onServiceChanged);
    _sync();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _service.removeListener(_onServiceChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (!_active) {
      _timer?.cancel();
      _timer = null;
    } else if (mounted) {
      setState(_recompute);
    }
  }

  /// The service ticks every few seconds; only a real change matters here.
  void _onServiceChanged() {
    if (!mounted ||
        (identical(_service.settings, _settings) &&
            _service.loaded == _loaded)) {
      return;
    }
    setState(_sync);
  }

  void _sync() {
    _settings = _service.settings;
    _loaded = _service.loaded;
    _recompute();
  }

  void _recompute() {
    try {
      _next = NextPrayer.resolve(_settings, _now());
    } catch (_) {
      _next = null;
    }
    _timer?.cancel();
    _timer = null;
    final next = _next;
    if (next == null || !_active) return;
    // Wake just after the displayed minute changes.
    final seconds = next.remaining(_now()).inSeconds;
    final untilChange = seconds % 60 == 0 ? 60 : seconds % 60;
    _timer = Timer(Duration(seconds: untilChange + 1), () {
      if (mounted) setState(_recompute);
    });
  }

  String _time(BuildContext context, DateTime instant) {
    final wall = tz.TZDateTime.from(instant, PrayerCalculator.zone(_settings));
    return TimeOfDay.fromDateTime(wall).format(context);
  }

  @override
  Widget build(BuildContext context) {
    // Wait for the saved settings rather than flash the invitation first.
    if (!_loaded) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final messages = ReaderMessages.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final chevron = Icon(
      rtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
      size: 20,
      color: scheme.onSurfaceVariant,
    );
    final next = _next;

    if (next == null) {
      return Padding(
        padding: widget.padding,
        child: _TappableCard(
        onTap: ReaderAnalyticsService.instance.action('home_daily_cards.on_tap_2', widget.onOpenSettings)!,
        tooltip: messages.openPrayerSettings,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _HeroBadge(icon: Icons.mosque_outlined),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          messages.prayerTimes,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          messages.prayerLocationInviteBody,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: AppTheme.scriptLineHeight(1.45),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: ReaderAnalyticsService.instance.action('home_daily_cards.on_pressed', widget.onOpenSettings),
                icon: const Icon(Icons.location_on_outlined, size: 18),
                label: Text(messages.setLocation),
              ),
            ],
          ),
        ),
        ),
      );
    }

    final now = _now();
    final name = prayerText(context, next.prayer.label);
    final place = _settings.location?.label ?? '';
    final caption = [
      messages.nextPrayer,
      if (next.isTomorrow) messages.tomorrow,
      if (place.isNotEmpty) prayerText(context, place),
    ].join(' · ');
    final countdown = messages.inDuration(next.remainingMinutes(now));

    final countdownPill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.schedule_rounded,
            size: 15,
            color: scheme.onSecondaryContainer,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              countdown,
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSecondaryContainer,
                fontFeatures: _figures,
              ),
            ),
          ),
        ],
      ),
    );

    final headline = Wrap(
      spacing: 10,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          name,
          style: theme.textTheme.titleLarge?.copyWith(color: scheme.onSurface),
        ),
        Text(
          _time(context, next.atUtc),
          textDirection: TextDirection.ltr,
          style: theme.textTheme.titleLarge?.copyWith(
            color: scheme.primary,
            fontWeight: FontWeight.w500,
            fontFeatures: _figures,
          ),
        ),
      ],
    );

    final timetable = MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final id in PrayerId.values)
            Expanded(
              child: _PrayerSlot(
                name: prayerText(context, id.label),
                time: next.dayTimes[id] == null
                    ? '–'
                    : _time(context, next.dayTimes[id]!),
                isNext: id == next.prayer,
                isPast:
                    next.dayTimes[id] != null &&
                    !next.dayTimes[id]!.isAfter(now.toUtc()),
              ),
            ),
        ],
      ),
    );

    return Padding(
      padding: widget.padding,
      child: _TappableCard(
      onTap: ReaderAnalyticsService.instance.action('home_daily_cards.on_tap_3', widget.onOpenSettings)!,
      tooltip: messages.openPrayerSettings,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _HeroBadge(icon: Icons.mosque_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        caption,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.secondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      headline,
                      // Nastaliq tails hang below the line box.
                      SizedBox(height: AppTheme.scriptLineHeight(1) == 1 ? 6 : 12),
                      countdownPill,
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: chevron,
                ),
              ],
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 4),
              child: timetable,
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _PrayerSlot extends StatelessWidget {
  const _PrayerSlot({
    required this.name,
    required this.time,
    required this.isNext,
    required this.isPast,
  });

  final String name;
  final String time;
  final bool isNext;
  final bool isPast;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final nameColor = isNext
        ? scheme.onPrimaryContainer
        : scheme.onSurfaceVariant;
    final timeColor = isNext
        ? scheme.onPrimaryContainer
        : isPast
        ? scheme.onSurfaceVariant
        : scheme.onSurface;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
      decoration: BoxDecoration(
        color: isNext ? scheme.primaryContainer : null,
        borderRadius: BorderRadius.circular(AppRadii.sm),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              name,
              maxLines: 1,
              style: theme.textTheme.labelSmall?.copyWith(
                color: nameColor,
                fontWeight: isNext ? FontWeight.w700 : FontWeight.w500,
                letterSpacing: 0,
                height: AppTheme.scriptCompactLineHeight,
              ),
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              time,
              maxLines: 1,
              textDirection: TextDirection.ltr,
              style: theme.textTheme.labelMedium?.copyWith(
                color: timeColor,
                fontWeight: isNext ? FontWeight.w700 : FontWeight.w600,
                fontFeatures: _figures,
                letterSpacing: 0,
                height: AppTheme.scriptCompactLineHeight,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Ayah of the day
// ---------------------------------------------------------------------------

/// One ayah for today, chosen from the date alone, with its reference, a
/// bundled translation when the interface language has one, and actions to
/// open it in the Mushaf or share it as an image.
class HomeAyahOfDayCard extends StatefulWidget {
  const HomeAyahOfDayCard({
    super.key,
    required this.controller,
    required this.onReadInMushaf,
    this.clock,
  });

  final QuranReaderController controller;

  /// Opens the reader at a page of the current Mushaf.
  final ValueChanged<int> onReadInMushaf;
  final HomeClock? clock;

  @override
  State<HomeAyahOfDayCard> createState() => _HomeAyahOfDayCardState();
}

class _HomeAyahOfDayCardState extends State<HomeAyahOfDayCard> {
  bool _sharing = false;

  Future<void> _share(
    DailyAyah ayah,
    String surahName,
    String? translation,
    AyahShareTranslation kind,
  ) async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      await shareAyahAsImage(
        context,
        verseKey: ayah.reference,
        arabic: ayah.arabic,
        surahName: surahName,
        translation: translation,
        translationKind: kind,
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final messages = ReaderMessages.of(context);
    final ayah = DailyAyah.forDate((widget.clock ?? DateTime.now)());
    final lookup = widget.controller.lookupAyah(ayah.reference);
    final chapter = lookup.chapter;
    final surahName = chapter == null
        ? '${ayah.chapterId}'
        : messages.surahName(
            simple: chapter.nameSimple,
            arabic: chapter.nameArabic,
          );

    // Only translations the app already ships are shown: English and Urdu.
    final verse = lookup.verse;
    final (translation, kind) = switch (messages.language) {
      ReaderLanguage.english => (
        verse?.translationEn.trim(),
        AyahShareTranslation.english,
      ),
      ReaderLanguage.urdu => (
        verse == null ? null : withoutFootnoteMarkers(verse.translationUr),
        AyahShareTranslation.urdu,
      ),
      _ => (null, AyahShareTranslation.none),
    };
    final hasTranslation = translation != null && translation.isNotEmpty;
    final readerPage = lookup.readerPage;

    return HomeSurfaceCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                HomeKhatamMark(size: 18, color: scheme.secondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    messages.ayahOfTheDay,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Quranic text: the same style the study screens use, on the
            // platform's own Arabic face. Never truncated; the card grows.
            Text(
              ayah.arabic,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.center,
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.3),
              style: theme.textTheme.headlineSmall?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w500,
                height: 1.9,
                letterSpacing: 0,
                fontFamilyFallback: AppTheme.sourceArabicFontFallback,
              ),
            ),
            const SizedBox(height: 10),
            const HomeOrnamentDivider(),
            const SizedBox(height: 10),
            Text(
              messages.surahAyah(surahName, ayah.verseNumber),
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.secondary,
                fontFeatures: _figures,
              ),
            ),
            if (hasTranslation) ...[
              const SizedBox(height: 6),
              Text(
                translation,
                textDirection: kind == AyahShareTranslation.urdu
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: AppTheme.scriptLineHeight(1.5),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: ReaderAnalyticsService.instance.action('home_daily_cards.on_pressed_2', readerPage == null
                      ? null
                      : () => widget.onReadInMushaf(readerPage)),
                  icon: const Icon(Icons.menu_book_outlined, size: 18),
                  label: Text(messages.readInMushaf),
                ),
                OutlinedButton.icon(
                  onPressed: ReaderAnalyticsService.instance.action('home_daily_cards.share', _sharing
                      ? null
                      : () => _share(
                          ayah,
                          surahName,
                          hasTranslation ? translation : null,
                          hasTranslation ? kind : AyahShareTranslation.none,
                        )),
                  icon: _sharing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.ios_share_rounded, size: 18),
                  label: Text(messages.share),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Khatam progress
// ---------------------------------------------------------------------------

/// Overall Quran progress and, when there is enough to go on, an estimate of
/// the days left. Sits at the foot of "Today's rhythm".
class HomeKhatamProgress extends StatelessWidget {
  const HomeKhatamProgress({
    super.key,
    required this.estimate,
    this.onOpenPlans,
  });

  final KhatamEstimate estimate;

  /// Opens the reading plans; null when that feature is switched off.
  final VoidCallback? onOpenPlans;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final messages = ReaderMessages.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final percent = '${(estimate.progress * 100).round()}%';
    final sentence = estimate.daysAtPace != null
        ? messages.finishAtThisPace(estimate.daysAtPace!)
        : estimate.daysAtTarget != null
        ? messages.finishAtDailyTarget(
            estimate.dailyTarget,
            estimate.daysAtTarget!,
          )
        : null;

    final body = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(0, 12, 0, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  messages.khatamProgress,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                percent,
                textDirection: TextDirection.ltr,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w700,
                  fontFeatures: _figures,
                ),
              ),
              if (onOpenPlans != null) ...[
                const SizedBox(width: 2),
                Icon(
                  rtl
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            label: messages.khatamProgress,
            value: percent,
            child: ExcludeSemantics(
              child: LinearProgressIndicator(
                value: estimate.progress,
                minHeight: 6,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            [
              if (estimate.pagesLeft > 0) messages.pagesLeft(estimate.pagesLeft),
              if (sentence != null) sentence,
            ].join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: AppTheme.scriptLineHeight(1.45),
              fontFeatures: _figures,
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 12),
        Container(height: 1, color: theme.dividerColor.withValues(alpha: 0.7)),
        if (onOpenPlans == null)
          body
        else
          Semantics(
            button: true,
            hint: messages.openReadingPlans,
            child: InkWell(
              onTap: ReaderAnalyticsService.instance.action('home_daily_cards.on_tap_4', onOpenPlans),
              borderRadius: BorderRadius.circular(AppRadii.sm),
              child: body,
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Rating
// ---------------------------------------------------------------------------

/// Forces the rating card on. Only the snapshot harness sets this.
bool debugForceHomeRatingCard = false;

/// The gentle "rate the app" card.
class HomeRatingCard extends StatelessWidget {
  const HomeRatingCard({
    super.key,
    required this.onRate,
    required this.onNotNow,
  });

  final VoidCallback onRate;
  final VoidCallback onNotNow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final messages = ReaderMessages.of(context);
    return HomeSurfaceCard(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _HeroBadge(icon: Icons.star_rounded),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        messages.ratingTitle,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        messages.ratingBody,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: AppTheme.scriptLineHeight(1.45),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilledButton(
                  onPressed: ReaderAnalyticsService.instance.action('home_daily_cards.on_pressed_3', onRate),
                  child: Text(messages.rateOnGooglePlay),
                ),
                TextButton(onPressed: ReaderAnalyticsService.instance.action('home_daily_cards.on_pressed_4', onNotNow), child: Text(messages.notNow)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Decides whether [HomeRatingCard] should appear and remembers the answer.
/// Renders nothing (and takes no space) otherwise.
class HomeRatingPrompt extends StatefulWidget {
  const HomeRatingPrompt({
    super.key,
    required this.controller,
    this.clock,
    this.padding = EdgeInsets.zero,
  });

  final QuranReaderController controller;
  final HomeClock? clock;

  /// Space around the card, applied only while it is showing.
  final EdgeInsetsGeometry padding;

  @override
  State<HomeRatingPrompt> createState() => _HomeRatingPromptState();
}

class _HomeRatingPromptState extends State<HomeRatingPrompt> {
  RatingPromptState? _state;
  bool _visible = false;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    widget.controller.contentListenable.addListener(_evaluate);
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.controller.contentListenable.removeListener(_evaluate);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _state = await widget.controller.readerPreferences
          .loadRatingPromptState();
    } catch (_) {
      return;
    }
    _evaluate();
  }

  void _evaluate() {
    final state = _state;
    if (!mounted || state == null || _visible) return;
    final decision = RatingPrompt.decide(
      state: state,
      now: _now(),
      streakDays: widget.controller.readingStreakCount,
      totalPagesRead: widget.controller.totalPagesRead,
      isWeb: kIsWeb,
      isAndroid: defaultTargetPlatform == TargetPlatform.android,
      canOpenStore: ReaderStoreLink.canOpen,
      // Checked again on every build, so playback that starts later hides it.
      audioPlaying: false,
    );
    if (decision == RatingPromptDecision.hidden) return;
    if (decision == RatingPromptDecision.start) {
      _save(RatingPromptState(lastPromptAt: _now()));
    }
    setState(() => _visible = true);
  }

  void _save(RatingPromptState next) {
    _state = next;
    unawaited(
      widget.controller.readerPreferences
          .saveRatingPromptState(next)
          .catchError((Object _) {}),
    );
  }

  void _close({required bool rated}) {
    final current = _state ?? const RatingPromptState();
    _save(
      current.copyWith(
        lastPromptAt: current.lastPromptAt ?? _now(),
        dismissed: true,
        rated: rated,
      ),
    );
    setState(() => _visible = false);
    if (rated) unawaited(ReaderStoreLink.open());
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible && !debugForceHomeRatingCard) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: widget.controller.audioListenable,
      builder: (context, audio, child) =>
          audio.isPlaying ? const SizedBox.shrink() : child!,
      child: Padding(
        padding: widget.padding,
        child: HomeRatingCard(
          onRate: () => _close(rated: true),
          onNotNow: () => _close(rated: false),
        ),
      ),
    );
  }
}
