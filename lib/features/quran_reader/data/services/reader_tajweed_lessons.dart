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
    'https://download.understandquran.com/fileadmin/user_upload/ebooks/english/Learn_Tajweed.pdf';
const readerTajweedLessons = <ReaderTajweedLesson>[
  ReaderTajweedLesson(
      'articulation',
      'Articulation points',
      'Practise each letter’s articulation point with a teacher. Keep similar letters distinct.',
      'ع  ء  ح  ه',
      '$tajweedSource#page=6'),
  ReaderTajweedLesson(
      'ghunnah',
      'Ghunnah',
      'Noon or meem with shaddah has a nasal sound held for two counts.',
      'نّ  مّ',
      '$tajweedSource#page=16'),
  ReaderTajweedLesson(
      'madd',
      'Natural madd',
      'Natural madd lasts two counts. Other madd types have different rules.',
      'ا  و  ي',
      '$tajweedSource#page=16'),
  ReaderTajweedLesson(
      'stopping',
      'Stopping and restarting',
      'Learn stop signs and suitable restarting points with a teacher.',
      'م  لا  ج',
      tajweedSource),
];
