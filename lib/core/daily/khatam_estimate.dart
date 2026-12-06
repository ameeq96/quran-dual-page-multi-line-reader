import 'package:flutter/foundation.dart';

/// Overall Quran progress and an honest guess at when the reader will finish.
///
/// Progress and pages left are the same figures the Plans & Hifz screen
/// shows (current page against the edition's page count). The estimate is
/// only offered when it means something:
///
/// * [daysAtPace] needs reading on at least [minActiveDays] of the last
///   [paceWindowDays] days. The pace is the pages opened in that window
///   divided by the whole window, so skipped days slow it down.
/// * [daysAtTarget] is the fallback when there is no recent pace: how long
///   the reader's own daily target would take.
/// * Anything longer than [maxDays] is dropped rather than shown.
@immutable
class KhatamEstimate {
  const KhatamEstimate({
    required this.progress,
    required this.pagesLeft,
    this.daysAtPace,
    this.daysAtTarget,
    this.dailyTarget = 0,
  });

  static const int paceWindowDays = 7;
  static const int minActiveDays = 2;
  static const int maxDays = 730;

  /// 0-1 share of the Mushaf behind the current page.
  final double progress;
  final int pagesLeft;

  /// Days to finish at the recent reading pace, or null without enough data.
  final int? daysAtPace;

  /// Days to finish at [dailyTarget] pages a day; only set when
  /// [daysAtPace] is not.
  final int? daysAtTarget;
  final int dailyTarget;

  bool get hasEstimate => daysAtPace != null || daysAtTarget != null;

  static String dateKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  /// [activityCounts] maps a local `yyyy-MM-dd` day to the pages opened that
  /// day (the reader controller's `readingActivityCounts`).
  static KhatamEstimate compute({
    required int currentPage,
    required int totalPages,
    required Map<String, int> activityCounts,
    required DateTime today,
    required int dailyTarget,
  }) {
    if (totalPages <= 1) {
      return const KhatamEstimate(progress: 0, pagesLeft: 0);
    }
    final page = currentPage.clamp(1, totalPages);
    final progress = ((page - 1) / (totalPages - 1)).clamp(0.0, 1.0);
    final pagesLeft = totalPages - page;
    if (pagesLeft <= 0) {
      return KhatamEstimate(progress: progress, pagesLeft: 0);
    }

    var pagesInWindow = 0;
    var activeDays = 0;
    final anchor = DateTime(today.year, today.month, today.day, 12);
    for (var back = 0; back < paceWindowDays; back++) {
      final count =
          activityCounts[dateKey(anchor.subtract(Duration(days: back)))] ?? 0;
      if (count > 0) {
        pagesInWindow += count;
        activeDays++;
      }
    }

    int? atPace;
    if (activeDays >= minActiveDays && pagesInWindow > 0) {
      final days = (pagesLeft * paceWindowDays / pagesInWindow).ceil();
      if (days >= 1 && days <= maxDays) atPace = days;
    }
    int? atTarget;
    if (atPace == null && dailyTarget > 0) {
      final days = (pagesLeft / dailyTarget).ceil();
      if (days >= 1 && days <= maxDays) atTarget = days;
    }
    return KhatamEstimate(
      progress: progress,
      pagesLeft: pagesLeft,
      daysAtPace: atPace,
      daysAtTarget: atTarget,
      dailyTarget: dailyTarget,
    );
  }
}
