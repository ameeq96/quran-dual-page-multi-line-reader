import 'package:shared_preferences/shared_preferences.dart';
import '../storage/reader_profile_store.dart';

/// Query matching only: Quran text and displayed names are never modified.
class ReaderSearchMatcher {
  static final _nonAscii = RegExp(r'[^\x00-\x7f]');
  static final _asciiSeparators = RegExp(r'[^a-z0-9]+');
  static final _diacritics = RegExp(r'[\u0610-\u061a\u064b-\u065f\u0670\u06d6-\u06edـ]');
  static final _separators = RegExp(r"[^a-z0-9\u0621-\u06ff]+");
  static final _whitespace = RegExp(r'\s+');
  static final _prefix = RegExp(r'^(surah|surat|sura|sipara|para|juz)(?=[a-z0-9])');
  static final _digits = RegExp(r'^[0-9]+$');
  static final _article = RegExp(r'^al(?=[a-z]{3})');
  static final _vowels = RegExp(r'[aeiou]');
  static final _glides = RegExp(r'[yw]');
  static final _repeated = RegExp(r'(.)\1+');

  static String normalize(String value) {
    var text = value.toLowerCase();
    if (!_nonAscii.hasMatch(text)) {
      return text.replaceAll(_asciiSeparators, ' ').trim();
    }
    text = text.replaceAll(
        _diacritics, '');
    const folds = {
      'أ': 'ا',
      'إ': 'ا',
      'آ': 'ا',
      'ٱ': 'ا',
      'ى': 'ی',
      'ي': 'ی',
      'ك': 'ک',
      'ة': 'ہ',
      'ۃ': 'ہ',
      'ه': 'ہ',
      'ā': 'a',
      'á': 'a',
      'â': 'a',
      'ī': 'i',
      'í': 'i',
      'ū': 'u',
      'ú': 'u',
      'ḥ': 'h',
      'ṣ': 's',
      'ḍ': 'd',
      'ṭ': 't',
      'ẓ': 'z',
      'š': 'sh'
    };
    folds.forEach((from, to) => text = text.replaceAll(from, to));
    for (var n = 0; n < 10; n++) {
      text = text
          .replaceAll(String.fromCharCode(0x660 + n), '$n')
          .replaceAll(String.fromCharCode(0x6f0 + n), '$n');
    }
    return text
        .replaceAll(_separators, ' ')
        .trim()
        .replaceAll(_whitespace, ' ');
  }

  static List<String> _terms(String query) {
    var text = normalize(query);
    const ignored = {
      'surah',
      'sura',
      'surat',
      'juz',
      'para',
      'sipara',
      'number',
      'سورہ',
      'سورت',
      'سورۃ',
      'سورة',
      'پارہ',
      'جزء',
      'ال',
      'al',
      'ar',
      'as',
      'ash',
      'at',
      'an',
      'az',
      'ad'
    };
    if (!ignored.contains(text.split(' ').first)) {
      text = text.replaceFirst(
          _prefix, '');
    }
    return text
        .split(' ')
        .where((t) => t.isNotEmpty && !ignored.contains(t))
        .toList();
  }

  static String _phonetic(String word) {
    var text = word;
    if (_digits.hasMatch(text)) return '';
    const arabic = {
      'ا': 'a',
      'ب': 'b',
      'ت': 't',
      'ث': 'th',
      'ج': 'j',
      'ح': 'h',
      'خ': 'kh',
      'د': 'd',
      'ذ': 'dh',
      'ر': 'r',
      'ز': 'z',
      'س': 's',
      'ش': 'sh',
      'ص': 's',
      'ض': 'd',
      'ط': 't',
      'ظ': 'z',
      'ع': '',
      'غ': 'gh',
      'ف': 'f',
      'ق': 'q',
      'ک': 'k',
      'ل': 'l',
      'م': 'm',
      'ن': 'n',
      'ہ': 'h',
      'و': 'w',
      'ی': 'y',
      'ء': '',
      'ؤ': 'w',
      'ئ': 'y'
    };
    if (_nonAscii.hasMatch(text)) {
      arabic.forEach((from, to) => text = text.replaceAll(from, to));
    }
    text = text.replaceFirst(_article, '');
    text = text.replaceAll('q', 'k').replaceAll(_vowels, '');
    if (text.length > 1) {
      text = text[0] + text.substring(1).replaceAll(_glides, '');
    }
    return text.replaceAllMapped(_repeated, (m) => m[1]!);
  }

  static int _distance(String a, String b) {
    // A transposition only needs the previous two rows.
    var older = List<int>.filled(b.length + 1, 0);
    var previous = List<int>.generate(b.length + 1, (j) => j);
    var current = List<int>.filled(b.length + 1, 0);
    for (var i = 1; i <= a.length; i++) {
      current[0] = i;
      for (var j = 1; j <= b.length; j++) {
        var v = previous[j] + 1;
        final insert = current[j - 1] + 1;
        final change = previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
        if (insert < v) v = insert;
        if (change < v) v = change;
        if (i > 1 &&
            j > 1 &&
            a[i - 1] == b[j - 2] &&
            a[i - 2] == b[j - 1] &&
            older[j - 2] + 1 < v) {
          v = older[j - 2] + 1;
        }
        current[j] = v;
      }
      final reuse = older;
      older = previous;
      previous = current;
      current = reuse;
    }
    return previous.last;
  }

  static int score(String query, Iterable<String> fields) {
    return _scoreTerms(_terms(query), fields);
  }

  static int _scoreTerms(List<String> terms, Iterable<String> fields) {
    if (terms.isEmpty) return 1;
    final values = fields.map(normalize).toList();
    late final words = values
        .expand((v) => [...v.split(' '), v.replaceAll(' ', '')])
        .where((v) => v.isNotEmpty)
        .toSet();
    var total = 0;
    for (final term in terms) {
      var best = 0;
      for (final value in values) {
        if (value == term) {
          best = 500;
          break;
        }
      }
      if (best == 500) {
        total += best;
        continue;
      }
      final numeric = _digits.hasMatch(term);
      String? phonetic;
      for (final word in words) {
        var rank = 0;
        if (word == term) {
          rank = 450;
        } else if (word.startsWith(term)) {
          rank = 350;
        } else if (!numeric && word.contains(term)) {
          rank = 250;
        } else if (term.length >= 3) {
          if (best >= 250) continue;
          final key = phonetic ??= _phonetic(term);
          final other = key.length >= 2 ? _phonetic(word) : '';
          if (key.length >= 2 && key == other) {
            rank = 180;
          } else if (key.length >= 2 && other.startsWith(key)) {
            rank = 140;
          } else if (term.length >= 4 &&
              word.length >= 4 &&
              term.length <= 64 &&
              word.length <= 64 &&
              (term.length - word.length).abs() <= 2 &&
              _distance(term, word) <= (term.length >= 8 ? 2 : 1)) {
            rank = 100;
          }
        }
        if (rank > best) best = rank;
        if (best == 450) break;
      }
      if (best == 0) return 0;
      total += best;
    }
    return total;
  }

  static List<T> rank<T>(
      Iterable<T> items, String query, Iterable<String> Function(T) fields) {
    final terms = _terms(query);
    if (terms.isEmpty) return items.toList(growable: false);
    final scored = <({T item, int score, int index})>[];
    var index = 0;
    for (final item in items) {
      final value = _scoreTerms(terms, fields(item));
      if (value > 0) scored.add((item: item, score: value, index: index));
      index++;
    }
    scored.sort((a, b) {
      final order = b.score.compareTo(a.score);
      return order == 0 ? a.index.compareTo(b.index) : order;
    });
    return scored.map((v) => v.item).toList(growable: false);
  }
}

/// Search history stays on this device and is separated by local profile.
class ReaderSearchHistory {
  static Future<void> _writes = Future.value();
  static String _key(String scope, String profile) => ReaderProfileStore.keyFor('reader.recentSearches.$scope', profile);
  static Future<List<String>> read(String scope) async {
    final profile = ReaderProfileStore.instance.activeId;
    try {
      await _writes;
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(_key(scope, profile)) ?? const <String>[])
          .where((value) => value.trim().isNotEmpty && value.length <= 80).take(6).toList(growable: false);
    } catch (_) { return const []; }
  }
  static Future<void> remember(String scope, String query) {
    final value = query.trim();
    if (value.isEmpty || value.length > 80) return Future.value();
    final profile = ReaderProfileStore.instance.activeId;
    final key = _key(scope, profile);
    final task = _writes.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final old = prefs.getStringList(key) ?? const <String>[];
      await prefs.setStringList(key, [value, ...old.where((item) => ReaderSearchMatcher.normalize(item) != ReaderSearchMatcher.normalize(value))].take(6).toList());
    });
    _writes = task.catchError((Object _) {});
    return _writes;
  }
  static Future<void> clear(String scope) {
    final key = _key(scope, ReaderProfileStore.instance.activeId);
    final task = _writes.then((_) async { await (await SharedPreferences.getInstance()).remove(key); });
    _writes = task.catchError((Object _) {});
    return _writes;
  }
}
