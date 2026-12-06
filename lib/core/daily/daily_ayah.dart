import 'package:flutter/foundation.dart';

import 'daily_ayah_texts.dart';

/// One ayah for a calendar day.
@immutable
class DailyAyah {
  const DailyAyah({required this.reference, required this.arabic});

  /// `surah:ayah`, for example `2:153`.
  final String reference;

  /// The ayah exactly as the bundled Tanzil Uthmani text has it (the same
  /// text the Word study screen shows).
  final String arabic;

  int get chapterId => int.parse(reference.split(':').first);
  int get verseNumber => int.parse(reference.split(':').last);

  /// Complete, self-contained ayahs that read well on their own: duas,
  /// reminders of mercy, patience, gratitude and good character. Every ayah
  /// is at most [maxWords] words so the home card stays calm. Kept in Mushaf
  /// order; [forDate] walks them in a scattered order.
  ///
  /// The Arabic for each reference lives in `daily_ayah_texts.dart`, which is
  /// generated from the bundled corpus (see `tool/daily_ayah/`) and checked
  /// against it by `test/daily_ayah_test.dart`. Add a reference here, then
  /// regenerate.
  static const List<String> references = <String>[
    '2:45', '2:110', '2:112', '2:152', '2:153', '2:155', '2:156', '2:163',
    '2:186', '2:195', '2:201', '2:245', '2:250', '2:257', '2:261', '2:263',
    '3:8', '3:9', '3:18', '3:26', '3:31', '3:92', '3:134', '3:139',
    '3:147', '3:159', '3:173', '3:185', '3:190', '3:191', '3:193', '3:200',
    '4:1', '4:36', '4:58', '4:86', '4:110', '5:8', '6:54', '6:59',
    '6:162', '7:23', '7:56', '7:156', '7:180', '7:199', '7:205', '8:2',
    '8:46', '9:51', '9:129', '10:57', '10:62', '10:107', '11:6', '11:114',
    '12:64', '12:87', '13:28', '13:29', '14:7', '14:34', '14:40', '14:41',
    '15:9', '15:99', '16:18', '16:53', '16:90', '16:97', '16:125', '16:128',
    '17:9', '17:23', '17:24', '17:44', '17:80', '17:82', '18:10', '18:46',
    '18:109', '20:8', '20:14', '20:25', '20:114', '21:35', '21:87', '21:107',
    '22:46', '23:1', '23:109', '23:118', '24:22', '25:63', '25:74', '27:19',
    '28:24', '28:77', '29:45', '29:57', '29:69', '30:21', '31:14', '31:17',
    '31:18', '33:21', '33:41', '33:56', '33:70', '35:15', '35:28', '39:9',
    '39:10', '39:18', '39:53', '40:7', '40:44', '40:60', '41:30', '41:33',
    '41:34', '42:25', '42:36', '46:13', '47:7', '48:4', '49:10', '49:12',
    '49:13', '50:16', '51:56', '53:39', '54:17', '55:13', '55:60', '59:10',
    '59:18', '59:21', '59:22', '61:13', '62:10', '63:9', '64:11', '64:16',
    '65:3', '65:7', '67:2', '68:4', '71:10', '73:8', '76:9', '87:14',
    '93:5', '93:11', '94:5', '94:6', '94:7', '94:8', '95:4', '96:1',
    '99:7', '99:8',
  ];

  static const int maxWords = 32;

  /// Step through [references] by this many places each day. It shares no
  /// factor with the list length, so every ayah appears once before any
  /// repeats, and neighbouring days come from different parts of the Quran.
  static const int _stride = 37;

  /// Whole days since 1 January 2000 for the calendar day of [date].
  static int dayNumber(DateTime date) => DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).difference(DateTime.utc(2000)).inDays;

  /// The reference for the calendar day of [date]. It depends on nothing but
  /// that date, so everyone sees the same ayah on the same day.
  static String referenceFor(DateTime date) =>
      references[(dayNumber(date) * _stride) % references.length];

  static DailyAyah forDate(DateTime date) {
    final reference = referenceFor(date);
    return DailyAyah(reference: reference, arabic: dailyAyahArabic[reference]!);
  }
}

/// Removes the orphaned footnote numbers a bundled translation carries.
///
/// The bundled Urdu translation was exported with its footnote markers left
/// in as bare numbers ("1 ... 2") while the footnotes themselves are not
/// bundled. The markers are dropped only when the stand-alone numbers in the
/// text are exactly 1, 2, 3 and so on in order; any other number is left
/// alone and the text is returned untouched. No word is ever changed.
String withoutFootnoteMarkers(String text) {
  final marker = RegExp(r'(?<![0-9A-Za-z])[0-9]{1,2}(?![0-9A-Za-z])');
  final found = marker.allMatches(text).toList();
  if (found.isEmpty) return text.trim();
  for (var i = 0; i < found.length; i++) {
    if (found[i].group(0) != '${i + 1}') return text.trim();
  }
  return text
      .replaceAll(marker, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(RegExp(r'\s+([،۔,.;:!?])'), (m) => m.group(1)!)
      .trim();
}
