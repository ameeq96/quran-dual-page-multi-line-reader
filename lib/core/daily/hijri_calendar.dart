import 'package:flutter/foundation.dart';

/// A date in the Islamic (Hijri) calendar. [month] is 1 (Muharram) to 12
/// (Dhu al-Hijjah).
@immutable
class HijriDate {
  const HijriDate(this.year, this.month, this.day);

  final int year;
  final int month;
  final int day;

  @override
  bool operator ==(Object other) =>
      other is HijriDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => '$day/$month/$year AH';
}

/// Where today sits relative to Ramadan.
enum RamadanPhase { none, upcoming, during }

@immutable
class RamadanStatus {
  const RamadanStatus(this.phase, {this.days = 0, this.calculated = true});

  static const RamadanStatus none = RamadanStatus(RamadanPhase.none);

  final RamadanPhase phase;

  /// Days until the first fast when [phase] is upcoming; the day of Ramadan
  /// (1-30) when it is during.
  final int days;

  /// True when the figure comes from the tabular calendar below, false when
  /// it comes from the Ramadan dates the user entered in Worship companions.
  final bool calculated;
}

/// Tabular (arithmetic) Islamic calendar, civil epoch.
///
/// Algorithm: the classic 30-year cycle. A year has 12 months that alternate
/// 30 and 29 days (354 days); in the 11 leap years of each cycle (years 2, 5,
/// 7, 10, 13, 16, 18, 21, 24, 26 and 29) the last month has 30 days instead
/// of 29, so a cycle is exactly 10631 days. The epoch, 1 Muharram 1 AH, is
/// Friday 16 July 622 in the Julian calendar (Julian day number 1948440).
/// This is the variant often called the "civil" or "Kuwaiti" tabular
/// calendar. Conversion goes through the Julian day number in both
/// directions, so it needs no tables, network or platform support.
///
/// Accuracy: this is a calculation, not a sighting. Real months begin when
/// the new crescent is seen (or when a national authority announces it), so
/// the date shown can differ from the local calendar by a day, occasionally
/// two, and the difference varies by country. The civil day is used as is:
/// the Islamic day really begins at sunset, which this ignores. The interface
/// therefore labels the date as calculated, and the Ramadan dates a user
/// enters in Worship companions always win over the arithmetic.
abstract final class HijriCalendar {
  /// Julian day number of 1 Muharram 1 AH (civil epoch).
  static const int epochJdn = 1948440;

  static const int ramadanMonth = 9;

  /// How close Ramadan must be before the home screen counts down to it.
  static const int countdownWindowDays = 60;

  static bool isLeapYear(int year) => (11 * year + 14) % 30 < 11;

  static int daysInMonth(int year, int month) {
    if (month == 12) return isLeapYear(year) ? 30 : 29;
    return month.isOdd ? 30 : 29;
  }

  static int daysInYear(int year) => isLeapYear(year) ? 355 : 354;

  /// Julian day number of a Gregorian calendar date (Fliegel and Van
  /// Flandern).
  static int gregorianToJdn(int year, int month, int day) {
    final a = (14 - month) ~/ 12;
    final y = year + 4800 - a;
    final m = month + 12 * a - 3;
    return day +
        (153 * m + 2) ~/ 5 +
        365 * y +
        y ~/ 4 -
        y ~/ 100 +
        y ~/ 400 -
        32045;
  }

  /// Julian day number of a Hijri date. Months before [month] contribute
  /// `ceil(29.5 * (month - 1))` days; leap days before [year] contribute
  /// `floor((3 + 11 * year) / 30)`.
  static int hijriToJdn(int year, int month, int day) =>
      day +
      (59 * (month - 1) + 1) ~/ 2 +
      (year - 1) * 354 +
      (3 + 11 * year) ~/ 30 +
      epochJdn -
      1;

  static HijriDate fromJdn(int jdn) {
    final elapsed = jdn - epochJdn;
    // A close first guess from the mean year length, then exact correction.
    var year = (30 * elapsed + 10646) ~/ 10631;
    if (year < 1) year = 1;
    while (year > 1 && hijriToJdn(year, 1, 1) > jdn) {
      year--;
    }
    while (hijriToJdn(year + 1, 1, 1) <= jdn) {
      year++;
    }
    var month = 1;
    while (month < 12 && hijriToJdn(year, month + 1, 1) <= jdn) {
      month++;
    }
    return HijriDate(year, month, jdn - hijriToJdn(year, month, 1) + 1);
  }

  /// The Hijri date for the calendar day of [date]. Only its year, month and
  /// day are read, so pass a local date for "today where the user is".
  static HijriDate fromGregorian(DateTime date) =>
      fromJdn(gregorianToJdn(date.year, date.month, date.day));

  /// The Gregorian calendar day (as a UTC midnight) of a Hijri date.
  static DateTime toGregorian(HijriDate date) {
    final jdn = hijriToJdn(date.year, date.month, date.day);
    var f = jdn + 68569;
    final n = 4 * f ~/ 146097;
    f = f - (146097 * n + 3) ~/ 4;
    final i = 4000 * (f + 1) ~/ 1461001;
    f = f - 1461 * i ~/ 4 + 31;
    final j = 80 * f ~/ 2447;
    final day = f - 2447 * j ~/ 80;
    f = j ~/ 11;
    final month = j + 2 - 12 * f;
    final year = 100 * (n - 49) + i + f;
    return DateTime.utc(year, month, day);
  }

  static int _dayNumber(DateTime date) =>
      gregorianToJdn(date.year, date.month, date.day);

  /// Ramadan countdown or day for the calendar day of [today].
  ///
  /// [localStart] and [localDays] are the Ramadan dates the user entered in
  /// Worship companions (their own local calendar). While those dates are
  /// current or upcoming they are used as given; otherwise the tabular
  /// calendar answers.
  static RamadanStatus ramadanStatus(
    DateTime today, {
    DateTime? localStart,
    int? localDays,
    int window = countdownWindowDays,
  }) {
    final todayNumber = _dayNumber(today);
    if (localStart != null) {
      final start = _dayNumber(localStart);
      final length = localDays == 29 ? 29 : 30;
      final sinceStart = todayNumber - start;
      if (sinceStart >= 0 && sinceStart < length) {
        return RamadanStatus(
          RamadanPhase.during,
          days: sinceStart + 1,
          calculated: false,
        );
      }
      if (sinceStart < 0 && -sinceStart <= 120) {
        // The user's own start date is ahead: never contradict it.
        return -sinceStart <= window
            ? RamadanStatus(
                RamadanPhase.upcoming,
                days: -sinceStart,
                calculated: false,
              )
            : RamadanStatus.none;
      }
      if (sinceStart >= length && sinceStart < length + 30) {
        // Their Ramadan has just ended, whatever the arithmetic says.
        return RamadanStatus.none;
      }
    }
    final hijri = fromJdn(todayNumber);
    if (hijri.month == ramadanMonth) {
      return RamadanStatus(RamadanPhase.during, days: hijri.day);
    }
    final ramadanYear = hijri.month < ramadanMonth ? hijri.year : hijri.year + 1;
    final until = hijriToJdn(ramadanYear, ramadanMonth, 1) - todayNumber;
    if (until >= 1 && until <= window) {
      return RamadanStatus(RamadanPhase.upcoming, days: until);
    }
    return RamadanStatus.none;
  }
}
