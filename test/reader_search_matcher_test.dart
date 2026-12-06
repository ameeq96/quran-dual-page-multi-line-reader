import 'package:flutter_test/flutter_test.dart';
import 'package:my_flutter_app/core/services/reader_search_matcher.dart';

void main() {
  test('alternate names, prefixes, category words and scripts', () {
    for (final query in [
      'reh',
      'Rehman',
      'Surah ar Rehman',
      'surahreh',
      'رَحْمٰن',
      'رحمان'
    ]) {
      expect(ReaderSearchMatcher.score(query, ['55', 'Ar-Rahman', 'الرحمن']),
          greaterThan(0),
          reason: query);
    }
    expect(
        ReaderSearchMatcher.score('Yaseen', ['Ya-Sin', 'يس']), greaterThan(0));
    expect(ReaderSearchMatcher.score('Sipara۳۰', ['30']), greaterThan(0));
    expect(ReaderSearchMatcher.score('surah rahamn', ['Ar Rahman']),
        greaterThan(0));
    expect(ReaderSearchMatcher.score('zzzzzz', ['Ar Rahman']), 0);
    expect(ReaderSearchMatcher.score('2', ['12']), 0);
    expect(ReaderSearchMatcher.score('Surah', ['Al-Kawthar']), greaterThan(0));
    expect(ReaderSearchMatcher.score('Surah Al Fatihah', ['Al-Fatihah']),
        greaterThan(0));
  });
  test('stable rank with exact before fuzzy and empty preserves order', () {
    final values = ['Rahmaan', 'Rahman', 'Rehman'];
    expect(
        ReaderSearchMatcher.rank(values, 'Rehman', (v) => [v]).first, 'Rehman');
    expect(ReaderSearchMatcher.rank(values, '', (v) => [v]), values);
  });
}
