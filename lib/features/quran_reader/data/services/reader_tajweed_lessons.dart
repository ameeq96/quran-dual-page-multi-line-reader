/// Short study prompts based on the cited publisher's beginner textbook.
/// Letter patterns are practice symbols, not quotations of Quran verses.
class ReaderTajweedLesson {
  const ReaderTajweedLesson(
      this.id, this.title, this.summary, this.letters, this.source);
  final String id;
  final String title;
  final String summary;
  final String letters;
  final String source;
}

const tajweedSource =
    'https://www.dawateislami.net/bookslibrary/en/madani-qaida';
const readerTajweedLessons = <ReaderTajweedLesson>[
  ReaderTajweedLesson(
      'articulation',
      'Articulation points',
      'Practise each letter’s articulation point with a teacher. Keep similar letters distinct.',
      'ع  ء  ح  ه',
      tajweedSource),
  ReaderTajweedLesson(
      'ghunnah',
      'Ghunnah',
      'Noon or meem with shaddah has a nasal sound held for two counts.',
      'نّ  مّ',
      tajweedSource),
  ReaderTajweedLesson(
      'madd',
      'Natural madd',
      'Natural madd lasts two counts. Other madd types have different rules.',
      'ا  و  ي',
      tajweedSource),
  ReaderTajweedLesson(
      'stopping',
      'Stopping and restarting',
      'Learn stop signs and suitable restarting points with a teacher.',
      'م  لا  ج',
      tajweedSource),
];
