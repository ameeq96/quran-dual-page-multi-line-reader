import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_flutter_app/core/daily/daily_ayah.dart';
import 'package:my_flutter_app/core/daily/daily_ayah_texts.dart';
import 'package:my_flutter_app/core/daily/hijri_calendar.dart';
import 'package:my_flutter_app/core/daily/khatam_estimate.dart';
import 'package:my_flutter_app/core/daily/rating_prompt.dart';
import 'package:my_flutter_app/core/prayer/next_prayer.dart';
import 'package:my_flutter_app/core/prayer/prayer_calculator.dart';
import 'package:my_flutter_app/core/prayer/prayer_models.dart';
import 'package:my_flutter_app/core/services/ayah_share_card.dart';
import 'package:my_flutter_app/core/storage/reader_preferences.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_study_data_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Hijri calendar (tabular, civil epoch)', () {
    test('known date pairs', () {
      const pairs = <(int, int, int), (int, int, int)>{
        (2000, 1, 1): (1420, 9, 24),
        (1979, 11, 21): (1400, 1, 1),
        (1999, 4, 17): (1420, 1, 1),
        (2023, 3, 23): (1444, 9, 1),
        (2024, 7, 8): (1446, 1, 1),
        (2025, 3, 1): (1446, 9, 1),
        (2026, 2, 18): (1447, 9, 1),
        (2026, 11, 22): (1448, 6, 11),
        (2027, 2, 8): (1448, 9, 1),
        (2030, 1, 1): (1451, 8, 25),
      };
      for (final entry in pairs.entries) {
        final g = entry.key;
        final h = entry.value;
        expect(
          HijriCalendar.fromGregorian(DateTime(g.$1, g.$2, g.$3)),
          HijriDate(h.$1, h.$2, h.$3),
          reason: '$g',
        );
        expect(
          HijriCalendar.toGregorian(HijriDate(h.$1, h.$2, h.$3)),
          DateTime.utc(g.$1, g.$2, g.$3),
        );
      }
    });

    test('epoch and leap-year cycle', () {
      // 1 Muharram 1 AH is 16 July 622 Julian (19 July proleptic Gregorian).
      expect(HijriCalendar.gregorianToJdn(622, 7, 19), HijriCalendar.epochJdn);
      expect(
        HijriCalendar.fromJdn(HijriCalendar.epochJdn),
        const HijriDate(1, 1, 1),
      );
      expect(
        [
          for (var y = 1; y <= 30; y++)
            if (HijriCalendar.isLeapYear(y)) y,
        ],
        [2, 5, 7, 10, 13, 16, 18, 21, 24, 26, 29],
      );
      var cycle = 0;
      for (var y = 1; y <= 30; y++) {
        cycle += HijriCalendar.daysInYear(y);
      }
      expect(cycle, 10631);
    });

    test('every day from 1900 to 2100 round-trips and advances by one', () {
      final start = HijriCalendar.gregorianToJdn(1900, 1, 1);
      final end = HijriCalendar.gregorianToJdn(2100, 1, 1);
      var previous = HijriCalendar.fromJdn(start - 1);
      for (var jdn = start; jdn < end; jdn++) {
        final date = HijriCalendar.fromJdn(jdn);
        expect(HijriCalendar.hijriToJdn(date.year, date.month, date.day), jdn);
        expect(
          date.day,
          inInclusiveRange(1, HijriCalendar.daysInMonth(date.year, date.month)),
        );
        if (date.day != 1) {
          expect(date.day, previous.day + 1);
          expect(date.month, previous.month);
        } else {
          expect(
            previous.day,
            HijriCalendar.daysInMonth(previous.year, previous.month),
          );
        }
        previous = date;
      }
    });

    test('Ramadan countdown window and day', () {
      // Calculated 1 Ramadan 1448 is 8 February 2027.
      RamadanStatus on(int y, int m, int d) =>
          HijriCalendar.ramadanStatus(DateTime(y, m, d));
      expect(on(2026, 11, 22).phase, RamadanPhase.none);
      expect(on(2026, 12, 9).phase, RamadanPhase.none); // 61 days
      expect(on(2026, 12, 10).phase, RamadanPhase.upcoming);
      expect(on(2026, 12, 10).days, 60);
      expect(on(2027, 2, 7).days, 1);
      expect(on(2027, 2, 8).phase, RamadanPhase.during);
      expect(on(2027, 2, 8).days, 1);
      expect(on(2027, 3, 9).days, 30);
      expect(on(2027, 3, 10).phase, RamadanPhase.none);
      expect(on(2027, 2, 8).calculated, isTrue);
    });

    test('the reader own Ramadan dates win over the calculation', () {
      final start = DateTime(2027, 2, 9); // one day after the calculation
      RamadanStatus on(int y, int m, int d) => HijriCalendar.ramadanStatus(
        DateTime(y, m, d),
        localStart: start,
        localDays: 29,
      );
      expect(on(2027, 2, 8).phase, RamadanPhase.upcoming);
      expect(on(2027, 2, 8).days, 1);
      expect(on(2027, 2, 8).calculated, isFalse);
      expect(on(2027, 2, 9).phase, RamadanPhase.during);
      expect(on(2027, 2, 9).days, 1);
      expect(on(2027, 3, 9).days, 29);
      // Their 29-day month is over although the table still says Ramadan.
      expect(on(2027, 3, 10).phase, RamadanPhase.none);
      // An old plan does not affect a later year.
      expect(on(2028, 1, 20).phase, RamadanPhase.upcoming);
      expect(on(2028, 1, 20).calculated, isTrue);
    });
  });

  group('Ayah of the day', () {
    test('is deterministic and depends only on the calendar date', () {
      final morning = DateTime(2026, 11, 22, 0, 1);
      final night = DateTime(2026, 11, 22, 23, 59);
      expect(DailyAyah.referenceFor(morning), DailyAyah.referenceFor(night));
      expect(
        DailyAyah.referenceFor(morning),
        DailyAyah.referenceFor(DateTime.utc(2026, 11, 22)),
      );
      expect(
        DailyAyah.forDate(morning).arabic,
        DailyAyah.forDate(night).arabic,
      );
    });

    test('valid reference for many dates, full cycle without repeats', () {
      final valid = RegExp(r'^\d{1,3}:\d{1,3}$');
      final count = DailyAyah.references.length;
      expect(DailyAyah.references.toSet().length, count);
      var day = DateTime.utc(2020, 1, 1);
      final seen = <String>[];
      for (var i = 0; i < 4000; i++) {
        final ayah = DailyAyah.forDate(day);
        expect(valid.hasMatch(ayah.reference), isTrue);
        expect(ayah.chapterId, inInclusiveRange(1, 114));
        expect(ayah.verseNumber, greaterThan(0));
        expect(ayah.arabic, isNotEmpty);
        seen.add(ayah.reference);
        day = day.add(const Duration(days: 1));
      }
      expect(seen.take(count).toSet().length, count);
      expect(seen[0], isNot(seen[1]));
    });

    test('embedded Arabic is exactly the bundled source text', () {
      final words = parseQuranStudyMorphology(
        File(
          'assets/quran_pages/quranic-corpus-morphology-0.4.txt',
        ).readAsStringSync(),
      );
      final insights =
          jsonDecode(
                File(
                  'assets/quran_pages/quran_page_insights.json',
                ).readAsStringSync(),
              )
              as Map;
      final bundled = <String>{
        for (final page in insights['pages'] as List)
          for (final verse in (page as Map)['verses'] as List)
            (verse as Map)['verseKey'] as String,
      };
      expect(dailyAyahArabic.keys.toSet(), DailyAyah.references.toSet());
      for (final reference in DailyAyah.references) {
        final verse = words[reference];
        expect(verse, isNotNull, reason: reference);
        expect(bundled.contains(reference), isTrue, reason: reference);
        expect(
          dailyAyahArabic[reference],
          verse!.map((word) => word.arabic).join(' '),
          reason: reference,
        );
        expect(
          verse.length,
          lessThanOrEqualTo(DailyAyah.maxWords),
          reason: reference,
        );
      }
    });

    test('footnote markers are removed only when they are plain 1, 2, 3', () {
      expect(
        withoutFootnoteMarkers('1 اے لوگو صبر سے مدد لو۔ 2'),
        'اے لوگو صبر سے مدد لو۔',
      );
      expect(
        withoutFootnoteMarkers('کہہ دو، 1 جنہوں نے ، 2'),
        'کہہ دو، جنہوں نے،',
      );
      expect(
        withoutFootnoteMarkers('بے شک تنگی کے ساتھ فراخی ہے'),
        'بے شک تنگی کے ساتھ فراخی ہے',
      );
      // Not a footnote sequence: left exactly as it is.
      expect(withoutFootnoteMarkers('ان میں سے 99 لوگ'), 'ان میں سے 99 لوگ');
      expect(withoutFootnoteMarkers('2 پہلے 1 بعد'), '2 پہلے 1 بعد');
    });
  });

  group('Ayah share card', () {
    test('keeps every ayah, even the longest, fully inside the card', () {
      final words = parseQuranStudyMorphology(
        File(
          'assets/quran_pages/quranic-corpus-morphology-0.4.txt',
        ).readAsStringSync(),
      );
      String arabic(String key) =>
          words[key]!.map((word) => word.arabic).join(' ');
      final short = AyahShareCard.layout(
        AyahShareContent(
          arabic: arabic('94:6'),
          reference: 'Surah Ash-Sharh · Ayah 6',
        ),
      );
      expect(short.fits, isTrue);
      expect(short.height, AyahShareCard.minHeight);
      expect(short.arabic.text!.toPlainText(), arabic('94:6'));

      final longest = AyahShareCard.layout(
        AyahShareContent(
          arabic: arabic('2:282'),
          reference: 'Surah Al-Baqarah · Ayah 282',
          translation: List.filled(260, 'translation').join(' '),
        ),
      );
      expect(longest.fits, isTrue);
      expect(longest.arabic.text!.toPlainText(), arabic('2:282'));
      expect(longest.arabic.didExceedMaxLines, isFalse);
      expect(longest.height, greaterThan(short.height));
      expect(longest.height, lessThanOrEqualTo(AyahShareCard.maxHeight));
      expect(longest.arabicFontSize, lessThan(short.arabicFontSize));
    });
  });

  group('Next prayer', () {
    // Manual times make every expectation exact: 05:30, 12:30, 16:00,
    // 18:15 and 19:45 in Karachi (UTC+5, no daylight saving).
    PrayerSettings settings() => PrayerSettings(
      location: prayerCities.first,
      prayers: const {
        PrayerId.fajr: PrayerRule(manualMinutes: 330),
        PrayerId.dhuhr: PrayerRule(manualMinutes: 750),
        PrayerId.asr: PrayerRule(manualMinutes: 960),
        PrayerId.maghrib: PrayerRule(manualMinutes: 1095),
        PrayerId.isha: PrayerRule(manualMinutes: 1185),
      },
    );
    DateTime karachi(int day, int hour, int minute) => DateTime.utc(
      2026,
      11,
      day,
      hour,
      minute,
    ).subtract(const Duration(hours: 5));

    setUpAll(PrayerCalculator.initialize);

    test('no location means nothing to show', () {
      expect(
        NextPrayer.resolve(const PrayerSettings(), DateTime.utc(2026, 11, 22)),
        isNull,
      );
    });

    test('picks the first prayer still ahead today', () {
      final next = NextPrayer.resolve(settings(), karachi(22, 14, 40))!;
      expect(next.prayer, PrayerId.asr);
      expect(next.atUtc, karachi(22, 16, 0));
      expect(next.isTomorrow, isFalse);
      expect(next.remainingMinutes(karachi(22, 14, 40)), 80);
      expect(next.dayTimes.length, 5);
    });

    test('at the exact prayer time it moves on to the following prayer', () {
      expect(
        NextPrayer.resolve(settings(), karachi(22, 16, 0))!.prayer,
        PrayerId.maghrib,
      );
    });

    test('after Isha it is Fajr of tomorrow', () {
      final now = karachi(22, 23, 30);
      final next = NextPrayer.resolve(settings(), now)!;
      expect(next.prayer, PrayerId.fajr);
      expect(next.atUtc, karachi(23, 5, 30));
      expect(next.isTomorrow, isTrue);
      expect(next.day, DateTime.utc(2026, 11, 23));
      expect(next.remainingMinutes(now), 360);
    });

    test('just after midnight Fajr belongs to today again', () {
      final next = NextPrayer.resolve(settings(), karachi(23, 0, 5))!;
      expect(next.prayer, PrayerId.fajr);
      expect(next.atUtc, karachi(23, 5, 30));
      expect(next.isTomorrow, isFalse);
      expect(next.dayOffset, 0);
    });

    test('countdown rounds up and never goes negative', () {
      final next = NextPrayer.resolve(settings(), karachi(22, 15, 59))!;
      expect(
        next.remainingMinutes(
          karachi(22, 15, 59).add(const Duration(seconds: 30)),
        ),
        1,
      );
      expect(next.remainingMinutes(karachi(22, 17, 0)), 0);
    });

    test('home summary replaces automatic Fajr after a manual edit', () {
      final automatic = PrayerSettings(location: prayerCities.first);
      final now = karachi(22, 0, 5);
      final before = NextPrayer.resolve(automatic, now)!;
      final after = NextPrayer.resolve(automatic.copyWith(prayers: {
        PrayerId.fajr: const PrayerRule(manualMinutes: 345),
      }), now)!;
      expect(after.prayer, PrayerId.fajr);
      expect(after.atUtc, karachi(22, 5, 45));
      expect(after.dayTimes[PrayerId.fajr], after.atUtc);
      expect(after.atUtc, isNot(before.atUtc));
      for (final id in PrayerId.values.skip(1)) {
        expect(after.dayTimes[id], before.dayTimes[id]);
      }
    });

    test('calculated times also resolve for a real location', () {
      final plain = PrayerSettings(location: prayerCities.first);
      final next = NextPrayer.resolve(plain, karachi(22, 23, 50))!;
      expect(next.prayer, PrayerId.fajr);
      expect(next.isTomorrow, isTrue);
    });
  });

  group('Khatam estimate', () {
    final today = DateTime(2026, 11, 22);
    String key(int daysAgo) =>
        KhatamEstimate.dateKey(today.subtract(Duration(days: daysAgo)));
    KhatamEstimate compute({
      int page = 187,
      int total = 550,
      Map<String, int> activity = const {},
      int target = 8,
    }) => KhatamEstimate.compute(
      currentPage: page,
      totalPages: total,
      activityCounts: activity,
      today: today,
      dailyTarget: target,
    );

    test('uses the recent pace when there are enough active days', () {
      final estimate = compute(activity: {key(0): 10, key(1): 12, key(3): 6});
      expect(estimate.pagesLeft, 363);
      expect(estimate.progress, closeTo(186 / 549, 1e-9));
      // 28 pages over the 7-day window = 4 a day.
      expect(estimate.daysAtPace, 91);
      expect(estimate.daysAtTarget, isNull);
    });

    test('one active day is not a pace: falls back to the daily target', () {
      final estimate = compute(activity: {key(0): 40});
      expect(estimate.daysAtPace, isNull);
      expect(estimate.daysAtTarget, 46);
      expect(estimate.dailyTarget, 8);
    });

    test('old activity outside the window is ignored', () {
      final estimate = compute(activity: {key(8): 30, key(9): 30});
      expect(estimate.daysAtPace, isNull);
      expect(estimate.daysAtTarget, 46);
    });

    test('a silly number is hidden rather than shown', () {
      // Two pages in a week would take years.
      final slow = compute(activity: {key(0): 1, key(1): 1}, target: 0);
      expect(slow.daysAtPace, isNull);
      expect(slow.hasEstimate, isFalse);
      expect(compute(target: 0).hasEstimate, isFalse);
    });

    test('finished, empty and out-of-range inputs', () {
      final done = compute(page: 550);
      expect(done.pagesLeft, 0);
      expect(done.progress, 1);
      expect(done.hasEstimate, isFalse);
      expect(compute(total: 0).hasEstimate, isFalse);
      expect(compute(total: 1).progress, 0);
      expect(compute(page: 9999).pagesLeft, 0);
      expect(compute(page: -5).progress, 0);
      expect(
        compute(page: 549, activity: {key(0): 50, key(1): 50}).daysAtPace,
        1,
      );
    });
  });

  group('Rating prompt', () {
    final now = DateTime.utc(2026, 11, 22, 10);
    RatingPromptDecision decide({
      RatingPromptState state = const RatingPromptState(),
      int streak = 0,
      int pages = 0,
      bool web = false,
      bool android = true,
      bool store = true,
      bool audio = false,
    }) => RatingPrompt.decide(
      state: state,
      now: now,
      streakDays: streak,
      totalPagesRead: pages,
      isWeb: web,
      isAndroid: android,
      canOpenStore: store,
      audioPlaying: audio,
    );

    test('waits for a positive moment', () {
      expect(decide(streak: 6, pages: 29), RatingPromptDecision.hidden);
      expect(decide(streak: 7), RatingPromptDecision.start);
      expect(decide(pages: 30), RatingPromptDecision.start);
    });

    test('never on web, off Android, without a store link or during audio', () {
      expect(decide(streak: 9, web: true), RatingPromptDecision.hidden);
      expect(decide(streak: 9, android: false), RatingPromptDecision.hidden);
      expect(decide(streak: 9, store: false), RatingPromptDecision.hidden);
      expect(decide(streak: 9, audio: true), RatingPromptDecision.hidden);
    });

    test('at most once per 90 days', () {
      RatingPromptState shown(int daysAgo, {bool dismissed = false}) =>
          RatingPromptState(
            lastPromptAt: now.subtract(Duration(days: daysAgo)),
            dismissed: dismissed,
          );
      // Unanswered: stays for a week, then rests.
      expect(decide(state: shown(0), streak: 9), RatingPromptDecision.keep);
      expect(decide(state: shown(6), streak: 9), RatingPromptDecision.keep);
      expect(decide(state: shown(7), streak: 9), RatingPromptDecision.hidden);
      expect(decide(state: shown(89), streak: 9), RatingPromptDecision.hidden);
      expect(decide(state: shown(90), streak: 9), RatingPromptDecision.start);
      // "Not now" hides it at once and for the whole cooldown.
      expect(
        decide(state: shown(0, dismissed: true), streak: 9),
        RatingPromptDecision.hidden,
      );
      expect(
        decide(state: shown(89, dismissed: true), streak: 9),
        RatingPromptDecision.hidden,
      );
      expect(
        decide(state: shown(90, dismissed: true), streak: 9),
        RatingPromptDecision.start,
      );
      expect(
        decide(state: shown(90, dismissed: true)),
        RatingPromptDecision.hidden,
      );
    });

    test('never again after rating, and a clock set back stays quiet', () {
      expect(
        decide(
          state: const RatingPromptState(rated: true),
          streak: 30,
          pages: 900,
        ),
        RatingPromptDecision.hidden,
      );
      expect(
        decide(
          state: RatingPromptState(
            lastPromptAt: now.add(const Duration(days: 2)),
          ),
          streak: 9,
        ),
        RatingPromptDecision.hidden,
      );
    });

    test('state is persisted by ReaderPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = ReaderPreferences();
      final empty = await prefs.loadRatingPromptState();
      expect(empty.lastPromptAt, isNull);
      expect(empty.dismissed, isFalse);
      expect(empty.rated, isFalse);
      await prefs.saveRatingPromptState(
        RatingPromptState(lastPromptAt: now, dismissed: true),
      );
      final saved = await prefs.loadRatingPromptState();
      expect(saved.lastPromptAt!.isAtSameMomentAs(now), isTrue);
      expect(saved.dismissed, isTrue);
      expect(saved.rated, isFalse);
    });
  });
}
