import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_flutter_app/app/reader_localization.dart';
import 'package:my_flutter_app/app/reader_messages.dart';

void main() {
  const english = ReaderMessages(ReaderLanguage.english);
  const urdu = ReaderMessages(ReaderLanguage.urdu);
  const roman = ReaderMessages(ReaderLanguage.romanUrdu);
  const arabic = ReaderMessages(ReaderLanguage.arabic);
  final latin = RegExp('[A-Za-z]');

  group('English output is unchanged', () {
    test('counts', () {
      expect(english.pages(8), '8 pages');
      expect(english.pages(1), '1 pages');
      expect(english.days(30), '30 days');
      expect(english.dayCount(1), '1 day');
      expect(english.dayCount(5), '5 days');
      expect(english.daysOfConsistency(1), '1 day of consistency');
      expect(english.daysOfConsistency(4), '4 days of consistency');
      expect(english.pagesOfTarget(2, 8), '2 of 8 pages');
      expect(english.outOfPagesSuffix(8), ' / 8 pages');
      expect(english.pagesLeft(7), '7 pages left');
      expect(
        english.targetCompleteWithExtra(3),
        'Target complete +3 extra pages',
      );
      expect(english.hifzPages(2), '2 hifz pages');
      expect(english.planPace(30, 19), '30 days: 19 pages/day');
      expect(english.dayPlanPace(30, 19), '30-day plan: 19 pages/day');
    });

    test('places', () {
      expect(english.page(12), 'Page 12');
      expect(english.pageOfTotal(12, 550), 'Page 12 / 550');
      expect(english.continueFromPage(12), 'Continue from page 12.');
      expect(
        english.continueFromSurahPage('Al-Baqarah', 12),
        'Continue from Al-Baqarah - Page 12.',
      );
      expect(english.labelWithPage('16 lines', 12), '16 lines - Page 12');
      expect(
        english.surahSearchSubtitle(arabicName: 'البقرة', page: 2),
        'البقرة | Page 2',
      );
      expect(
        english.juzSearchSubtitle(
          name: 'Alif Lam Meem',
          arabicName: 'الم',
          page: 2,
        ),
        'Alif Lam Meem | الم | Page 2',
      );
      expect(
        english.fullSurahStudy('Al-Baqarah'),
        'Surah Al-Baqarah • full Surah study',
      );
      expect(english.surahName(simple: 'Al-Baqarah', arabic: 'البقرة'),
          'Al-Baqarah');
    });

    test('editions and downloads', () {
      expect(
        english.readyOfflineWithMorePacks('16 lines', 3),
        '16 lines is ready offline. 3 more pack(s) can be downloaded.',
      );
      expect(
        english.downloadedEditionsStored(2),
        '2 downloaded edition(s) are stored on this device.',
      );
      expect(
        english.downloadingEdition('15 lines', 42),
        'Downloading 15 lines (42%)',
      );
      expect(
        english.alreadyDownloadingStartAnother('15 lines', '16 lines'),
        '15 lines is already downloading. '
        'Do you want to start downloading 16 lines too?',
      );
      expect(
        english.currentReaderPageInEdition(12, '16 lines'),
        'Current reader page 12 in 16 lines. Switch edition directly from any card below.',
      );
      expect(
        english.publisherReaderPage('Taj Company', 12),
        'Taj Company - Reader page 12',
      );
      expect(english.narrowWeekday(1, platform: 'M'), 'M');
      expect(
        english.editionReadyOffline('16 lines'),
        '16 lines is ready offline.',
      );
      expect(english.editionPackDeleted('16 lines'), '16 lines pack deleted.');
      expect(
        english.editionNowActive('16 lines'),
        '16 lines is now active in the reader.',
      );
      expect(english.useEdition('16 lines'), 'Use 16 lines');
    });
  });

  group('Urdu', () {
    test('uses whole sentences with singular and plural forms', () {
      expect(urdu.pages(1), '1 صفحہ');
      expect(urdu.pages(8), '8 صفحات');
      expect(urdu.dayCount(1), '1 دن');
      expect(urdu.daysOfConsistency(5), '5 دن کا تسلسل');
      expect(urdu.pagesOfTarget(2, 8), '8 میں سے 2 صفحات');
      expect(urdu.pagesOfTarget(1, 8), '8 میں سے 1 صفحہ');
      expect(urdu.pagesLeft(1), '1 صفحہ باقی ہے');
      expect(urdu.pagesLeft(7), '7 صفحات باقی ہیں');
      expect(urdu.hifzPages(1), 'حفظ کا 1 صفحہ');
      expect(urdu.hifzPages(2), 'حفظ کے 2 صفحات');
      expect(urdu.pageOfTotal(12, 550), 'صفحہ 12 / 550');
      expect(
        urdu.continueFromSurahPage('البقرة', 12),
        'سورۃ البقرة، صفحہ 12 سے جاری رکھیں۔',
      );
      expect(
        urdu.readyOfflineWithMorePacks('۱۶ سطری', 1),
        '۱۶ سطری آف لائن تیار ہے۔ مزید 1 پیک ڈاؤن لوڈ کیا جا سکتا ہے۔',
      );
      expect(
        urdu.readyOfflineWithMorePacks('۱۶ سطری', 3),
        '۱۶ سطری آف لائن تیار ہے۔ مزید 3 پیک ڈاؤن لوڈ کیے جا سکتے ہیں۔',
      );
    });

    test('prefers the Arabic surah name from the data', () {
      expect(urdu.surahName(simple: 'Al-Baqarah', arabic: 'البقرة'), 'البقرة');
      expect(urdu.surahName(simple: 'Al-Baqarah', arabic: ''), 'Al-Baqarah');
      expect(urdu.surahSearchSubtitle(arabicName: 'البقرة', page: 2), 'صفحہ 2');
      expect(
        urdu.juzSearchSubtitle(name: 'Alif Lam Meem', arabicName: 'الم', page: 2),
        'الم | صفحہ 2',
      );
    });

    test('has its own weekday initials', () {
      expect(urdu.narrowWeekday(DateTime.monday, platform: 'M'), 'پ');
      expect(urdu.narrowWeekday(DateTime.friday, platform: 'F'), 'ج');
      expect(urdu.narrowWeekday(DateTime.sunday, platform: 'S'), 'ا');
    });
  });

  group('Arabic', () {
    test('counted nouns follow the number', () {
      expect(arabic.pages(1), 'صفحة واحدة');
      expect(arabic.pages(2), 'صفحتان');
      expect(arabic.pages(8), '8 صفحات');
      expect(arabic.pages(11), '11 صفحة');
      expect(arabic.pages(104), '104 صفحات');
      expect(arabic.days(1), 'يوم واحد');
      expect(arabic.days(2), 'يومان');
      expect(arabic.days(7), '7 أيام');
      expect(arabic.days(30), '30 يومًا');
      expect(arabic.daysOfConsistency(1), 'يوم واحد من المواظبة');
      expect(arabic.pagesOfTarget(1, 8), '1 من 8 صفحات');
      expect(arabic.pagesOfTarget(1, 2), '1 من صفحتين');
      expect(arabic.pagesLeft(7), '7 صفحات متبقية');
      expect(
        arabic.continueFromSurahPage('البقرة', 12),
        'تابع من سورة البقرة، الصفحة 12.',
      );
    });

    test('keeps the platform weekday initials', () {
      expect(arabic.narrowWeekday(DateTime.monday, platform: 'ن'), 'ن');
    });
  });

  group('Roman Urdu', () {
    test('is Roman Urdu, not English', () {
      expect(roman.pages(1), '1 safha');
      expect(roman.pages(8), '8 safhay');
      expect(roman.daysOfConsistency(3), '3 din ka tasalsul');
      expect(roman.pagesOfTarget(2, 8), '8 mein se 2 safhay');
      expect(roman.pagesLeft(7), '7 safhay baqi hain');
      expect(roman.surahName(simple: 'Al-Baqarah', arabic: 'البقرة'),
          'Al-Baqarah');
    });
  });

  test('Urdu and Arabic sentences carry no Latin letters', () {
    for (final messages in [urdu, arabic]) {
      final samples = <String>[
        messages.pages(8),
        messages.days(30),
        messages.dayCount(1),
        messages.daysOfConsistency(1),
        messages.pagesOfTarget(2, 8),
        messages.outOfPagesSuffix(8),
        messages.pagesLeft(7),
        messages.targetCompleteWithExtra(3),
        messages.hifzPages(2),
        messages.planPace(30, 19),
        messages.dayPlanPace(30, 19),
        messages.page(12),
        messages.pageOfTotal(12, 550),
        messages.continueFromPage(12),
        messages.continueFromSurahPage('البقرة', 12),
        messages.labelWithPage('البقرة', 12),
        messages.fullSurahStudy('البقرة'),
        messages.readyOfflineWithMorePacks('۱۶ سطری', 3),
        messages.downloadedEditionsStored(2),
        messages.downloadingEdition('۱۶ سطری', 42),
        messages.alreadyDownloadingStartAnother('۱۵ سطری', '۱۶ سطری'),
        messages.currentReaderPageInEdition(12, '۱۶ سطری'),
        messages.publisherReaderPage('تاج کمپنی', 12),
        messages.editionReadyOffline('۱۶ سطری'),
        messages.editionPackDeleted('۱۶ سطری'),
        messages.editionNowActive('۱۶ سطری'),
        messages.useEdition('۱۶ سطری'),
      ];
      for (final sample in samples) {
        expect(latin.hasMatch(sample), isFalse, reason: sample);
      }
    }
  });

  group('translate', () {
    late ReaderLocalization localization;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      localization = ReaderLocalization();
      await localization.setLanguage(ReaderLanguage.urdu);
    });

    tearDown(() => localization.dispose());

    test('prefers the most specific sentence pattern', () {
      expect(localization.translate('2 hifz pages'), 'حفظ کے 2 صفحات');
      expect(
        localization.translate('Translation and tafsir - Page 12'),
        'ترجمہ اور تفسیر — صفحہ 12',
      );
      expect(localization.translate('8 pages'), '8 صفحات');
    });

    test('leaves other values inside a sentence exactly as given', () {
      // Callers translate labels first (see ReaderMessages); translate() does
      // not guess which fragments are labels.
      expect(localization.translate('Use 16 lines'), '16 lines استعمال کریں');
      expect(
        localization.translate('Use {0}', args: {'0': '۱۶ سطری'}),
        '۱۶ سطری استعمال کریں',
      );
    });

    test('shows registered Arabic surah names inside sentences only', () {
      ReaderLocalization.registerArabicNames({'Al-Baqarah': 'البقرة'});
      expect(
        localization.translate('Surah Al-Baqarah • full Surah study'),
        'سورۃ البقرة • مکمل سورۃ کا مطالعہ',
      );
      // A bare name may be the reader's own bookmark label: left as typed.
      expect(localization.translate('Al-Baqarah'), 'Al-Baqarah');
      expect(localization.properName('Al-Baqarah'), 'البقرة');
    });

    test('English keeps Latin surah names', () async {
      await localization.setLanguage(ReaderLanguage.english);
      ReaderLocalization.registerArabicNames({'Al-Baqarah': 'البقرة'});
      expect(
        localization.translate('Surah Al-Baqarah • full Surah study'),
        'Surah Al-Baqarah • full Surah study',
      );
      expect(localization.properName('Al-Baqarah'), 'Al-Baqarah');
    });
  });

  group('Home daily cards', () {
    const all = [english, urdu, roman, arabic];

    test('prayer countdown', () {
      expect(english.inDuration(80), 'in 1 h 20 min');
      expect(english.inDuration(120), 'in 2 h');
      expect(english.inDuration(45), 'in 45 min');
      expect(english.inDuration(0), 'in 1 min');
      expect(urdu.inDuration(80), '1 گھنٹہ 20 منٹ میں');
      expect(urdu.inDuration(125), '2 گھنٹے 5 منٹ میں');
      expect(urdu.inDuration(120), '2 گھنٹے میں');
      expect(urdu.inDuration(45), '45 منٹ میں');
      expect(roman.inDuration(80), '1 ghanta 20 minute mein');
      expect(roman.inDuration(180), '3 ghantay mein');
      expect(roman.inDuration(45), '45 minute mein');
      expect(arabic.inDuration(80), 'بعد ساعة و20 دقيقة');
      expect(arabic.inDuration(120), 'بعد ساعتين');
      expect(arabic.inDuration(185), 'بعد 3 ساعات و5 دقائق');
      expect(arabic.inDuration(2), 'بعد دقيقتين');
      expect(arabic.inDuration(1), 'بعد دقيقة واحدة');
      expect(arabic.inDuration(45), 'بعد 45 دقيقة');
    });

    test('Hijri date and month names', () {
      expect(
        english.hijriDate(day: 11, month: 6, year: 1448),
        '11 Jumada al-Thani 1448 AH',
      );
      expect(
        urdu.hijriDate(day: 11, month: 6, year: 1448),
        '11 جمادی الثانیہ 1448ھ',
      );
      expect(
        roman.hijriDate(day: 1, month: 9, year: 1448),
        '1 Ramadan 1448 Hijri',
      );
      expect(
        arabic.hijriDate(day: 11, month: 6, year: 1448),
        '11 جمادى الآخرة 1448 هـ',
      );
      for (final messages in all) {
        final names = [for (var m = 1; m <= 12; m++) messages.hijriMonth(m)];
        expect(names.toSet().length, 12);
        expect(names.every((name) => name.trim().isNotEmpty), isTrue);
      }
      expect(english.hijriMonth(9), 'Ramadan');
      expect(urdu.hijriMonth(9), 'رمضان');
      expect(arabic.hijriMonth(12), 'ذو الحجة');
    });

    test('Ramadan pill', () {
      expect(english.daysToRamadan(1), '1 day to Ramadan');
      expect(english.daysToRamadan(19), '19 days to Ramadan');
      expect(urdu.daysToRamadan(19), 'رمضان میں 19 دن باقی');
      expect(roman.daysToRamadan(19), 'Ramadan mein 19 din baqi');
      expect(arabic.daysToRamadan(1), 'بقي على رمضان يوم واحد');
      expect(arabic.daysToRamadan(2), 'بقي على رمضان يومان');
      expect(arabic.daysToRamadan(5), 'بقي على رمضان 5 أيام');
      expect(arabic.daysToRamadan(19), 'بقي على رمضان 19 يومًا');
      expect(english.ramadanDay(5), 'Ramadan day 5');
      expect(urdu.ramadanDay(5), '5 رمضان المبارک');
      expect(roman.ramadanDay(5), '5 Ramadan-ul-Mubarak');
      expect(arabic.ramadanDay(5), 'اليوم 5 من رمضان');
    });

    test('ayah reference', () {
      expect(english.surahAyah('Al-Baqarah', 153), 'Surah Al-Baqarah · Ayah 153');
      expect(urdu.surahAyah('البقرة', 153), 'سورۃ البقرة · آیت 153');
      expect(roman.surahAyah('Al-Baqarah', 153), 'Surah Al-Baqarah · Ayat 153');
      expect(arabic.surahAyah('البقرة', 153), 'سورة البقرة · الآية 153');
    });

    test('Khatam estimate', () {
      expect(
        english.finishAtThisPace(42),
        'At this pace you will finish in about 42 days',
      );
      expect(
        english.finishAtThisPace(1),
        'At this pace you will finish in about 1 day',
      );
      expect(
        urdu.finishAtThisPace(42),
        'اس رفتار سے آپ تقریباً 42 دن میں ختم مکمل کر لیں گے',
      );
      expect(
        roman.finishAtThisPace(42),
        'Is raftaar se aap taqreeban 42 din mein khatam mukammal kar lenge',
      );
      expect(
        arabic.finishAtThisPace(42),
        'بهذه الوتيرة ستُتم الختمة خلال 42 يومًا تقريبًا',
      );
      expect(
        arabic.finishAtThisPace(2),
        'بهذه الوتيرة ستُتم الختمة خلال يومين تقريبًا',
      );
      expect(
        english.finishAtDailyTarget(8, 46),
        'At 8 pages a day you would finish in about 46 days',
      );
      expect(
        english.finishAtDailyTarget(1, 1),
        'At 1 page a day you would finish in about 1 day',
      );
      expect(
        urdu.finishAtDailyTarget(8, 46),
        'روزانہ 8 صفحات پڑھیں تو تقریباً 46 دن میں ختم مکمل ہو جائے گا',
      );
      expect(
        roman.finishAtDailyTarget(8, 46),
        'Rozana 8 safhay parhein to taqreeban 46 din mein khatam mukammal ho jaye ga',
      );
      expect(
        arabic.finishAtDailyTarget(8, 46),
        'بقراءة 8 صفحات يوميًا ستُتم الختمة خلال 46 يومًا تقريبًا',
      );
      expect(
        arabic.finishAtDailyTarget(2, 46),
        'بقراءة صفحتين يوميًا ستُتم الختمة خلال 46 يومًا تقريبًا',
      );
    });

    test('every label exists in all four languages', () {
      List<String> labels(ReaderMessages m) => [
        m.nextPrayer, m.prayerTimes, m.tomorrow, m.prayerLocationInviteBody,
        m.setLocation, m.openPrayerSettings, m.hijriCalculatedTag,
        m.hijriCalculatedNote, m.ayahOfTheDay, m.readInMushaf, m.share,
        m.shareAsImage, m.shareImageFailed, m.khatamProgress,
        m.openReadingPlans, m.ratingTitle, m.ratingBody, m.rateOnGooglePlay,
        m.notNow,
      ];
      final en = labels(english);
      for (final messages in [urdu, roman, arabic]) {
        final translated = labels(messages);
        for (var i = 0; i < en.length; i++) {
          expect(translated[i].trim(), isNotEmpty);
          expect(translated[i], isNot(en[i]), reason: en[i]);
        }
      }
      // Urdu and Arabic labels are in Arabic script (brand names aside).
      for (final messages in [urdu, arabic]) {
        for (final label in labels(messages)) {
          expect(
            latin.hasMatch(label.replaceAll('Google Play', '')),
            isFalse,
            reason: label,
          );
        }
      }
      expect(english.ratingTitle, 'Enjoying the app?');
      expect(english.rateOnGooglePlay, 'Rate on Google Play');
      expect(english.notNow, 'Not now');
    });
  });
}
