import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

class QuranJuzAudioRange {
  const QuranJuzAudioRange(
      {required this.chapterId,
      required this.firstVerse,
      required this.lastVerse,
      required this.chapterLastVerse});
  final int chapterId, firstVerse, lastVerse, chapterLastVerse;

  ({Duration start, Duration? end, List<Map<String, dynamic>> timings}) clip(
      List<Map<String, dynamic>> timings) {
    final selected = <Map<String, dynamic>>[];
    final byVerse = <String, Map<String, dynamic>?>{};
    for (final timing in timings) {
      final key = timing['verse_key'];
      if (key is String) {
        // Duplicate timestamps must remain invalid, even for a third match.
        byVerse[key] = byVerse.containsKey(key) ? null : timing;
      }
    }
    var previousEnd = -1;
    for (var verse = firstVerse; verse <= lastVerse; verse++) {
      final found = byVerse['$chapterId:$verse'];
      if (found == null) {
        throw StateError(
            'Exact Ayah timings are unavailable for this Qari. Choose another Qari.');
      }
      final from = found['timestamp_from'],
          to = found['timestamp_to'];
      if (from is! int ||
          to is! int ||
          from < 0 ||
          to <= from ||
          from < previousEnd) {
        throw StateError('Invalid Ayah timings. Choose another Qari.');
      }
      previousEnd = to;
      selected.add(found);
    }
    final offset =
        firstVerse == 1 ? 0 : selected.first['timestamp_from'] as int;
    return (
      start: Duration(milliseconds: offset),
      end: lastVerse == chapterLastVerse
          ? null
          : Duration(milliseconds: selected.last['timestamp_to'] as int),
      timings: [
        for (final t in selected)
          {
            ...t,
            'timestamp_from': (t['timestamp_from'] as int) - offset,
            'timestamp_to': (t['timestamp_to'] as int) - offset
          }
      ]
    );
  }
}

/// Compact ranges derived from the existing bundled Ayah/Juz metadata.
class QuranJuzAudio {
  static Future<Map<int, List<QuranJuzAudioRange>>>? _cached;
  static Future<List<QuranJuzAudioRange>> ranges(int juz) async {
    if (juz < 1 || juz > 30) throw ArgumentError('Choose Sipara 1–30.');
    final mapping = await (_cached ??= _load());
    return mapping[juz]!;
  }

  static Future<Map<int, List<QuranJuzAudioRange>>> _load() async {
    try {
      return await compute(
          parse,
          await rootBundle
              .loadString('assets/quran_pages/quran_page_insights.json'));
    } catch (_) {
      _cached = null;
      rethrow;
    }
  }

  static Map<int, List<QuranJuzAudioRange>> parse(String source) {
    final payload = jsonDecode(source) as Map<String, dynamic>;
    final verses = <int, int>{};
    for (final page in (payload['pages'] as List)) {
      for (final verse in (page['verses'] as List)) {
        final c = verse['chapterId'] as int,
            v = verse['verseNumber'] as int,
            j = verse['juzNumber'] as int;
        if (c < 1 ||
            c > 114 ||
            v < 1 ||
            v > 286 ||
            j < 1 ||
            j > 30 ||
            verse['verseKey'] != '$c:$v') {
          throw const FormatException('Invalid Ayah mapping');
        }
        final key = c * 1000 + v;
        if (verses.containsKey(key) && verses[key] != j) {
          throw const FormatException('Conflicting Ayah mapping');
        }
        verses[key] = j;
      }
    }
    if (verses.length != 6236) {
      throw const FormatException('Incomplete Quran mapping');
    }
    final keys = verses.keys.toList()..sort();
    final last = <int, int>{};
    for (final key in keys) {
      last[key ~/ 1000] = key % 1000;
    }
    if (last.length != 114) {
      throw const FormatException('Incomplete chapter mapping');
    }
    final result = <int, List<QuranJuzAudioRange>>{};
    var previousJuz = 1, previousChapter = 1, previousVerse = 0;
    for (final key in keys) {
      final c = key ~/ 1000, v = key % 1000, j = verses[key]!;
      if ((c == previousChapter
              ? v != previousVerse + 1
              : c != previousChapter + 1 || v != 1) ||
          j < previousJuz ||
          j > previousJuz + 1) {
        throw const FormatException('Non-contiguous Quran mapping');
      }
      final ranges = result.putIfAbsent(j, () => []);
      if (ranges.isNotEmpty && ranges.last.chapterId == c) {
        final old = ranges.removeLast();
        ranges.add(QuranJuzAudioRange(
            chapterId: c,
            firstVerse: old.firstVerse,
            lastVerse: v,
            chapterLastVerse: last[c]!));
      } else {
        ranges.add(QuranJuzAudioRange(
            chapterId: c,
            firstVerse: v,
            lastVerse: v,
            chapterLastVerse: last[c]!));
      }
      previousJuz = j;
      previousChapter = c;
      previousVerse = v;
    }
    if (result.length != 30) {
      throw const FormatException('Incomplete Juz mapping');
    }
    return Map.unmodifiable(result
        .map((k, v) => MapEntry(k, List<QuranJuzAudioRange>.unmodifiable(v))));
  }
}

class QuranJuzPlayback {
  const QuranJuzPlayback(
      {required this.juz,
      required this.chapterId,
      required this.originalOffset});
  final int juz, chapterId;
  final Duration originalOffset;
  static final _players = Expando<QuranJuzPlayback>();
  static QuranJuzPlayback? forPlayer(Object player) => _players[player];
  static void set(Object player, QuranJuzPlayback? value) {
    _players[player] = value;
  }
}
