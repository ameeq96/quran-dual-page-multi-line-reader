import 'package:flutter/foundation.dart';

import 'prayer_calculator.dart';
import 'prayer_models.dart';

/// The next prayer after a given instant, with the timetable of its day.
@immutable
class NextPrayer {
  const NextPrayer({
    required this.prayer,
    required this.atUtc,
    required this.day,
    required this.dayOffset,
    required this.dayTimes,
  });

  final PrayerId prayer;
  final DateTime atUtc;

  /// The calendar day (in the prayer location's zone) [prayer] belongs to.
  final DateTime day;

  /// [day] relative to today in the location's zone: 0 today, 1 tomorrow
  /// (after Isha), -1 when a late Isha from yesterday is still ahead.
  final int dayOffset;

  /// All available prayer times of [day], as UTC instants.
  final Map<PrayerId, DateTime> dayTimes;

  bool get isTomorrow => dayOffset > 0;

  /// Time left from [now], never negative.
  Duration remaining(DateTime now) {
    final left = atUtc.difference(now.toUtc());
    return left.isNegative ? Duration.zero : left;
  }

  /// Whole minutes left from [now], rounded up so a countdown never shows
  /// zero while the prayer is still ahead.
  int remainingMinutes(DateTime now) {
    final seconds = remaining(now).inSeconds;
    return (seconds + 59) ~/ 60;
  }

  /// Picks the first prayer strictly after [now] using the saved prayer
  /// [settings] (location, method and per-prayer adjustments). Returns null
  /// when no location is set or no time can be calculated.
  static NextPrayer? resolve(PrayerSettings settings, DateTime now) {
    if (settings.location == null) return null;
    final instant = now.toUtc();
    final today = PrayerCalculator.dateInZone(instant, settings);
    NextPrayer? best;
    // Yesterday is included because a high-latitude Isha can fall after
    // local midnight; two days ahead covers a day with missing times.
    for (var offset = -1; offset <= 2; offset++) {
      final day = today.add(Duration(days: offset));
      final times = PrayerCalculator.timesForDate(settings, day);
      for (final id in PrayerId.values) {
        final at = times[id];
        if (at == null || !at.isAfter(instant)) continue;
        if (best == null || at.isBefore(best.atUtc)) {
          best = NextPrayer(
            prayer: id,
            atUtc: at,
            day: day,
            dayOffset: offset,
            dayTimes: Map<PrayerId, DateTime>.unmodifiable(times),
          );
        }
      }
      if (best != null && offset >= 0) break;
    }
    return best;
  }
}
