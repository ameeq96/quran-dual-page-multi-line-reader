// Renders sample ayah share images so their design can be checked by eye.
// Lives outside test/ so CI does not run it. Run with:
//   flutter test tool/home_snapshots/ayah_share_card_test.dart
// PNGs are written to build/home_snapshots/share/.
//
// The test environment has no platform Arabic font, so Quranic text (which
// deliberately uses the platform face) draws as boxes here; layout, colours
// and the Latin / Urdu text are what this harness shows.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_flutter_app/app/app_theme.dart';
import 'package:my_flutter_app/core/daily/daily_ayah.dart';
import 'package:my_flutter_app/core/services/ayah_share_card.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_study_data_source.dart';

Future<void> _loadFont(String family, String path) async {
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.view(File(path).readAsBytesSync().buffer)));
  await loader.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('ayah share cards', (tester) async {
    await _loadFont('Outfit', 'assets/fonts/Outfit.ttf');
    await _loadFont('WorkSans', 'assets/fonts/WorkSans.ttf');
    await _loadFont('NotoNastaliqUrdu', 'assets/fonts/NotoNastaliqUrdu.ttf');
    await _loadFont('NotoNaskhArabic', 'assets/fonts/NotoNaskhArabic.ttf');
    final words = parseQuranStudyMorphology(
      File(
        'assets/quran_pages/quranic-corpus-morphology-0.4.txt',
      ).readAsStringSync(),
    );
    final insights =
        jsonDecode(
              File(
                'assets/quran_pages/quran_page_insights.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final verses = <String, Map<String, dynamic>>{
      for (final page in insights['pages'] as List)
        for (final verse in (page as Map)['verses'] as List)
          (verse as Map)['verseKey'] as String: Map<String, dynamic>.from(verse),
    };
    String arabic(String key) => words[key]!.map((w) => w.arabic).join(' ');

    final samples = <String, AyahShareContent>{
      'short_en': AyahShareContent(
        arabic: arabic('94:6'),
        reference: 'Surah Ash-Sharh · Ayah 6  (94:6)',
        translation: verses['94:6']!['translationEn'] as String,
        sourceNote:
            'Arabic text: Tanzil.info (Uthmani) · Translation: Quran.com resource 84',
      ),
      'medium_ur': AyahShareContent(
        arabic: arabic('2:153'),
        reference: 'سورۃ البقرة · آیت 153  (2:153)',
        referenceRtl: true,
        referenceFontFamily: AppTheme.urduFontFamily,
        translation: withoutFootnoteMarkers(
          verses['2:153']!['translationUr'] as String,
        ),
        translationRtl: true,
        translationFontFamily: AppTheme.urduFontFamily,
        sourceNote:
            'Arabic text: Tanzil.info (Uthmani) · Translation: Quran.com resource 97',
      ),
      'arabic_only': AyahShareContent(
        arabic: arabic('2:255'),
        reference: 'سورة البقرة · الآية 255  (2:255)',
        referenceRtl: true,
        referenceFontFamily: AppTheme.arabicFontFamily,
        sourceNote: 'Arabic text: Tanzil.info (Uthmani)',
      ),
      'longest_en': AyahShareContent(
        arabic: arabic('2:282'),
        reference: 'Surah Al-Baqarah · Ayah 282  (2:282)',
        translation: verses['2:282']!['translationEn'] as String,
        sourceNote:
            'Arabic text: Tanzil.info (Uthmani) · Translation: Quran.com resource 84',
      ),
    };
    for (final entry in samples.entries) {
      expect(AyahShareCard.layout(entry.value).fits, isTrue);
      await tester.runAsync(() async {
        final image = await AyahShareCard.render(entry.value);
        final file = File('build/home_snapshots/share/${entry.key}.png');
        file.parent.createSync(recursive: true);
        file.writeAsBytesSync(image.png);
      });
    }
  });
}
