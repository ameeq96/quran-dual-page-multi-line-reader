import 'package:flutter_test/flutter_test.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_tajweed_lessons.dart';

void main() {
  test(
      'study guide has distinct sourced lessons and no bundled publisher pages',
      () {
    expect(readerTajweedLessons.map((lesson) => lesson.id).toSet().length, 4);
    for (final lesson in readerTajweedLessons) {
      expect(Uri.parse(lesson.source).host, 'download.understandquran.com');
      expect(Uri.parse(lesson.source).scheme, 'https');
      expect(lesson.summary, isNotEmpty);
      expect(lesson.letters, isNotEmpty);
    }
    expect(readerTajweedLessons.first.id, 'articulation');
    expect(readerTajweedLessons.last.id, 'stopping');
  });
}
