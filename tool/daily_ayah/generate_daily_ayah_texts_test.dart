// Regenerates lib/core/daily/daily_ayah_texts.dart from the bundled corpus.
// Lives outside test/ so CI does not run it. Run after changing
// DailyAyah.references:
//   flutter test tool/daily_ayah/generate_daily_ayah_texts_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_flutter_app/core/daily/daily_ayah.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_study_data_source.dart';

void main() {
  test('generate daily ayah texts', () {
    final words = parseQuranStudyMorphology(
      File(
        'assets/quran_pages/quranic-corpus-morphology-0.4.txt',
      ).readAsStringSync(),
    );
    final out = StringBuffer()
      ..writeln('// GENERATED FILE. Do not edit by hand.')
      ..writeln('//')
      ..writeln('// Arabic text of the ayahs listed in DailyAyah.references,')
      ..writeln('// taken unchanged from the bundled Quranic Arabic Corpus')
      ..writeln('// (Tanzil Uthmani text). Regenerate with:')
      ..writeln(
        '//   flutter test tool/daily_ayah/generate_daily_ayah_texts_test.dart',
      )
      ..writeln('// test/daily_ayah_test.dart fails if any entry differs from')
      ..writeln('// the bundled source.')
      ..writeln()
      ..writeln('const Map<String, String> dailyAyahArabic = <String, String>{');
    for (final reference in DailyAyah.references) {
      final verse = words[reference];
      if (verse == null) fail('Unknown reference $reference');
      final arabic = verse.map((word) => word.arabic).join(' ');
      expect(arabic.contains("'"), isFalse);
      expect(arabic.contains(r'$'), isFalse);
      expect(arabic.contains(r'\'), isFalse);
      out.writeln("  '$reference': '$arabic',");
    }
    out.writeln('};');
    File('lib/core/daily/daily_ayah_texts.dart')
        .writeAsStringSync(out.toString());
  });
}
