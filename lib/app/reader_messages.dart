import 'package:flutter/widgets.dart';

import 'reader_localization.dart';

/// Whole sentences that carry values (counts, page numbers, names).
///
/// Gluing translated fragments around a value produces mixed-language text
/// ("2 of 8 صفحات"), so every message here is written out in full for each
/// interface language with its own word order and plural form. English
/// output is exactly what the screens produced before these helpers existed.
/// Digits stay Western in every language, matching the rest of the app's
/// dynamic numbers.
@immutable
class ReaderMessages {
  const ReaderMessages(this.language);

  factory ReaderMessages.of(BuildContext context) =>
      ReaderMessages(ReaderLocalizationScope.of(context).language);

  final ReaderLanguage language;

  T _pick<T>({
    required T english,
    required T urdu,
    required T romanUrdu,
    required T arabic,
  }) => switch (language) {
    ReaderLanguage.english => english,
    ReaderLanguage.urdu => urdu,
    ReaderLanguage.romanUrdu => romanUrdu,
    ReaderLanguage.arabic => arabic,
  };

  /// Arabic counted noun: 1 and 2 use the singular and dual without a
  /// numeral, 3-10 the plural, 11 and above the singular.
  static String _arabicCount(
    int count, {
    required String one,
    required String two,
    required String few,
    required String many,
  }) {
    if (count == 1) return one;
    if (count == 2) return two;
    final tail = count % 100;
    if (count >= 3 && (tail >= 3 && tail <= 10)) return '$count $few';
    return '$count $many';
  }

  String _arabicPages(int count, {bool genitive = false}) => _arabicCount(
    count,
    one: 'صفحة واحدة',
    two: genitive ? 'صفحتين' : 'صفحتان',
    few: 'صفحات',
    many: 'صفحة',
  );

  String _arabicDays(int count, {bool genitive = false}) => _arabicCount(
    count,
    one: 'يوم واحد',
    two: genitive ? 'يومين' : 'يومان',
    few: 'أيام',
    many: 'يومًا',
  );

  // ---------------------------------------------------------------------
  // Names
  // ---------------------------------------------------------------------

  /// A surah name for the current interface: the Arabic name from the Quran
  /// data in Urdu and Arabic, the Latin name otherwise.
  String surahName({required String simple, String? arabic}) {
    final arabicName = arabic?.trim() ?? '';
    return _pick(
      english: simple,
      urdu: arabicName.isEmpty ? simple : arabicName,
      romanUrdu: simple,
      arabic: arabicName.isEmpty ? simple : arabicName,
    );
  }

  // ---------------------------------------------------------------------
  // Counts
  // ---------------------------------------------------------------------

  /// "8 pages".
  String pages(int count) => _pick(
    english: '$count pages',
    urdu: count == 1 ? '1 صفحہ' : '$count صفحات',
    romanUrdu: count == 1 ? '1 safha' : '$count safhay',
    arabic: _arabicPages(count),
  );

  /// "30 days".
  String days(int count) => _pick(
    english: '$count days',
    urdu: '$count دن',
    romanUrdu: '$count din',
    arabic: _arabicDays(count),
  );

  /// "1 day" / "5 days".
  String dayCount(int count) => _pick(
    english: '$count ${count == 1 ? 'day' : 'days'}',
    urdu: '$count دن',
    romanUrdu: '$count din',
    arabic: _arabicDays(count),
  );

  /// "1 day of consistency" / "5 days of consistency".
  String daysOfConsistency(int count) => _pick(
    english: '$count ${count == 1 ? 'day' : 'days'} of consistency',
    urdu: '$count دن کا تسلسل',
    romanUrdu: '$count din ka tasalsul',
    arabic: '${_arabicDays(count)} من المواظبة',
  );

  /// "2 of 8 pages".
  String pagesOfTarget(int done, int target) => _pick(
    english: '$done of $target pages',
    urdu: done == 1 ? '$target میں سے 1 صفحہ' : '$target میں سے $done صفحات',
    romanUrdu: done == 1
        ? '$target mein se 1 safha'
        : '$target mein se $done safhay',
    arabic: '$done من ${_arabicPages(target, genitive: true)}',
  );

  /// The " / 8 pages" tail that follows a large completed-pages figure.
  String outOfPagesSuffix(int target) => _pick(
    english: ' / $target pages',
    urdu: target == 1 ? ' / 1 صفحہ' : ' / $target صفحات',
    romanUrdu: target == 1 ? ' / 1 safha' : ' / $target safhay',
    arabic: ' / ${_arabicPages(target)}',
  );

  /// "7 pages left".
  String pagesLeft(int count) => _pick(
    english: '$count pages left',
    urdu: count == 1 ? '1 صفحہ باقی ہے' : '$count صفحات باقی ہیں',
    romanUrdu: count == 1 ? '1 safha baqi hai' : '$count safhay baqi hain',
    arabic: _arabicCount(
      count,
      one: 'بقيت صفحة واحدة',
      two: 'بقيت صفحتان',
      few: 'صفحات متبقية',
      many: 'صفحة متبقية',
    ),
  );

  /// "Target complete +3 extra pages".
  String targetCompleteWithExtra(int extraPages) => _pick(
    english: 'Target complete +$extraPages extra pages',
    urdu: extraPages == 1
        ? 'ہدف مکمل، 1 صفحہ مزید پڑھا'
        : 'ہدف مکمل، $extraPages صفحات مزید پڑھے',
    romanUrdu: extraPages == 1
        ? 'Hadaf mukammal, 1 safha mazeed parha'
        : 'Hadaf mukammal, $extraPages safhay mazeed parhay',
    arabic: 'اكتمل الهدف، وزيادة ${_arabicPages(extraPages)}',
  );

  /// "2 hifz pages".
  String hifzPages(int count) => _pick(
    english: '$count hifz pages',
    urdu: count == 1 ? 'حفظ کا 1 صفحہ' : 'حفظ کے $count صفحات',
    romanUrdu: count == 1 ? 'Hifz ka 1 safha' : 'Hifz ke $count safhay',
    arabic: 'صفحات الحفظ: $count',
  );

  /// "30 days: 19 pages/day".
  String planPace(int planDays, int pagesPerDay) => _pick(
    english: '$planDays days: $pagesPerDay pages/day',
    urdu: '$planDays دن: روزانہ ${pages(pagesPerDay)}',
    romanUrdu: '$planDays din: rozana ${pages(pagesPerDay)}',
    arabic: '${_arabicDays(planDays)}: ${_arabicPages(pagesPerDay)} يوميًا',
  );

  /// "30-day plan: 19 pages/day".
  String dayPlanPace(int planDays, int pagesPerDay) => _pick(
    english: '$planDays-day plan: $pagesPerDay pages/day',
    urdu: '$planDays دن کا منصوبہ: روزانہ ${pages(pagesPerDay)}',
    romanUrdu: '$planDays din ka mansooba: rozana ${pages(pagesPerDay)}',
    arabic:
        'خطة لمدة ${_arabicDays(planDays)}: ${_arabicPages(pagesPerDay)} يوميًا',
  );

  // ---------------------------------------------------------------------
  // Places in the Mushaf
  // ---------------------------------------------------------------------

  /// "Page 12".
  String page(int number) => _pick(
    english: 'Page $number',
    urdu: 'صفحہ $number',
    romanUrdu: 'Safha $number',
    arabic: 'الصفحة $number',
  );

  /// "Page 12 / 550".
  String pageOfTotal(int number, int total) => _pick(
    english: 'Page $number / $total',
    urdu: 'صفحہ $number / $total',
    romanUrdu: 'Safha $number / $total',
    arabic: 'الصفحة $number / $total',
  );

  /// "Continue from page 12."
  String continueFromPage(int number) => _pick(
    english: 'Continue from page $number.',
    urdu: 'صفحہ $number سے جاری رکھیں۔',
    romanUrdu: 'Safha $number se jari rakhain.',
    arabic: 'تابع من الصفحة $number.',
  );

  /// "Continue from Al-Baqarah - Page 12." [surah] is already the name for
  /// the current interface (see [surahName]).
  String continueFromSurahPage(String surah, int number) => _pick(
    english: 'Continue from $surah - Page $number.',
    urdu: 'سورۃ $surah، صفحہ $number سے جاری رکھیں۔',
    romanUrdu: 'Surah $surah, safha $number se jari rakhain.',
    arabic: 'تابع من سورة $surah، الصفحة $number.',
  );

  /// "Al-Baqarah - Page 12" style label: any localized [label] plus a page.
  String labelWithPage(String label, int number) => _pick(
    english: '$label - Page $number',
    urdu: '$label — صفحہ $number',
    romanUrdu: '$label — safha $number',
    arabic: '$label - الصفحة $number',
  );

  /// Search subtitle under a surah: "البقرة | Page 2" in English, the page
  /// alone where the Arabic name is already the row title.
  String surahSearchSubtitle({required String arabicName, required int page}) =>
      _pick(
        english: '$arabicName | Page $page',
        urdu: 'صفحہ $page',
        romanUrdu: '$arabicName | safha $page',
        arabic: 'الصفحة $page',
      );

  /// Search subtitle under a sipara: "Alif Lam Meem | الم | Page 2".
  String juzSearchSubtitle({
    required String name,
    required String arabicName,
    required int page,
  }) {
    final arabicScript = arabicName.trim().isEmpty ? name : arabicName;
    return _pick(
      english: '$name | $arabicName | Page $page',
      urdu: '$arabicScript | صفحہ $page',
      romanUrdu: '$name | $arabicName | safha $page',
      arabic: '$arabicScript | الصفحة $page',
    );
  }

  /// "Surah Al-Baqarah • full Surah study".
  String fullSurahStudy(String surah) => _pick(
    english: 'Surah $surah • full Surah study',
    urdu: 'سورۃ $surah • مکمل سورۃ کا مطالعہ',
    romanUrdu: 'Surah $surah • mukammal Surah ka mutala',
    arabic: 'سورة $surah • دراسة السورة كاملة',
  );

  // ---------------------------------------------------------------------
  // Editions and downloads. Edition labels are passed already localized.
  // ---------------------------------------------------------------------

  /// "16 lines is ready offline. 3 more pack(s) can be downloaded."
  String readyOfflineWithMorePacks(String edition, int morePacks) => _pick(
    english:
        '$edition is ready offline. $morePacks more pack(s) can be downloaded.',
    urdu: morePacks == 1
        ? '$edition آف لائن تیار ہے۔ مزید 1 پیک ڈاؤن لوڈ کیا جا سکتا ہے۔'
        : '$edition آف لائن تیار ہے۔ مزید $morePacks پیک ڈاؤن لوڈ کیے جا سکتے ہیں۔',
    romanUrdu: morePacks == 1
        ? '$edition offline tayyar hai. Mazeed 1 pack download kiya ja sakta hai.'
        : '$edition offline tayyar hai. Mazeed $morePacks pack download kiye ja saktay hain.',
    arabic:
        'أصبحت $edition جاهزة للاستخدام دون اتصال. عدد الحزم الإضافية المتاحة للتنزيل: $morePacks.',
  );

  /// "16 lines is ready offline."
  String editionReadyOffline(String edition) => _pick(
    english: '$edition is ready offline.',
    urdu: '$edition آف لائن تیار ہے۔',
    romanUrdu: '$edition offline tayyar hai.',
    arabic: 'أصبحت $edition جاهزة للاستخدام دون اتصال.',
  );

  /// "16 lines pack deleted."
  String editionPackDeleted(String edition) => _pick(
    english: '$edition pack deleted.',
    urdu: '$edition کا پیک ہٹا دیا گیا۔',
    romanUrdu: '$edition ka pack hata diya gaya.',
    arabic: 'تم حذف حزمة $edition.',
  );

  /// "16 lines is now active in the reader."
  String editionNowActive(String edition) => _pick(
    english: '$edition is now active in the reader.',
    urdu: 'ریڈر میں اب $edition فعال ہے۔',
    romanUrdu: 'Reader mein ab $edition faal hai.',
    arabic: 'تم تفعيل $edition في القارئ.',
  );

  /// "Use 16 lines".
  String useEdition(String edition) => _pick(
    english: 'Use $edition',
    urdu: '$edition استعمال کریں',
    romanUrdu: '$edition istemal karein',
    arabic: 'استخدام $edition',
  );

  /// "2 downloaded edition(s) are stored on this device."
  String downloadedEditionsStored(int count) => _pick(
    english: '$count downloaded edition(s) are stored on this device.',
    urdu: count == 1
        ? 'اس ڈیوائس پر 1 ڈاؤن لوڈ شدہ نسخہ محفوظ ہے۔'
        : 'اس ڈیوائس پر $count ڈاؤن لوڈ شدہ نسخے محفوظ ہیں۔',
    romanUrdu: count == 1
        ? 'Is device par 1 download shuda nuskha mehfooz hai.'
        : 'Is device par $count download shuda nuskhay mehfooz hain.',
    arabic: 'عدد الطبعات المنزلة المحفوظة على هذا الجهاز: $count.',
  );

  /// "Downloading 16 lines (42%)".
  String downloadingEdition(String edition, int percent) => _pick(
    english: 'Downloading $edition ($percent%)',
    urdu: '$edition ڈاؤن لوڈ ہو رہا ہے ($percent٪)',
    romanUrdu: '$edition download ho raha hai ($percent%)',
    arabic: 'جار تنزيل $edition ($percent%)',
  );

  /// "15 lines is already downloading. Do you want to start downloading
  /// 16 lines too?"
  String alreadyDownloadingStartAnother(String active, String next) => _pick(
    english:
        '$active is already downloading. '
        'Do you want to start downloading $next too?',
    urdu:
        '$active پہلے ہی ڈاؤن لوڈ ہو رہا ہے۔ '
        'کیا آپ $next بھی ڈاؤن لوڈ کرنا چاہتے ہیں؟',
    romanUrdu:
        '$active pehle hi download ho raha hai. '
        'Kya aap $next bhi download karna chahtay hain?',
    arabic: 'تنزيل $active جار بالفعل. هل تريد بدء تنزيل $next أيضا؟',
  );

  /// "Current reader page 12 in 16 lines. Switch edition directly from any
  /// card below."
  String currentReaderPageInEdition(int number, String edition) => _pick(
    english:
        'Current reader page $number in $edition. Switch edition directly from any card below.',
    urdu:
        'ریڈر کا موجودہ صفحہ $number، نسخہ: $edition۔ نیچے کسی بھی کارڈ سے نسخہ بدلیں۔',
    romanUrdu:
        'Reader ka maujooda safha $number, nuskha: $edition. Neechay kisi bhi card se nuskha badlain.',
    arabic:
        'صفحة القارئ الحالية $number في $edition. بدّل النسخة مباشرة من أي بطاقة أدناه.',
  );

  /// "Taj Company - Reader page 12".
  String publisherReaderPage(String publisher, int number) => _pick(
    english: '$publisher - Reader page $number',
    urdu: '$publisher — ریڈر کا صفحہ $number',
    romanUrdu: '$publisher — reader ka safha $number',
    arabic: '$publisher - صفحة القارئ $number',
  );

  // ---------------------------------------------------------------------
  // Calendar
  // ---------------------------------------------------------------------

  /// One-letter weekday for compact calendars (`DateTime.weekday`, Monday is
  /// 1). Urdu gets its own letters because the platform data for Urdu ships
  /// Latin initials; other languages use [platform].
  String narrowWeekday(int weekday, {required String platform}) {
    if (language != ReaderLanguage.urdu) return platform;
    // پیر، منگل، بدھ، جمعرات، جمعہ، ہفتہ، اتوار
    const letters = ['پ', 'م', 'ب', 'ج', 'ج', 'ہ', 'ا'];
    return letters[(weekday - 1) % 7];
  }

  // ---------------------------------------------------------------------
  // Home: next prayer
  // ---------------------------------------------------------------------

  String get nextPrayer => _pick(
    english: 'Next prayer',
    urdu: 'اگلی نماز',
    romanUrdu: 'Agli namaz',
    arabic: 'الصلاة القادمة',
  );

  String get prayerTimes => _pick(
    english: 'Prayer times',
    urdu: 'اوقاتِ نماز',
    romanUrdu: 'Namaz ke auqaat',
    arabic: 'مواقيت الصلاة',
  );

  String get tomorrow => _pick(
    english: 'Tomorrow',
    urdu: 'کل',
    romanUrdu: 'Kal',
    arabic: 'غدًا',
  );

  /// Countdown to a prayer: "in 1 h 20 min", "in 2 h", "in 45 min".
  /// [totalMinutes] is at least 1.
  String inDuration(int totalMinutes) {
    final minutes = totalMinutes < 1 ? 1 : totalMinutes;
    final h = minutes ~/ 60;
    final m = minutes % 60;
    final arabicHours = _arabicCount(
      h,
      one: 'ساعة',
      two: 'ساعتين',
      few: 'ساعات',
      many: 'ساعة',
    );
    final arabicMinutes = _arabicCount(
      m,
      one: 'دقيقة واحدة',
      two: 'دقيقتين',
      few: 'دقائق',
      many: 'دقيقة',
    );
    final urduHours = h == 1 ? '1 گھنٹہ' : '$h گھنٹے';
    final romanHours = h == 1 ? '1 ghanta' : '$h ghantay';
    if (h == 0) {
      return _pick(
        english: 'in $m min',
        urdu: '$m منٹ میں',
        romanUrdu: '$m minute mein',
        arabic: 'بعد $arabicMinutes',
      );
    }
    if (m == 0) {
      return _pick(
        english: 'in $h h',
        urdu: '$urduHours میں',
        romanUrdu: '$romanHours mein',
        arabic: 'بعد $arabicHours',
      );
    }
    return _pick(
      english: 'in $h h $m min',
      urdu: '$urduHours $m منٹ میں',
      romanUrdu: '$romanHours $m minute mein',
      arabic: 'بعد $arabicHours و$arabicMinutes',
    );
  }

  String get prayerLocationInviteBody => _pick(
    english: 'Set your location to see today’s prayer times here.',
    urdu: 'آج کے اوقاتِ نماز یہاں دیکھنے کے لیے اپنا مقام منتخب کریں۔',
    romanUrdu:
        'Aaj ke namaz ke auqaat yahan dekhne ke liye apna maqam muntakhib karein.',
    arabic: 'حدّد موقعك لتظهر مواقيت الصلاة اليوم هنا.',
  );

  String get setLocation => _pick(
    english: 'Set location',
    urdu: 'مقام منتخب کریں',
    romanUrdu: 'Maqam muntakhib karein',
    arabic: 'تحديد الموقع',
  );

  String get openPrayerSettings => _pick(
    english: 'Open prayer settings',
    urdu: 'نماز کی ترتیبات کھولیں',
    romanUrdu: 'Namaz ki settings kholein',
    arabic: 'فتح إعدادات الصلاة',
  );

  // ---------------------------------------------------------------------
  // Home: Hijri date and Ramadan
  // ---------------------------------------------------------------------

  /// Name of a Hijri month, 1 (Muharram) to 12 (Dhu al-Hijjah).
  String hijriMonth(int month) {
    final index = (month - 1).clamp(0, 11);
    return _pick(
      english: const [
        'Muharram', 'Safar', 'Rabi al-Awwal', 'Rabi al-Thani',
        'Jumada al-Awwal', 'Jumada al-Thani', 'Rajab', 'Shaban',
        'Ramadan', 'Shawwal', 'Dhu al-Qadah', 'Dhu al-Hijjah',
      ],
      urdu: const [
        'محرم', 'صفر', 'ربیع الاول', 'ربیع الثانی',
        'جمادی الاولیٰ', 'جمادی الثانیہ', 'رجب', 'شعبان',
        'رمضان', 'شوال', 'ذوالقعدہ', 'ذوالحجہ',
      ],
      romanUrdu: const [
        'Muharram', 'Safar', 'Rabi-ul-Awwal', 'Rabi-us-Sani',
        'Jamadi-ul-Awwal', 'Jamadi-us-Sani', 'Rajab', 'Shaban',
        'Ramadan', 'Shawwal', 'Zul-Qadah', 'Zul-Hijjah',
      ],
      arabic: const [
        'محرم', 'صفر', 'ربيع الأول', 'ربيع الآخر',
        'جمادى الأولى', 'جمادى الآخرة', 'رجب', 'شعبان',
        'رمضان', 'شوال', 'ذو القعدة', 'ذو الحجة',
      ],
    )[index];
  }

  /// "11 Jumada al-Thani 1448 AH".
  String hijriDate({required int day, required int month, required int year}) {
    final name = hijriMonth(month);
    return _pick(
      english: '$day $name $year AH',
      urdu: '$day $name $yearھ',
      romanUrdu: '$day $name $year Hijri',
      arabic: '$day $name $year هـ',
    );
  }

  /// Short tag beside the Hijri date.
  String get hijriCalculatedTag => _pick(
    english: 'Calculated',
    urdu: 'تخمینی',
    romanUrdu: 'Takhmeeni',
    arabic: 'تقريبي',
  );

  /// The explanation behind [hijriCalculatedTag].
  String get hijriCalculatedNote => _pick(
    english:
        'This date is calculated. The moon sighting where you live may '
        'differ by a day.',
    urdu:
        'یہ تاریخ حساب سے نکالی گئی ہے۔ آپ کے علاقے میں رویتِ ہلال کے '
        'مطابق ایک دن کا فرق ہو سکتا ہے۔',
    romanUrdu:
        'Yeh tareekh hisaab se nikali gayi hai. Aap ke ilaqay mein chand ki '
        'ruyat ke mutabiq aik din ka farq ho sakta hai.',
    arabic:
        'هذا التاريخ محسوب تقريبيًّا، وقد يختلف يومًا واحدًا بحسب رؤية '
        'الهلال في بلدك.',
  );

  /// "12 days to Ramadan" / "1 day to Ramadan".
  String daysToRamadan(int count) => _pick(
    english: '$count ${count == 1 ? 'day' : 'days'} to Ramadan',
    urdu: 'رمضان میں $count دن باقی',
    romanUrdu: 'Ramadan mein $count din baqi',
    arabic: 'بقي على رمضان ${_arabicDays(count)}',
  );

  /// "Ramadan day 5".
  String ramadanDay(int day) => _pick(
    english: 'Ramadan day $day',
    urdu: '$day رمضان المبارک',
    romanUrdu: '$day Ramadan-ul-Mubarak',
    arabic: 'اليوم $day من رمضان',
  );

  // ---------------------------------------------------------------------
  // Home: Ayah of the day and sharing
  // ---------------------------------------------------------------------

  String get ayahOfTheDay => _pick(
    english: 'Ayah of the day',
    urdu: 'آج کی آیت',
    romanUrdu: 'Aaj ki ayat',
    arabic: 'آية اليوم',
  );

  /// "Surah Al-Baqarah · Ayah 153". [surah] is already the name for the
  /// current interface (see [surahName]).
  String surahAyah(String surah, int ayah) => _pick(
    english: 'Surah $surah · Ayah $ayah',
    urdu: 'سورۃ $surah · آیت $ayah',
    romanUrdu: 'Surah $surah · Ayat $ayah',
    arabic: 'سورة $surah · الآية $ayah',
  );

  String get readInMushaf => _pick(
    english: 'Read in Mushaf',
    urdu: 'مصحف میں پڑھیں',
    romanUrdu: 'Mushaf mein parhein',
    arabic: 'اقرأ في المصحف',
  );

  String get share => _pick(
    english: 'Share',
    urdu: 'شیئر کریں',
    romanUrdu: 'Share karein',
    arabic: 'مشاركة',
  );

  String get shareAsImage => _pick(
    english: 'Share as image',
    urdu: 'تصویر کی صورت میں شیئر کریں',
    romanUrdu: 'Tasveer ki soorat mein share karein',
    arabic: 'مشاركة كصورة',
  );

  String get shareImageFailed => _pick(
    english: 'The image could not be created. Please try again.',
    urdu: 'تصویر تیار نہیں ہو سکی۔ دوبارہ کوشش کریں۔',
    romanUrdu: 'Tasveer tayyar nahin ho saki. Dobara koshish karein.',
    arabic: 'تعذّر إنشاء الصورة. حاول مجددًا.',
  );

  // ---------------------------------------------------------------------
  // Home: Khatam progress
  // ---------------------------------------------------------------------

  String get khatamProgress => _pick(
    english: 'Khatam progress',
    urdu: 'ختمِ قرآن کی پیش رفت',
    romanUrdu: 'Khatam-e-Quran ki pesh raft',
    arabic: 'التقدم في الختمة',
  );

  /// "At this pace you will finish in about 42 days".
  String finishAtThisPace(int days) => _pick(
    english:
        'At this pace you will finish in about '
        '$days ${days == 1 ? 'day' : 'days'}',
    urdu: 'اس رفتار سے آپ تقریباً $days دن میں ختم مکمل کر لیں گے',
    romanUrdu:
        'Is raftaar se aap taqreeban $days din mein khatam mukammal kar lenge',
    arabic:
        'بهذه الوتيرة ستُتم الختمة خلال '
        '${_arabicDays(days, genitive: true)} تقريبًا',
  );

  /// "At 8 pages a day you would finish in about 69 days".
  String finishAtDailyTarget(int pagesPerDay, int days) => _pick(
    english:
        'At $pagesPerDay ${pagesPerDay == 1 ? 'page' : 'pages'} a day you '
        'would finish in about $days ${days == 1 ? 'day' : 'days'}',
    urdu:
        'روزانہ ${pages(pagesPerDay)} پڑھیں تو تقریباً $days دن میں ختم '
        'مکمل ہو جائے گا',
    romanUrdu:
        'Rozana ${pages(pagesPerDay)} parhein to taqreeban $days din mein '
        'khatam mukammal ho jaye ga',
    arabic:
        'بقراءة ${_arabicPages(pagesPerDay, genitive: true)} يوميًا ستُتم '
        'الختمة خلال ${_arabicDays(days, genitive: true)} تقريبًا',
  );

  String get openReadingPlans => _pick(
    english: 'Open reading plans',
    urdu: 'مطالعے کے منصوبے کھولیں',
    romanUrdu: 'Mutale ke mansoobay kholein',
    arabic: 'فتح خطط القراءة',
  );

  // ---------------------------------------------------------------------
  // Home: rating card
  // ---------------------------------------------------------------------

  String get ratingTitle => _pick(
    english: 'Enjoying the app?',
    urdu: 'کیا آپ کو یہ ایپ پسند آ رہی ہے؟',
    romanUrdu: 'Kya aap ko yeh app pasand aa rahi hai?',
    arabic: 'هل يعجبك التطبيق؟',
  );

  String get ratingBody => _pick(
    english:
        'Your rating on Google Play helps others find a calm place to read '
        'the Quran.',
    urdu:
        'گوگل پلے پر آپ کی ریٹنگ سے دوسروں کو بھی قرآن پڑھنے کی یہ پُرسکون '
        'جگہ ملتی ہے۔',
    romanUrdu:
        'Google Play par aap ki rating se doosron ko bhi Quran parhne ki yeh '
        'pur-sukoon jagah milti hai.',
    arabic:
        'تقييمك على Google Play يساعد غيرك في الوصول إلى مكان هادئ لقراءة '
        'القرآن.',
  );

  String get rateOnGooglePlay => _pick(
    english: 'Rate on Google Play',
    urdu: 'گوگل پلے پر ریٹنگ دیں',
    romanUrdu: 'Google Play par rating dein',
    arabic: 'قيّم على Google Play',
  );

  String get notNow => _pick(
    english: 'Not now',
    urdu: 'ابھی نہیں',
    romanUrdu: 'Abhi nahin',
    arabic: 'ليس الآن',
  );
}
