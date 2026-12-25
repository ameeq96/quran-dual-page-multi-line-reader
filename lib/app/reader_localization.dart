import '../core/services/reader_analytics_service.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader_extra_translations.dart';
import '../core/storage/reader_profile_store.dart';

enum ReaderLanguage { english, urdu, romanUrdu, arabic }

extension ReaderLanguageLabel on ReaderLanguage {
  String get label => switch (this) {
        ReaderLanguage.english => 'English',
        ReaderLanguage.urdu => 'اردو',
        ReaderLanguage.romanUrdu => 'Roman Urdu',
        ReaderLanguage.arabic => 'العربية',
      };
}

class ReaderLocalization extends ChangeNotifier {
  ReaderLocalization({SharedPreferences? preferences})
      : _injectedPreferences = preferences;

  static final ReaderLocalization instance = ReaderLocalization();
  static const storageKey = 'reader_interface_language_v1';

  final SharedPreferences? _injectedPreferences;
  Future<SharedPreferences>? _preferencesFuture;
  Future<SharedPreferences> get _preferences => _preferencesFuture ??=
      _injectedPreferences == null
          ? SharedPreferences.getInstance()
          : Future.value(_injectedPreferences);
  Future<void>? _loading;
  String _profileId = 'default';
  String get _storageKey => ReaderProfileStore.keyFor(storageKey, _profileId);
  Future<void> loadForProfile(String profileId) async {
    if (_profileId == profileId) return load();
    _profileId = profileId;
    _loading = null;
    await load();
  }
  ReaderLanguage _language = ReaderLanguage.english;

  ReaderLanguage get language => _language;
  Locale get locale => Locale(switch (_language) {
        ReaderLanguage.urdu => 'ur',
        ReaderLanguage.arabic => 'ar',
        _ => 'en',
      });
  TextDirection get textDirection =>
      _language == ReaderLanguage.urdu || _language == ReaderLanguage.arabic
      ? TextDirection.rtl
      : TextDirection.ltr;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final profileId = _profileId;
    final key = _storageKey;
    try {
      final saved = (await _preferences).getString(key);
      if (_profileId != profileId) return;
      _language = ReaderLanguage.values.firstWhere(
        (language) => language.name == saved,
        orElse: () => ReaderLanguage.english,
      );
      notifyListeners();
    } catch (_) {
      // A storage failure must not prevent the Quran reader from opening.
    }
  }

  Future<void> setLanguage(ReaderLanguage language) async {
    await load();
    if (_language == language) return;
    final profileId = _profileId;
    final key = _storageKey;
    final saved = await (await _preferences).setString(key, language.name);
    if (!saved) throw StateError('Unable to save interface language.');
    if (_profileId != profileId) return;
    _language = language;
    ReaderAnalyticsService.instance.preference('language', locale.languageCode);
    notifyListeners();
  }

  /// Arabic-script forms of proper nouns the data provides (surah names),
  /// keyed by the Latin form used in English strings.
  static final Map<String, String> _arabicNames = <String, String>{};

  /// Registers Arabic-script names (for example `Al-Baqarah` -> `البقرة`) so
  /// Urdu and Arabic sentences show them instead of the Latin spelling. Only
  /// values placed inside a translated sentence are swapped; a string that
  /// is just a name (it may be the user's own bookmark label) is left alone.
  static void registerArabicNames(Map<String, String> names) {
    for (final entry in names.entries) {
      final latin = entry.key.trim();
      final arabic = entry.value.trim();
      if (latin.isNotEmpty && arabic.isNotEmpty) _arabicNames[latin] = arabic;
    }
  }

  bool get _usesArabicScript =>
      _language == ReaderLanguage.urdu || _language == ReaderLanguage.arabic;

  /// The Arabic-script form of [latin] when the interface is Urdu or Arabic
  /// and the data supplied one; otherwise [latin] itself.
  String properName(String latin, {String? arabic}) {
    if (!_usesArabicScript) return latin;
    final known = arabic?.trim();
    if (known != null && known.isNotEmpty) return known;
    return _arabicNames[latin.trim()] ?? latin;
  }

  String translate(String source, {Map<String, Object?> args = const {}}) {
    final english = _format(source, args);
    if (_language == ReaderLanguage.english) return english;
    final directKey = _allTranslations.containsKey(source) ? source : english;
    final direct = _allTranslations[directKey];
    if (direct != null) {
      return _format(_select(directKey, direct), _translatedValues(args));
    }
    if (!RegExp('[A-Za-z]').hasMatch(english)) return english;
    for (final template in _templates) {
      final match = template.pattern.firstMatch(english);
      if (match == null) continue;
      final values = <String, Object?>{
        for (var i = 0; i < template.names.length; i++)
          template.names[i]: match.group(i + 1),
      };
      return _format(
        _select(template.source, template.translation),
        _translatedValues(values),
      );
    }
    return english;
  }

  /// Surah names dropped into a translated sentence take their registered
  /// Arabic-script form in Urdu and Arabic. Other values are left exactly as
  /// given: callers pass labels already translated (see `ReaderMessages`).
  Map<String, Object?> _translatedValues(Map<String, Object?> values) {
    if (values.isEmpty) return values;
    return <String, Object?>{
      for (final entry in values.entries)
        entry.key: entry.value is String
            ? _translatedValue(entry.value! as String)
            : entry.value,
    };
  }

  String _translatedValue(String value) {
    if (!_usesArabicScript) return value;
    return _arabicNames[value] ?? value;
  }

  String _select(String source, (String, String) value) => switch (_language) {
        ReaderLanguage.arabic => _readerUtilityTranslations[source]?.$3 ?? readerArabicTranslations[source] ?? source,
        ReaderLanguage.urdu => value.$1,
        _ => value.$2,
      };

  static String _format(String value, Map<String, Object?> args) =>
      value.replaceAllMapped(RegExp(r'\{([^{}]+)\}'),
          (match) => args.containsKey(match[1]) ? '${args[match[1]]}' : match[0]!);
}

class ReaderLocalizationScope extends InheritedNotifier<ReaderLocalization> {
  const ReaderLocalizationScope({
    super.key,
    required ReaderLocalization localization,
    required super.child,
  }) : super(notifier: localization);

  static ReaderLocalization of(BuildContext context) => context
          .dependOnInheritedWidgetOfExactType<ReaderLocalizationScope>()
          ?.notifier ??
      ReaderLocalization.instance;
}

String tr(BuildContext context, String source,
        {Map<String, Object?> args = const {}}) =>
    ReaderLocalizationScope.of(context).translate(source, args: args);

class _TranslationTemplate {
  _TranslationTemplate(this.source, this.translation) {
    final placeholders = RegExp(r'\{([^{}]+)\}').allMatches(source).toList();
    names = placeholders.map((match) => match[1]!).toList();
    var offset = 0;
    final patternText = StringBuffer('^');
    for (final match in placeholders) {
      patternText.write(RegExp.escape(source.substring(offset, match.start)));
      patternText.write(source == 'P{0}' || source == 'L{0}'
          ? r'(\d+)'
          : r'([\s\S]+?)');
      offset = match.end;
    }
    patternText.write(RegExp.escape(source.substring(offset)));
    patternText.write(r'$');
    pattern = RegExp(patternText.toString());
    literalLength =
        source.replaceAll(RegExp(r'\{[^{}]+\}'), '').length;
  }

  final String source;
  final (String, String) translation;
  late final RegExp pattern;
  late final List<String> names;

  /// Characters of fixed text; more fixed text means a more specific match.
  late final int literalLength;
}

final _allTranslations = <String, (String, String)>{
  ..._translations,
  ...readerExtraTranslations,
  ..._readerUtilityTranslations.map((key, value) => MapEntry(key, (value.$1, value.$2))),
};

const _readerUtilityTranslations = <String, (String, String, String)>{
  'Ayah of the day': ('آج کی آیت', 'Aaj ki Ayah', 'آية اليوم'),
  'Offline': ('آف لائن', 'Offline', 'دون اتصال'),
  'Page numbers': ('صفحہ نمبر', 'Safha number', 'أرقام الصفحات'),
  'Your progress': ('آپ کی پیش رفت', 'Aap ki pesh raft', 'تقدمك'),
  'See your reading progress and choose a daily goal.': ('مطالعے کی پیش رفت دیکھیں اور روزانہ کا ہدف منتخب کریں۔', 'Mutaleay ki pesh raft dekhein aur roz ka hadaf chunein.', 'تابع تقدم قراءتك واختر هدفا يوميا.'),
  'Save backup': ('بیک اپ محفوظ کریں', 'Backup save karein', 'حفظ نسخة احتياطية'),
  'Choose a saved backup file. Restoring replaces this profile’s reading data.': ('محفوظ بیک اپ فائل منتخب کریں۔ بحالی سے اس پروفائل کا موجودہ ڈیٹا بدل جائے گا۔', 'Save backup file chunein. Restore se is profile ka mojooda data badal jayega.', 'اختر ملف نسخة احتياطية محفوظة. الاستعادة تستبدل بيانات القراءة لهذا الملف الشخصي.'),
  'Backup ready to restore.': ('بیک اپ بحالی کے لیے تیار ہے۔', 'Backup restore ke liye tayyar hai.', 'النسخة الاحتياطية جاهزة للاستعادة.'),
  'Paste backup text instead': ('یا بیک اپ کا متن پیسٹ کریں', 'Ya backup ka matn paste karein', 'أو الصق نص النسخة الاحتياطية'),
  'Backup text': ('بیک اپ کا متن', 'Backup ka matn', 'نص النسخة الاحتياطية'),
  'More preferences': ('مزید ترجیحات', 'Mazeed tarjeehat', 'تفضيلات إضافية'),
  'Each person keeps separate progress, bookmarks and notes on this device. Profiles do not have passwords.': ('اس ڈیوائس پر ہر شخص کی پیش رفت، بک مارکس اور نوٹس الگ ہیں۔ پروفائلز کے پاس ورڈ نہیں ہیں۔', 'Is device par har shakhs ki pesh raft, bookmarks aur notes alag hain. Profiles ke password nahin.', 'لكل شخص تقدمه وعلاماته وملاحظاته على هذا الجهاز. الملفات الشخصية دون كلمات مرور.'),
  'Recent copies of your data are saved here so you can undo changes. Removing app or browser data also removes these copies.': ('تبدیلی واپس کرنے کے لیے ڈیٹا کی حالیہ نقول یہاں محفوظ ہوتی ہیں۔ ایپ یا براؤزر کا ڈیٹا مٹانے سے یہ نقول بھی مٹ جاتی ہیں۔', 'Tabdeeli wapas karne ke liye data ki haal ki copies yahan hain. App ya browser data mitane se yeh bhi mit jayengi.', 'تُحفظ هنا نسخ حديثة من بياناتك للتراجع عن التغييرات. حذف بيانات التطبيق أو المتصفح يحذف هذه النسخ أيضا.'),
  'Reader tools': ('ریڈر کے ٹولز', 'Reader ke tools', 'أدوات القراءة'),
  'History, Tajweed & audio downloads': ('مطالعے کی تاریخ، تجوید اور ڈاؤن لوڈ آڈیو', 'Mutalea, Tajweed aur audio downloads', 'سجل القراءة والتجويد والتنزيلات الصوتية'),
  'Reading history': ('مطالعے کی تاریخ', 'Mutalea ki tareekh', 'سجل القراءة'),
  'Tajweed guide': ('تجوید کی رہنمائی', 'Tajweed rehnumai', 'دليل التجويد'),
  'Audio downloads': ('ڈاؤن لوڈ شدہ آڈیو', 'Download shuda audio', 'التنزيلات الصوتية'),
  'Audio storage': ('آڈیو کا استعمال کردہ اسٹوریج', 'Audio storage', 'مساحة الصوت'),
  'Last 7 days': ('گزشتہ ۷ دن', 'Pichhle 7 din', 'آخر ٧ أيام'),
  'Last 30 days': ('گزشتہ ۳۰ دن', 'Pichhle 30 din', 'آخر ٣٠ يوما'),
  'All history': ('مکمل تاریخ', 'Poori tareekh', 'السجل الكامل'),
  'Your reading history will appear here.': ('آپ کے مطالعے کی تاریخ یہاں نظر آئے گی۔', 'Aap ke mutaleay ki tareekh yahan hogi.', 'سيظهر سجل قراءتك هنا.'),
  'Download this Mushaf edition before opening its history.': ('اس تاریخ کا صفحہ کھولنے کے لیے مصحف کا یہی نسخہ ڈاؤن لوڈ کریں۔', 'Pehle Mushaf ka yahi nuskha download karein.', 'نزّل نسخة المصحف هذه قبل فتح سجلها.'),
  'Choose backup file': ('بیک اپ فائل منتخب کریں', 'Backup file chunein', 'اختيار ملف النسخة الاحتياطية'),
  'Unable to read backup (maximum 4 MB).': ('بیک اپ نہیں پڑھا جا سکا؛ حد ۴ ایم بی ہے۔', 'Backup nahin parh saka; had 4 MB hai.', 'تعذرت قراءة النسخة الاحتياطية؛ الحد ٤ ميغابايت.'),
  'Volume buttons turn pages': ('آواز کے بٹن سے صفحہ بدلیں', 'Volume buttons se safha badlein', 'تقليب الصفحات بأزرار الصوت'),
  'Volume down: next page. Volume up: previous page. Audio keeps normal volume controls.': ('آواز کم: اگلا صفحہ۔ آواز زیادہ: پچھلا صفحہ۔ تلاوت کے دوران آواز معمول کے مطابق بدلے گی۔', 'Volume down: agla safha. Volume up: pichhla safha. Audio mein volume normal rahega.', 'خفض الصوت: الصفحة التالية. رفعه: السابقة. أثناء التلاوة تعمل أزرار الصوت كالمعتاد.'),
  'Unable to save settings.': ('ترتیبات محفوظ نہیں ہو سکیں۔', 'Settings save nahin ho sakeen.', 'تعذر حفظ الإعدادات.'),
  'Stop at end of Surah': ('سورت مکمل ہونے پر روکیں', 'Surah ke aakhir par rokein', 'الإيقاف عند نهاية السورة'),
  'Finish this Surah even when repeat is enabled.': ('دہرانا فعال ہو تب بھی یہ سورت مکمل ہونے پر رک جائے۔', 'Repeat ho tab bhi is Surah ke aakhir par rukay.', 'تتوقف التلاوة عند نهاية السورة حتى مع تفعيل التكرار.'),
  'Manage Quran editions': ('قرآن کے نسخوں کا انتظام', 'Quran nuskhon ka intizam', 'إدارة نسخ المصحف'),
  'No downloaded audio.': ('کوئی آڈیو ڈاؤن لوڈ نہیں ہے۔', 'Koi audio download nahin.', 'لا توجد ملفات صوتية منزّلة.'),
  'Remove download?': ('ڈاؤن لوڈ حذف کریں؟', 'Download hata dein?', 'حذف التنزيل؟'),
  'You can download this audio again later.': ('یہ آڈیو بعد میں دوبارہ ڈاؤن لوڈ کی جا سکتی ہے۔', 'Yeh audio baad mein dobara download ho sakti hai.', 'يمكنك تنزيل هذا الصوت مجددا لاحقا.'),
  'Unable to remove download.': ('ڈاؤن لوڈ حذف نہیں ہو سکا۔', 'Download nahin hat saka.', 'تعذر حذف التنزيل.'),
  'Articulation points': ('مخارجِ حروف', 'Makharij', 'مخارج الحروف'),
  'Ghunnah': ('غنہ', 'Ghunnah', 'الغنة'),
  'Natural madd': ('مدِ طبیعی', 'Madd tabi’i', 'المد الطبيعي'),
  'Stopping and restarting': ('وقف اور ابتدا', 'Waqf aur ibtida', 'الوقف والابتداء'),
  'Practice letters': ('مشق کے حروف', 'Mashq ke huroof', 'حروف التدريب'),
  'Practise each letter’s articulation point with a teacher. Keep similar letters distinct.': ('استاد سے حروف کے مخارج کی مشق کریں۔ ملتے جلتے حروف الگ ادا کریں۔', 'Ustad se makharij ki mashq karein. Milte huroof alag ada karein.', 'تدرّب على مخارج الحروف مع معلم، وميّز الحروف المتشابهة.'),
  'Noon or meem with shaddah has a nasal sound held for two counts.': ('نون یا میم مشدد میں دو حرکت کا غنہ ہوتا ہے۔', 'Noon ya meem mushaddad mein do harakat ghunnah hota hai.', 'في النون والميم المشددتين غنة مقدارها حركتان.'),
  'Natural madd lasts two counts. Other madd types have different rules.': ('مدِ طبیعی دو حرکت ہے۔ دوسری اقسام کے احکام مختلف ہیں۔', 'Madd tabi’i do harakat hai. Doosri aqsam ke ahkam alag hain.', 'المد الطبيعي حركتان، وللمدود الأخرى أحكام مختلفة.'),
  'Learn stop signs and suitable restarting points with a teacher.': ('استاد سے علاماتِ وقف اور درست ابتدا سیکھیں۔', 'Ustad se waqf aur sahi ibtida seekhein.', 'تعلّم علامات الوقف ومواضع الابتداء المناسبة مع معلم.'),
  'Study prompts for practice with a qualified teacher. Letter patterns below are not Quran quotations. Original scans are unchanged.': ('مستند استاد کے ساتھ مشق کی رہنمائی۔ نیچے حروف مشق کے لیے ہیں، قرآنی اقتباس نہیں۔ اصل اسکین تبدیل نہیں ہوئے۔', 'Ustad ke saath mashq ki rehnumai. Neeche huroof mashq ke liye hain, Qurani iqtibas nahin. Asal scans wahi hain.', 'إرشادات للتدريب مع معلم مؤهل. الحروف أدناه للتدريب وليست اقتباسات قرآنية. صور المصحف الأصلية كما هي.'),
  'Source link copied.': ('ماخذ کا لنک کاپی ہو گیا۔', 'Source link copy ho gaya.', 'تم نسخ رابط المصدر.'),
  'Copy source link': ('ماخذ کا لنک کاپی کریں', 'Source link copy karein', 'نسخ رابط المصدر'),
  "Quran": ("قرآن", "Quran", "القرآن"),
  "Listen": ("سنیں", "Sunein", "استماع"),
  "Prayer": ("نماز", "Namaz", "الصلاة"),
  "More": ("مزید", "Mazeed", "المزيد"),
  "Quran Pak 16 Line: Dual Page": ("Quran Pak 16 Line: Dual Page", "Quran Pak 16 Line: Dual Page", "Quran Pak 16 Line: Dual Page"),
  "Continue reading": ("پڑھنا جاری رکھیں", "Parhna jari rakhein", "متابعة القراءة"),
  "Choose a Surah to read.": ("پڑھنے کے لیے سورت منتخب کریں۔", "Parhne ke liye Surah chunein.", "اختر سورة للقراءة."),
  "Choose a Juz or Sipara.": ("جز یا سپارہ منتخب کریں۔", "Juz ya Sipara chunein.", "اختر جزءا."),
  "Find a Surah by name.": ("نام سے سورت تلاش کریں۔", "Naam se Surah dhoondein.", "ابحث عن سورة باسمها."),
  "Bookmarks and favourite pages.": ("بک مارکس اور پسندیدہ صفحات۔", "Bookmarks aur pasandeeda safhay.", "العلامات المرجعية والصفحات المفضلة."),
  "Open a page by its number.": ("صفحہ نمبر لکھ کر کھولیں۔", "Safha number likh kar kholein.", "افتح الصفحة برقمها."),
  "My reading": ("میرا مطالعہ", "Mera mutalea", "قراءتي"),
  "Goals, progress, memorisation and backup.": ("اہداف، پیش رفت، حفظ اور بیک اپ۔", "Hadaf, pesh raft, hifz aur backup.", "الأهداف والتقدم والحفظ والنسخ الاحتياطي."),
  "Study & learning": ("مطالعہ اور سیکھنا", "Mutalea aur seekhna", "الدراسة والتعلم"),
  "Tajweed, translations and Quran study.": ("تجوید، تراجم اور قرآن کا مطالعہ۔", "Tajweed, tarjume aur Quran ka mutalea.", "التجويد والترجمة ودراسة القرآن."),
  "Explore Quran words and topics.": ("قرآنی الفاظ اور موضوعات دیکھیں۔", "Qurani alfaaz aur mauzuaat dekhein.", "استكشف كلمات القرآن وموضوعاته."),
  "Learn the basics at your own pace.": ("اپنی سہولت سے بنیادی باتیں سیکھیں۔", "Apni sahulat se bunyadi batein seekhein.", "تعلم الأساسيات على مهل."),
  "Translation & notes": ("ترجمہ اور نوٹس", "Tarjuma aur notes", "الترجمة والملاحظات"),
  "Read the meaning and keep your notes.": ("معنی پڑھیں اور اپنے نوٹس محفوظ کریں۔", "Maana parhein aur notes rakhein.", "اقرأ المعنى ودوّن ملاحظاتك."),
  "Study assistant": ("مطالعے میں مدد", "Mutaleay mein madad", "مساعد الدراسة"),
  "Ask a question about your reading.": ("اپنے مطالعے کے بارے میں سوال پوچھیں۔", "Apne mutaleay par sawal poochhein.", "اطرح سؤالا عن قراءتك."),
  "Return to a page you read before.": ("پہلے پڑھے ہوئے صفحے پر واپس جائیں۔", "Pehle parhay safhay par wapas jayein.", "عد إلى صفحة قرأتها سابقا."),
  "Downloads": ("ڈاؤن لوڈز", "Downloads", "التنزيلات"),
  "Quran editions and offline audio.": ("قرآن کے نسخے اور آف لائن آڈیو۔", "Quran ke nuskhe aur offline audio.", "نسخ المصحف والصوت دون اتصال."),
  "Quran editions": ("قرآن کے نسخے", "Quran ke nuskhe", "نسخ المصحف"),
  "Download Quran pages for offline reading.": ("آف لائن پڑھنے کے لیے صفحات ڈاؤن لوڈ کریں۔", "Offline parhne ke liye safhay download karein.", "نزّل صفحات القرآن للقراءة دون اتصال."),
  "Manage downloaded recitations.": ("ڈاؤن لوڈ شدہ تلاوتوں کا انتظام کریں۔", "Download shuda tilawat ka intizam karein.", "إدارة التلاوات المنزّلة."),
  "Reading summary": ("مطالعے کا خلاصہ", "Mutaleay ka khulasa", "ملخص القراءة"),
  "Language, reading preferences and accessibility.": ("زبان، پڑھنے کی ترجیحات اور آسان استعمال۔", "Zaban, parhne ki tarjeehat aur asaan istemal.", "اللغة وتفضيلات القراءة وتسهيلات الاستخدام."),
  "Prayer diary & worship": ("نماز ڈائری اور عبادات", "Namaz diary aur ibadat", "سجل الصلاة والعبادات"),
  "Prayer diary, Ramadan, Masjid and daily learning.": ("نماز ڈائری، رمضان، مسجد اور روزانہ سیکھنا۔", "Namaz diary, Ramadan, Masjid aur rozana seekhna.", "سجل الصلاة ورمضان والمسجد والتعلم اليومي."),
  "Recitation is not available right now.": ("اس وقت تلاوت دستیاب نہیں۔", "Is waqt tilawat dastiyab nahin.", "التلاوة غير متاحة حاليا."),
  "General": ("عمومی", "Aam", "عام"),
  "Reading": ("پڑھنا", "Parhna", "القراءة"),
  "Advanced": ("اضافی", "Izafi", "إضافي"),
  "Quran edition": ("قرآن کا نسخہ", "Quran ka nuskha", "نسخة المصحف"),
  "Use a light or dark appearance for menus.": ("مینو کے لیے ہلکا یا گہرا انداز منتخب کریں۔", "Menu ka halka ya gehra andaaz chunein.", "اختر المظهر الفاتح أو الداكن للقوائم."),
  "Choose the number of lines you prefer on each page.": ("ہر صفحے پر اپنی پسند کی تعداد میں سطریں منتخب کریں۔", "Har safhay par pasandeeda satron ki tadaad chunein.", "اختر عدد الأسطر الذي تفضله في الصفحة."),
  "Give the Quran page more space.": ("قرآن کے صفحے کو زیادہ جگہ دیں۔", "Quran ke safhay ko zyada jagah dein.", "امنح صفحة القرآن مساحة أكبر."),
  "Show page numbers while reading.": ("پڑھتے وقت صفحہ نمبر دکھائیں۔", "Parhte waqt safha number dikhayein.", "إظهار أرقام الصفحات أثناء القراءة."),
  "Choose dark or light Quran pages.": ("قرآن کے صفحات ہلکے یا گہرے رنگ میں دیکھیں۔", "Quran ke safhay halke ya gehre rang mein dekhein.", "اختر صفحات القرآن الفاتحة أو الداكنة."),
  "Adjust the page brightness inside the app.": ("ایپ میں صفحے کی روشنی بدلیں۔", "App mein safhay ki roshni badlein.", "اضبط سطوع الصفحة داخل التطبيق."),
  "Page brightness": ("صفحے کی روشنی", "Safhay ki roshni", "سطوع الصفحة"),
  "Optional controls. You can leave these as they are.": ("یہ اختیاری ترتیبات ہیں۔ انہیں ایسے ہی رہنے دے سکتے ہیں۔", "Yeh ikhtiyari settings hain. Inhein aise hi rehne dein.", "إعدادات اختيارية، يمكنك تركها كما هي."),
  "Hide part of the page while you practise.": ("مشق کے دوران صفحے کا کچھ حصہ چھپائیں۔", "Mashq mein safhay ka kuch hissa chhupayein.", "أخف جزءا من الصفحة أثناء التدريب."),
  "Hidden area size": ("چھپے ہوئے حصے کا سائز", "Chhupe hissay ka size", "حجم المساحة المخفية"),
  "Hold the page to see the hidden text.": ("چھپا ہوا متن دیکھنے کے لیے صفحہ دبا کر رکھیں۔", "Chhupa matn dekhne ke liye safha daba kar rakhein.", "اضغط مطولا على الصفحة لرؤية النص المخفي."),
  "Page colour": ("صفحے کا رنگ", "Safhay ka rang", "لون الصفحة"),
  "Choose a background tone for Quran pages.": ("قرآن کے صفحات کے لیے پس منظر کا رنگ منتخب کریں۔", "Quran safhon ka pas manzar rang chunein.", "اختر لون خلفية صفحات القرآن."),
  "Add a soft tint to the page.": ("صفحے پر ہلکا رنگ لگائیں۔", "Safhay par halka rang lagayein.", "أضف لونا خفيفا إلى الصفحة."),
  "Show a gentle highlight on the page.": ("صفحے پر ہلکی چمک دکھائیں۔", "Safhay par halki chamak dikhayein.", "إظهار إضاءة خفيفة على الصفحة."),
  "Use less memory": ("کم میموری استعمال کریں", "Kam memory istemal karein", "استخدام ذاكرة أقل"),
  "Helpful if your device feels slow.": ("اگر ڈیوائس سست ہو تو یہ مددگار ہے۔", "Device sust ho to yeh madadgar hai.", "مفيد إذا كان جهازك بطيئا."),
  "Repeat & timer": ("دہرائیں اور ٹائمر", "Dohrayein aur timer", "التكرار والمؤقت"),
  "Progress": ("پیش رفت", "Pesh raft", "التقدم"),
  "Profiles & backup": ("پروفائلز اور بیک اپ", "Profiles aur backup", "الملفات الشخصية والنسخ الاحتياطي"),
  "Times": ("اوقات", "Auqat", "المواقيت"),
  "Azan": ("اذان", "Azan", "الأذان"),
  "Location & calculation": ("مقام اور حساب کا طریقہ", "Maqam aur hisaab", "الموقع وطريقة الحساب"),
  "Read the Quran": ("قرآن پڑھیں", "Quran parhein", "اقرأ القرآن"),
  "Continue from your last page, or choose a Surah to begin.": ("آخری صفحے سے جاری رکھیں یا کوئی سورت منتخب کریں۔", "Aakhri safhay se jari rakhein ya Surah chunein.", "تابع من آخر صفحة أو اختر سورة للبدء."),
  "Choose your preferred Quran edition": ("اپنی پسند کا نسخہ منتخب کریں", "Pasandeeda nuskha chunein", "اختر نسخة المصحف المفضلة"),
  "Turn your phone for two pages": ("دو صفحات کے لیے فون افقی کریں", "Do safhon ke liye phone horizontal karein", "أدر هاتفك لعرض صفحتين"),
  "Save a page to return later": ("بعد میں پڑھنے کے لیے صفحہ محفوظ کریں", "Baad mein parhne ke liye safha save karein", "احفظ صفحة للعودة إليها لاحقا"),
  "Listen to recitation": ("تلاوت سنیں", "Tilawat sunein", "استمع للتلاوة"),
  "Choose a Surah and a reciter, then tap play.": ("سورت اور قاری منتخب کرکے چلائیں دبائیں۔", "Surah aur Qari chun kar Play dabayein.", "اختر سورة وقارئا ثم اضغط تشغيل."),
  "Read and listen at your own pace": ("اپنی سہولت سے پڑھیں اور سنیں", "Apni sahulat se parhein aur sunein", "اقرأ واستمع على مهل"),
  "Set a sleep timer": ("سلیپ ٹائمر لگائیں", "Sleep timer lagayein", "اضبط مؤقت الإيقاف"),
  "Download audio before listening offline": ("آف لائن سننے سے پہلے آڈیو ڈاؤن لوڈ کریں", "Offline sunne se pehle audio download karein", "نزّل الصوت قبل الاستماع دون اتصال"),
  "Everything has its place": ("ہر چیز اپنی جگہ پر", "Har cheez apni jagah par", "كل شيء في مكانه"),
  "Use the four tabs below to find what you need.": ("اپنی ضرورت کے لیے نیچے چار ٹیب استعمال کریں۔", "Apni zarurat ke liye neeche chaar tabs istemal karein.", "استخدم الأقسام الأربعة أدناه للوصول إلى ما تحتاجه."),
  "Quran for reading, Listen for recitation": ("پڑھنے کے لیے قرآن، سننے کے لیے سنیں", "Parhne ke liye Quran, sunne ke liye Sunein", "القرآن للقراءة، واستماع للتلاوة"),
  "Prayer for times and Azan": ("اوقات اور اذان کے لیے نماز", "Auqat aur Azan ke liye Namaz", "الصلاة للمواقيت والأذان"),
  "More for learning, downloads and settings": ("سیکھنے، ڈاؤن لوڈز اور ترتیبات کے لیے مزید", "Seekhne, downloads aur settings ke liye Mazeed", "المزيد للتعلم والتنزيلات والإعدادات"),
};
// Most specific template first: `{0} hifz pages` must win over `{0} pages`,
// which would otherwise swallow "2 hifz" as its value.
final _templates = () {
  final templates = _allTranslations.entries
      .where((entry) => entry.key.contains('{'))
      .map((entry) => _TranslationTemplate(entry.key, entry.value))
      .toList(growable: false);
  final declared = <_TranslationTemplate, int>{
    for (var i = 0; i < templates.length; i++) templates[i]: i,
  };
  templates.sort((a, b) {
    final bySpecificity = b.literalLength.compareTo(a.literalLength);
    return bySpecificity != 0
        ? bySpecificity
        : declared[a]!.compareTo(declared[b]!);
  });
  return templates;
}();

const _translations = <String, (String, String)>{
  'Interface language': ('ایپ کی زبان', 'App ki zaban'),
  'Choose the language for menus and controls.': ('مینیو اور کنٹرولز کی زبان منتخب کریں۔', 'Menu aur controls ki zaban chunain.'),
  'Quran text, translations, AI and server responses keep their source language.': ('قرآن کا متن، تراجم، اے آئی اور سرور کے جوابات اپنی اصل زبان میں رہتے ہیں۔', 'Quran ka matn, tarajim, AI aur server ke jawab apni asal zaban mein rehte hain.'),
  'Unable to save interface language.': ('ایپ کی زبان محفوظ نہیں ہو سکی۔', 'App ki zaban save nahin ho saki.'),
  'English': ('انگریزی', 'English'),
  'Urdu': ('اردو', 'Urdu'),
  'Roman Urdu': ('رومن اردو', 'Roman Urdu'),
  'English + Urdu': ('انگریزی اور اردو', 'English aur Urdu'),
  'Bilingual': ('دو زبانیں', 'Do zabanain'),
  'Home': ('ہوم', 'Home'),
  'Reader': ('قاری', 'Reader'),
  'Read': ('پڑھیں', 'Parhain'),
  'Quran Pak': ('قرآن پاک', 'Quran Pak'),
  'Quran Pak 16 Line: Dual Page': ('Quran Pak 16 Line: Dual Page', 'Quran Pak 16 Line: Dual Page'),
  'YOUR MUSHAF': ('آپ کا مصحف', 'AAP KA MUSHAF'),
  'DUAL PAGE READER': ('دو صفحات کا ریڈر', 'DO SAFHON KA READER'),
  'Read. Reflect. Return.': ('پڑھیں، غور کریں، دوبارہ آئیں۔', 'Parhain. Ghaur karein. Wapas aayen.'),
  'Preparing your Mushaf': ('آپ کا مصحف تیار ہو رہا ہے', 'Aap ka Mushaf tayyar ho raha hai'),
  'Preparing your Mushaf…': ('آپ کا مصحف تیار ہو رہا ہے…', 'Aap ka Mushaf tayyar ho raha hai…'),
  'A steady connection.': ('قرآن سے مستقل تعلق۔', 'Quran se mustaqil talluq.'),
  'Unable to prepare the reader.': ('ریڈر تیار نہیں ہو سکا۔', 'Reader tayyar nahin ho saka.'),
  'Retry': ('دوبارہ کوشش کریں', 'Dobara koshish karein'),
  'Back': ('واپس', 'Wapas'),
  'Back to reader': ('ریڈر میں واپس جائیں', 'Reader mein wapas jayen'),
  'Cancel': ('منسوخ کریں', 'Mansookh karein'),
  'Close': ('بند کریں', 'Band karein'),
  'Go': ('جائیں', 'Jayen'),
  'Next': ('اگلا', 'Agla'),
  'Previous': ('پچھلا', 'Pichla'),
  'More': ('مزید', 'Mazeed'),
  'Done': ('مکمل', 'Mukammal'),
  'Save': ('محفوظ کریں', 'Save karein'),
  'Search': ('تلاش', 'Talash'),
  'Settings': ('ترتیبات', 'Settings'),
  'Plans': ('منصوبے', 'Mansoobay'),
  'Plans & Packs': ('منصوبے اور پیکس', 'Mansoobay aur packs'),
  'Bookmarks': ('بک مارکس', 'Bookmarks'),
  'Audio': ('آڈیو', 'Audio'),
  'Insights': ('مطالعے کی تفصیل', 'Mutalae ki tafseel'),
  'Dashboard': ('ڈیش بورڈ', 'Dashboard'),
  'Compare': ('موازنہ', 'Muwazna'),
  'Compare Editions': ('نسخوں کا موازنہ', 'Nuskhon ka muwazna'),
  'Kanzul study': ('کنز الایمان کا مطالعہ', 'Kanzul Iman ka mutala'),
  'Kanzul Iman': ('کنز الایمان', 'Kanzul Iman'),
  'Kanzul Iman study mode': ('کنز الایمان مطالعہ موڈ', 'Kanzul Iman mutala mode'),
  'Translation': ('ترجمہ', 'Tarjuma'),
  'Tafsir': ('تفسیر', 'Tafsir'),
  'Notes': ('نوٹس', 'Notes'),
  'Pages': ('صفحات', 'Safhay'),
  'Surah': ('سورۃ', 'Surah'),
  'Sipara': ('سپارہ', 'Sipara'),
  'Page {0}': ('صفحہ {0}', 'Safha {0}'),
  'Page\n{0}': ('صفحہ\n{0}', 'Safha\n{0}'),
  'Open page {0}': ('صفحہ {0} کھولیں', 'Safha {0} kholain'),
  'Current page': ('موجودہ صفحہ', 'Maujooda safha'),
  'Page number': ('صفحہ نمبر', 'Safha number'),
  'Jump to page': ('صفحہ کھولیں', 'Safha kholain'),
  'Page thumbnails': ('صفحات کی جھلکیاں', 'Safhon ki jhalkiyan'),
  'Jump quickly by previewing the nearby Mushaf pages.': ('قریبی صفحات کی جھلک دیکھ کر جلدی صفحہ کھولیں۔', 'Qareebi safhon ki jhalak dekh kar jaldi safha kholain.'),
  'Search surah name': ('سورۃ کا نام تلاش کریں', 'Surah ka naam talash karein'),
  'Search sipara': ('سپارہ تلاش کریں', 'Sipara talash karein'),
  'No matching surahs were found.': ('کوئی متعلقہ سورۃ نہیں ملی۔', 'Koi mutaliqa Surah nahin mili.'),
  'No matching siparas were found.': ('کوئی متعلقہ سپارہ نہیں ملا۔', 'Koi mutaliqa Sipara nahin mila.'),
  'Sipara {0}': ('سپارہ {0}', 'Sipara {0}'),
  'Juz {0}': ('جزء {0}', 'Juz {0}'),
  'Hizb {0}': ('حزب {0}', 'Hizb {0}'),
  'Rub {0}': ('ربع {0}', 'Rub {0}'),
  'Ruku {0}': ('رکوع {0}', 'Ruku {0}'),
  'Manzil {0}': ('منزل {0}', 'Manzil {0}'),
  'Line {0}': ('سطر {0}', 'Satar {0}'),
  'P{0}': ('ص{0}', 'S{0}'),
  'L{0}': ('س{0}', 'L{0}'),
  '{0} pages': ('{0} صفحات', '{0} safhay'),
  '{0} - Page {1}': ('{0} — صفحہ {1}', '{0} — safha {1}'),
  '{0} | Page {1}': ('{0} | صفحہ {1}', '{0} | safha {1}'),
  '{0} | {1} | Page {2}': ('{0} | {1} | صفحہ {2}', '{0} | {1} | safha {2}'),
  'Reader settings': ('ریڈر کی ترتیبات', 'Reader ki settings'),
  'Make room for your way of reading.': ('اپنے انداز سے مطالعہ کریں۔', 'Apne andaaz se mutala karein.'),
  'Reading surface': ('صفحے کی ظاہری ترتیب', 'Safhay ki zahiri tarteeb'),
  'Mushaf edition': ('مصحف کا نسخہ', 'Mushaf ka nuskha'),
  'Choose your original Mushaf images. Online editions need internet; download packs for offline reading.': ('اپنی اصل مصحف تصاویر منتخب کریں۔ آن لائن نسخوں کے لیے انٹرنیٹ درکار ہے؛ آف لائن مطالعے کے لیے پیکس ڈاؤن لوڈ کریں۔', 'Apni asal Mushaf tasaveer chunain. Online nuskhon ke liye internet chahiye; offline mutala ke liye packs download karein.'),
  'Custom brightness': ('صفحے کی روشنی', 'Safhay ki roshni'),
  'Tune the page surface without changing device brightness.': ('ڈیوائس کی روشنی بدلے بغیر صفحے کی روشنی طے کریں۔', 'Device ki roshni badle baghair safhay ki roshni tay karein.'),
  'Adjust page brightness {0}%': ('صفحے کی روشنی {0}٪', 'Safhay ki roshni {0}%'),
  'App dark mode': ('ایپ کا ڈارک موڈ', 'App ka dark mode'),
  'Use dark surfaces for menus and app screens.': ('مینیو اور ایپ کی اسکرینوں کے لیے گہرے رنگ استعمال کریں۔', 'Menu aur app screens ke liye gehray rang istemal karein.'),
  'Quran page dark mode': ('قرآن کے صفحے کا ڈارک موڈ', 'Quran ke safhay ka dark mode'),
  'Keep the Mushaf page dark or light independently.': ('مصحف کے صفحے کی روشن یا گہری شکل الگ منتخب کریں۔', 'Mushaf ke safhay ki roshan ya gehri shakal alag chunain.'),
  'Page preset': ('صفحے کی رنگت', 'Safhay ki rangat'),
  'Apply a curated page tone to the spread.': ('مصحف کے صفحات پر منتخب رنگت لگائیں۔', 'Mushaf ke safhon par muntakhib rangat lagayen.'),
  'Page overlay': ('صفحے پر رنگ کی تہہ', 'Safhay par rang ki teh'),
  'Add a soft tonal wash over each page.': ('ہر صفحے پر رنگ کی ہلکی تہہ لگائیں۔', 'Har safhay par rang ki halki teh lagayen.'),
  'Page reflection': ('صفحے کی چمک', 'Safhay ki chamak'),
  'Keep the subtle top sheen that makes the spread feel polished.': ('صفحے کے اوپر ہلکی سی چمک دکھائیں۔', 'Safhay ke oopar halki si chamak dikhayen.'),
  'Hifz focus mode': ('حفظ کا فوکس موڈ', 'Hifz ka focus mode'),
  'Show a draggable conceal plate on the Mushaf page. Tap any line to snap the plate there, or drag it line by line.': ('مصحف کے صفحے پر متن چھپانے کی پٹی دکھائیں۔ پٹی رکھنے کے لیے کسی سطر کو چھوئیں یا اسے کھینچیں۔', 'Mushaf ke safhay par matn chhupanay ki patti dikhayen. Patti rakhnay ke liye kisi satar ko chhuain ya use khainchain.'),
  'Conceal plate size {0}%': ('چھپانے والی پٹی کا سائز {0}٪', 'Chhupanay wali patti ka size {0}%'),
  'Reveal on hold': ('دبا کر رکھنے پر دکھائیں', 'Daba kar rakhnay par dikhayen'),
  'Press and hold the page to temporarily reveal the concealed text.': ('چھپا ہوا متن عارضی طور پر دیکھنے کے لیے صفحہ دبا کر رکھیں۔', 'Chhupa hua matn aarzi taur par dekhnay ke liye safha daba kar rakhain.'),
  'Reader behavior': ('مطالعے کے اختیارات', 'Mutalae ke ikhtiyarat'),
  'Fullscreen reading': ('پوری اسکرین پر مطالعہ', 'Poori screen par mutala'),
  'Hide extra chrome and give the Mushaf more room.': ('اضافی کنٹرولز چھپا کر مصحف کے لیے زیادہ جگہ رکھیں۔', 'Izafi controls chhupa kar Mushaf ke liye zyada jagah rakhain.'),
  'Show page numbers': ('صفحہ نمبر دکھائیں', 'Safha number dikhayen'),
  'Keep page markers visible beside your Mushaf images.': ('مصحف کی تصاویر کے ساتھ صفحہ نمبر دکھائیں۔', 'Mushaf ki tasaveer ke saath safha number dikhayen.'),
  'Low memory mode': ('کم میموری کا موڈ', 'Kam memory ka mode'),
  'Reduce image preloading for lighter devices and long sessions.': ('کمزور ڈیوائس اور طویل مطالعے کے لیے تصاویر کی پیشگی لوڈنگ کم کریں۔', 'Kamzor device aur taweel mutala ke liye tasaveer ki paishgi loading kam karein.'),
  'Your changes are applied as you read. Use Search to jump to a Surah or Juz.': ('تبدیلیاں فوراً لاگو ہوتی ہیں۔ سورۃ یا جزء کھولنے کے لیے تلاش استعمال کریں۔', 'Tabdeeliyan foran lagoo hoti hain. Surah ya Juz kholnay ke liye talash istemal karein.'),
  'Original': ('اصل', 'Asal'),
  'Warm': ('گرم رنگت', 'Garam rangat'),
  'Sepia': ('بھوری رنگت', 'Bhoori rangat'),
  'Cool': ('ٹھنڈی رنگت', 'Thandi rangat'),
  '10 lines': ('۱۰ سطری', '10 satri'),
  '13 lines': ('۱۳ سطری', '13 satri'),
  '14 lines': ('۱۴ سطری', '14 satri'),
  '15 lines': ('۱۵ سطری', '15 satri'),
  '16 lines': ('۱۶ سطری', '16 satri'),
  '17 lines': ('۱۷ سطری', '17 satri'),
  '10-line Mushaf': ('۱۰ سطری مصحف', '10 satri Mushaf'),
  '13-line Mushaf': ('۱۳ سطری مصحف', '13 satri Mushaf'),
  '14-line Mushaf': ('۱۴ سطری مصحف', '14 satri Mushaf'),
  '15-line Mushaf': ('۱۵ سطری مصحف', '15 satri Mushaf'),
  '16-line Mushaf': ('۱۶ سطری مصحف', '16 satri Mushaf'),
  '17-line Mushaf': ('۱۷ سطری مصحف', '17 satri Mushaf'),
  'Bookmark shelf': ('محفوظ صفحات', 'Mehfooz safhay'),
  'YOUR READING JOURNAL': ('آپ کی مطالعہ ڈائری', 'AAP KI MUTALA DIARY'),
  'Saved places': ('محفوظ مقامات', 'Mehfooz maqamat'),
  'Saved pages': ('محفوظ صفحات', 'Mehfooz safhay'),
  'Bookmarks and favorite pages stay available across sessions.': ('بک مارکس اور پسندیدہ صفحات اگلی بار بھی دستیاب رہتے ہیں۔', 'Bookmarks aur pasandeeda safhay agli baar bhi dastiyab rehte hain.'),
  'No bookmarked pages yet.': ('ابھی کوئی بک مارک نہیں ہے۔', 'Abhi koi bookmark nahin hai.'),
  'No bookmarks saved yet.': ('ابھی کوئی بک مارک محفوظ نہیں ہوا۔', 'Abhi koi bookmark save nahin hua.'),
  'Open your saved pages directly from here.': ('اپنے محفوظ صفحات یہاں سے براہ راست کھولیں۔', 'Apne mehfooz safhay yahan se seedha kholain.'),
  'Bookmark page': ('صفحہ بک مارک کریں', 'Safha bookmark karein'),
  'Bookmarked page': ('بک مارک کیا گیا صفحہ', 'Bookmark kiya gaya safha'),
  'Favorite page': ('صفحہ پسندیدہ بنائیں', 'Safha pasandeeda banayen'),
  'Favorited page': ('پسندیدہ صفحہ', 'Pasandeeda safha'),
  'Favorites': ('پسندیدہ', 'Pasandeeda'),
  'Saved in {0}': ('{0} میں محفوظ', '{0} mein save'),
  'Saved to {0}': ('{0} میں محفوظ ہو گیا', '{0} mein save ho gaya'),
  'Audio recitation': ('آڈیو تلاوت', 'Audio tilawat'),
  'With Urdu translation': ('اردو ترجمے کے ساتھ', 'Urdu tarjume ke saath'),
  'Kanzul Iman · Abdul Razaq · Online only': ('کنز الایمان · عبدالرزاق · صرف آن لائن', 'Kanzul Iman · Abdul Razaq · Online'),
  'Switch to recitation only for offline audio and Ayah practice.': ('آف لائن آڈیو اور آیات کی مشق کے لیے اردو ترجمہ بند کریں۔', 'Offline audio aur mashq ke liye Urdu tarjuma band karein.'),
  'Your recitation': ('آپ کی تلاوت', 'Aap ki tilawat'),
  'Listen & reflect': ('سنیں اور غور کریں', 'Sunain aur ghaur karein'),
  'Choose a Surah and reciter for your listening.': ('سننے کے لیے سورۃ اور قاری منتخب کریں۔', 'Sunnay ke liye Surah aur qari chunain.'),
  'Qari': ('قاری', 'Qari'),
  'Recitation': ('تلاوت', 'Tilawat'),
  'Playback': ('پلے بیک', 'Playback'),
  'Play': ('چلائیں', 'Chalayen'),
  'Pause': ('روکیں', 'Rokain'),
  'Stop': ('بند کریں', 'Band karein'),
  'Repeat selected surah': ('منتخب سورۃ دہرائیں', 'Muntakhib Surah dohrayen'),
  'Playback will continue from the beginning.': ('تلاوت شروع سے چلے گی۔', 'Tilawat shuru se chale gi.'),
  'Offline audio': ('آف لائن آڈیو', 'Offline audio'),
  'Listen offline': ('آف لائن سنیں', 'Offline sunain'),
  'Audio ready for this recitation': ('اس تلاوت کی آڈیو تیار ہے', 'Is tilawat ki audio tayyar hai'),
  'Resume audio at {0}': ('آڈیو {0} سے جاری کریں', 'Audio {0} se jari karein'),
  'Resume point: {0}': ('دوبارہ شروع کرنے کا مقام: {0}', 'Dobara shuru karnay ka maqam: {0}'),
  'Download offline': ('آف لائن ڈاؤن لوڈ کریں', 'Offline download karein'),
  'Downloading...': ('ڈاؤن لوڈ ہو رہا ہے…', 'Download ho raha hai…'),
  'Remove download': ('ڈاؤن لوڈ ہٹائیں', 'Download hatayen'),
  'Available offline': ('آف لائن دستیاب', 'Offline dastiyab'),
  'Available': ('دستیاب', 'Dastiyab'),
  'Active': ('فعال', 'Faal'),
  'Recitation is unavailable for this page.': ('اس صفحے کی تلاوت دستیاب نہیں ہے۔', 'Is safhay ki tilawat dastiyab nahin hai.'),
  'This edition is not downloaded': ('یہ نسخہ ڈاؤن لوڈ نہیں ہوا', 'Yeh nuskha download nahin hua'),
  'Page is not available offline': ('صفحہ آف لائن دستیاب نہیں ہے', 'Safha offline dastiyab nahin hai'),
  'Connect to the internet, or open Asset Packs and download this Quran edition for offline reading.': ('انٹرنیٹ سے جڑیں یا آف لائن مطالعے کے لیے اثاثہ پیکس سے یہ نسخہ ڈاؤن لوڈ کریں۔', 'Internet se jurain ya offline mutala ke liye Asset Packs se yeh nuskha download karein.'),
  'Connect to the internet, or download this Quran edition from Asset Packs for offline reading.': ('انٹرنیٹ سے جڑیں یا آف لائن مطالعے کے لیے اثاثہ پیکس سے یہ نسخہ ڈاؤن لوڈ کریں۔', 'Internet se jurain ya offline mutala ke liye Asset Packs se yeh nuskha download karein.'),
  'AI Studio': ('اے آئی اسٹوڈیو', 'AI Studio'),
  'STUDY COMPANION': ('مطالعے کا ساتھی', 'MUTALAE KA SAATHI'),
  'Study & reflect': ('مطالعہ اور غور و فکر', 'Mutala aur ghaur o fikr'),
  'Explore meaning, strengthen memorization, and make room for thoughtful reflection.': ('مفہوم سمجھیں، حفظ مضبوط کریں اور غور و فکر کے لیے وقت نکالیں۔', 'Mafhoom samjhain, hifz mazboot karein aur ghaur o fikr ke liye waqt nikalain.'),
  'How would you like to study?': ('آپ کیسے مطالعہ کرنا چاہتے ہیں؟', 'Aap kaise mutala karna chahtay hain?'),
  'Study tool': ('مطالعے کا ٹول', 'Mutalae ka tool'),
  'Response language': ('جواب کی زبان', 'Jawab ki zaban'),
  'Response depth': ('جواب کی تفصیل', 'Jawab ki tafseel'),
  'Your response preferences are set by the administrator.': ('جواب کی ترجیحات منتظم نے طے کی ہیں۔', 'Jawab ki tarjeehat muntazim ne tay ki hain.'),
  'Relevant results': ('متعلقہ نتائج', 'Mutaliqa nataij'),
  'Bookmark suggestion': ('بک مارک کی تجویز', 'Bookmark ki tajweez'),
  'Apply bookmark': ('بک مارک محفوظ کریں', 'Bookmark save karein'),
  'Reading insights': ('مطالعے کی تفصیل', 'Mutalae ki tafseel'),
  'Study notes': ('مطالعے کے نوٹس', 'Mutalae ke notes'),
  'Matched line': ('ملنے والی سطر', 'Milnay wali satar'),
  'AI Quran explainer': ('اے آئی قرآن کی وضاحت', 'AI Quran ki wazahat'),
  'AI smart search': ('اے آئی ذہین تلاش', 'AI smart talash'),
  'AI hifz coach': ('اے آئی حفظ کا معاون', 'AI hifz ka muawin'),
  'AI tafsir assistant': ('اے آئی تفسیر کا معاون', 'AI tafsir ka muawin'),
  'AI study notes': ('اے آئی مطالعے کے نوٹس', 'AI mutalae ke notes'),
  'AI translation simplifier': ('اے آئی آسان ترجمہ', 'AI aasaan tarjuma'),
  'Ask current page': ('موجودہ صفحے کے بارے میں پوچھیں', 'Maujooda safhay ke baray mein poochhain'),
  'AI tajweed tutor': ('اے آئی تجوید کا معاون', 'AI tajweed ka muawin'),
  'AI daily lesson': ('اے آئی روزانہ سبق', 'AI rozana sabaq'),
  'AI bookmarks assistant': ('اے آئی بک مارکس کا معاون', 'AI bookmarks ka muawin'),
  'AI voice Q&A': ('اے آئی صوتی سوال جواب', 'AI aawazi sawal jawab'),
  'AI recitation follow': ('اے آئی تلاوت کی پیروی', 'AI tilawat ki pairvi'),
  'Brief': ('مختصر', 'Mukhtasar'),
  'Balanced': ('متوازن', 'Mutawazan'),
  'Detailed': ('تفصیلی', 'Tafseeli'),
  'Simple': ('آسان', 'Aasaan'),
  'Deep': ('گہرا', 'Gehra'),
  'Fast': ('فوری', 'Foran'),
  'Classic': ('روایتی', 'Riwayati'),
  'Emerald': ('زمردی', 'Zamurradi'),
  'Slate': ('سرمئی', 'Surmai'),
  'Translation simplifier': ('آسان ترجمہ', 'Aasaan tarjuma'),
  'Recitation follow mode': ('تلاوت کی پیروی', 'Tilawat ki pairvi'),
  'Explain the current page, ayah, or surah in simple words.': ('موجودہ صفحے، آیت یا سورۃ کی آسان الفاظ میں وضاحت حاصل کریں۔', 'Maujooda safhay, Ayat ya Surah ki aasaan alfaaz mein wazahat hasil karein.'),
  'Find ayahs by theme or meaning without exact wording.': ('اصل الفاظ کے بغیر موضوع یا مفہوم سے آیات تلاش کریں۔', 'Asal alfaaz ke baghair mauzoo ya mafhoom se ayaat talash karein.'),
  'Compare recalled lines and identify weak spots.': ('یاد کی ہوئی سطروں کا موازنہ اور کمزور حصوں کی نشان دہی کریں۔', 'Yaad ki hui satron ka muwazna aur kamzor hisson ki nishandahi karein.'),
  'Get short tafsir, context, and ayah background help.': ('مختصر تفسیر، سیاق و سباق اور آیت کا پس منظر سمجھیں۔', 'Mukhtasar tafsir, siyaq o sabaq aur Ayat ka pasmanzar samjhain.'),
  'Generate study notes, reflection points, and key themes.': ('مطالعے کے نوٹس، غور و فکر کے نکات اور اہم موضوعات بنائیں۔', 'Mutalae ke notes, ghaur o fikr ke nukaat aur aham mauzooat banayen.'),
  'Rewrite difficult translation in simpler language.': ('مشکل ترجمے کو آسان زبان میں سمجھیں۔', 'Mushkil tarjumay ko aasaan zaban mein samjhain.'),
  'Ask any question about the current page.': ('موجودہ صفحے کے بارے میں سوال پوچھیں۔', 'Maujooda safhay ke baray mein sawal poochhain.'),
  'Review likely tajweed focus points on the current page.': ('موجودہ صفحے پر تجوید کے ممکنہ اہم نکات دیکھیں۔', 'Maujooda safhay par tajweed ke mumkin aham nukaat dekhain.'),
  'Create a short daily lesson with one action point.': ('ایک عملی نکتے کے ساتھ روزانہ کا مختصر سبق بنائیں۔', 'Aik amli nuktay ke saath rozana ka mukhtasar sabaq banayen.'),
  'Get a smart bookmark label and folder suggestion.': ('بک مارک کے نام اور فولڈر کی تجویز حاصل کریں۔', 'Bookmark ke naam aur folder ki tajweez hasil karein.'),
  'Use a transcript or typed question for AI Q&A.': ('اے آئی سوال جواب کے لیے تحریری متن یا سوال استعمال کریں۔', 'AI sawal jawab ke liye tehreeri matn ya sawal istemal karein.'),
  'Match a heard phrase to the closest line on the page.': ('سنے ہوئے فقرے کو صفحے کی قریب ترین سطر سے ملائیں۔', 'Sunay huay fiqray ko safhay ki qareeb tareen satar se milayen.'),
  'Explain page': ('صفحہ سمجھائیں', 'Safha samjhayen'),
  'Search ayahs': ('آیات تلاش کریں', 'Ayaat talash karein'),
  'Review memorization': ('حفظ کی جانچ کریں', 'Hifz ki jaanch karein'),
  'Open tafsir assistant': ('تفسیر کا معاون کھولیں', 'Tafsir ka muawin kholain'),
  'Generate notes': ('نوٹس بنائیں', 'Notes banayen'),
  'Simplify translation': ('ترجمہ آسان کریں', 'Tarjuma aasaan karein'),
  'Ask now': ('اب پوچھیں', 'Ab poochhain'),
  'Review tajweed': ('تجوید دیکھیں', 'Tajweed dekhain'),
  'Create lesson': ('سبق بنائیں', 'Sabaq banayen'),
  'Suggest bookmark': ('بک مارک تجویز کریں', 'Bookmark tajweez karein'),
  'Answer question': ('سوال کا جواب دیں', 'Sawal ka jawab dein'),
  'Find current line': ('موجودہ سطر تلاش کریں', 'Maujooda satar talash karein'),
  'Optional focus': ('اختیاری موضوع', 'Ikhtiyari mauzoo'),
  'Theme or topic': ('موضوع', 'Mauzoo'),
  'Paste remembered Arabic lines': ('یاد کی ہوئی عربی سطریں لکھیں', 'Yaad ki hui Arabi satrain likhain'),
  'Ayah or context question': ('آیت یا سیاق و سباق کا سوال', 'Ayat ya siyaq o sabaq ka sawal'),
  'Optional notes focus': ('نوٹس کا اختیاری موضوع', 'Notes ka ikhtiyari mauzoo'),
  'Optional target': ('اختیاری ہدف', 'Ikhtiyari hadaf'),
  'Your question': ('آپ کا سوال', 'Aap ka sawal'),
  'Paste recitation text if available': ('اگر موجود ہو تو تلاوت کا متن لکھیں', 'Agar maujood ho to tilawat ka matn likhain'),
  'Optional daily focus': ('روزانہ کا اختیاری موضوع', 'Rozana ka ikhtiyari mauzoo'),
  'Optional bookmark purpose': ('بک مارک کا اختیاری مقصد', 'Bookmark ka ikhtiyari maqsad'),
  'Paste voice transcript or type question': ('آواز کا تحریری متن یا سوال لکھیں', 'Aawaz ka tehreeri matn ya sawal likhain'),
  'Paste heard phrase': ('سنا ہوا فقرہ لکھیں', 'Suna hua fiqra likhain'),
  'Example: explain the faith theme on this page': ('مثال: اس صفحے پر ایمان کا موضوع سمجھائیں', 'Misal: is safhay par imaan ka mauzoo samjhayen'),
  'Example: patience, prayer, Musa': ('مثال: صبر، نماز، موسیٰ', 'Misal: sabr, namaz, Musa'),
  'Example: اِنَّ الَّذِيۡنَ كَفَرُوۡا سَوَآءٌ عَلَيۡهِمۡ': ('مثال: اِنَّ الَّذِيۡنَ كَفَرُوۡا سَوَآءٌ عَلَيۡهِمۡ', 'Misal: اِنَّ الَّذِيۡنَ كَفَرُوۡا سَوَآءٌ عَلَيۡهِمۡ'),
  'Example: what is the context of this page?': ('مثال: اس صفحے کا سیاق و سباق کیا ہے؟', 'Misal: is safhay ka siyaq o sabaq kya hai?'),
  'Example: class notes for students': ('مثال: طلبہ کے لیے سبق کے نوٹس', 'Misal: talaba ke liye sabaq ke notes'),
  'Example: simple student-friendly wording': ('مثال: طلبہ کے لیے آسان الفاظ', 'Misal: talaba ke liye aasaan alfaaz'),
  'Example: which ayahs are important here?': ('مثال: یہاں کون سی آیات اہم ہیں؟', 'Misal: yahan kaun si ayaat aham hain?'),
  'Example: identify madd and ghunna in this line': ('مثال: اس سطر میں مد اور غنہ کی نشان دہی کریں', 'Misal: is satar mein madd aur ghunna ki nishandahi karein'),
  'Example: a short reflection for today': ('مثال: آج کے لیے غور و فکر کا مختصر نکتہ', 'Misal: aaj ke liye ghaur o fikr ka mukhtasar nukta'),
  'Example: memorization review or dua folder': ('مثال: حفظ کی دہرائی یا دعا کا فولڈر', 'Misal: hifz ki dohrayi ya dua ka folder'),
  'Example: what guidance is in this ayah?': ('مثال: اس آیت میں کیا رہنمائی ہے؟', 'Misal: is Ayat mein kya rehnumai hai?'),
  'Example: والذين يؤمنون بما انزل اليك': ('مثال: والذين يؤمنون بما انزل اليك', 'Misal: والذين يؤمنون بما انزل اليك'),
  'Smart hifz trainer': ('ذہین حفظ کی مشق', 'Smart hifz ki mashq'),
  'Hide lines': ('سطریں چھپائیں', 'Satrain chhupayen'),
  'Show lines': ('سطریں دکھائیں', 'Satrain dikhayen'),
  'Lines hidden': ('سطریں چھپی ہوئی ہیں', 'Satrain chhupi hui hain'),
  'Lines visible': ('سطریں نظر آ رہی ہیں', 'Satrain nazar aa rahi hain'),
  'Reset bars': ('پٹیاں اصل جگہ رکھیں', 'Pattiyan asal jagah rakhain'),
  '{0} movable bars': ('{0} متحرک پٹیاں', '{0} mutaharrik pattiyan'),
  'Six hide bars are ready. Drag any bar to the exact line you want to cover. The same bars also appear on the live reader page.': ('چھ پٹیاں تیار ہیں۔ جس سطر کو چھپانا ہو اس پر پٹی کھینچیں۔ یہی پٹیاں ریڈر کے صفحے پر بھی نظر آئیں گی۔', 'Chhay pattiyan tayyar hain. Jis satar ko chhupana ho us par patti khainchain. Yahi pattiyan reader ke safhay par bhi nazar aayen gi.'),
  'Lines are visible right now. Tap Hide lines to apply the same bars on the preview and the live reader page.': ('ابھی سطریں نظر آ رہی ہیں۔ جھلک اور ریڈر دونوں پر پٹیاں دکھانے کے لیے سطریں چھپائیں دبائیں۔', 'Abhi satrain nazar aa rahi hain. Jhalak aur reader dono par pattiyan dikhanay ke liye Satrain chhupayen dabayen.'),
  'Drag any bar vertically to place it on the exact line you want to cover. Double tap the preview to reset.': ('پٹی اوپر یا نیچے کھینچ کر مطلوبہ سطر پر رکھیں۔ اصل حالت کے لیے جھلک کو دو بار چھوئیں۔', 'Patti oopar ya neechay khainch kar matlooba satar par rakhain. Asal haalat ke liye jhalak ko do baar chhuain.'),
  'Page note': ('صفحے کا نوٹ', 'Safhay ka note'),
  'Add a personal note for this page': ('اس صفحے کے لیے ذاتی نوٹ لکھیں', 'Is safhay ke liye zaati note likhain'),
  'Save note': ('نوٹ محفوظ کریں', 'Note save karein'),
  'Current page actions': ('موجودہ صفحے کے اختیارات', 'Maujooda safhay ke ikhtiyarat'),
  'Daily reading target': ('روزانہ مطالعے کا ہدف', 'Rozana mutalae ka hadaf'),
  'Set your target, then use the khatam plans below to pace your reading.': ('اپنا ہدف طے کریں، پھر مطالعے کی رفتار کے لیے نیچے ختم کے منصوبے استعمال کریں۔', 'Apna hadaf tay karein, phir mutalae ki raftaar ke liye neechay khatam ke mansoobay istemal karein.'),
  'Mushaf markers': ('مصحف کی علامات', 'Mushaf ki alamat'),
  'Surah markers': ('سورۃ کی علامات', 'Surah ki alamat'),
  'Sajdah ayah': ('آیتِ سجدہ', 'Ayat-e-sajdah'),
  'Surah translation': ('سورۃ کا ترجمہ', 'Surah ka tarjuma'),
  'Page translation': ('صفحے کا ترجمہ', 'Safhay ka tarjuma'),
  'Translation drawer': ('ترجمے کا پینل', 'Tarjumay ka panel'),
  'Translation & reflection': ('ترجمہ اور غور و فکر', 'Tarjuma aur ghaur o fikr'),
  'Translation and tafsir - Page {0}': ('ترجمہ اور تفسیر — صفحہ {0}', 'Tarjuma aur tafsir — safha {0}'),
  'Surah overview': ('سورۃ کا تعارف', 'Surah ka taaruf'),
  'Tafsir excerpt': ('تفسیر کا اقتباس', 'Tafsir ka iqtibas'),
  'No translation on this page.': ('اس صفحے پر ترجمہ موجود نہیں ہے۔', 'Is safhay par tarjuma maujood nahin hai.'),
  'Translation is unavailable for this page.': ('اس صفحے کا ترجمہ دستیاب نہیں ہے۔', 'Is safhay ka tarjuma dastiyab nahin hai.'),
  'Translation is unavailable for this selection.': ('اس انتخاب کا ترجمہ دستیاب نہیں ہے۔', 'Is intikhab ka tarjuma dastiyab nahin hai.'),
  'No additional content is available right now.': ('ابھی مزید مواد دستیاب نہیں ہے۔', 'Abhi mazeed mawad dastiyab nahin hai.'),
  'No Mushaf images are available right now.': ('ابھی مصحف کی تصاویر دستیاب نہیں ہیں۔', 'Abhi Mushaf ki tasaveer dastiyab nahin hain.'),
  'Use in reader': ('ریڈر میں استعمال کریں', 'Reader mein istemal karein'),
  'Use {0}': ('{0} استعمال کریں', '{0} istemal karein'),
  '{0} is now active in the reader.': ('ریڈر میں {0} فعال ہو گیا ہے۔', 'Reader mein {0} faal ho gaya hai.'),
  '{0} - Reader page {1}': ('{0} — ریڈر کا صفحہ {1}', '{0} — reader ka safha {1}'),
  'Current reader page {0} in {1}. Switch edition directly from any card below.': ('موجودہ ریڈر صفحہ {0}، نسخہ {1}۔ نیچے کسی کارڈ سے نسخہ تبدیل کریں۔', 'Maujooda reader safha {0}, nuskha {1}. Neechay kisi card se nuskha tabdeel karein.'),
  'Same reference across all editions': ('تمام نسخوں میں ایک ہی حوالہ', 'Tamam nuskhon mein aik hi hawala'),
  "Compare uses each edition's own navigation JSON, so surah and sipara mapping stays aligned with the selected scan.": ('موازنہ ہر نسخے کی اپنی فہرست استعمال کرتا ہے، تاکہ سورۃ اور سپارے کا حوالہ منتخب تصاویر کے مطابق رہے۔', 'Muwazna har nuskhay ki apni fehrist istemal karta hai, taa-ke Surah aur Siparay ka hawala muntakhib tasaveer ke mutabiq rahe.'),
  'Read the Quran scan alongside Kanzul Iman translation and tafsir presentation.': ('قرآن کی اصل تصویر کے ساتھ کنز الایمان کا ترجمہ اور تفسیر پڑھیں۔', 'Quran ki asal tasveer ke saath Kanzul Iman ka tarjuma aur tafsir parhain.'),
  'Bundled Urdu translation for this page is not available yet, but the scanned Kanzul Iman page above remains available for study.': ('اس صفحے کا مقامی اردو ترجمہ ابھی دستیاب نہیں، لیکن اوپر کنز الایمان کی اصل تصویر مطالعے کے لیے موجود ہے۔', 'Is safhay ka maqami Urdu tarjuma abhi dastiyab nahin, lekin oopar Kanzul Iman ki asal tasveer mutalae ke liye maujood hai.'),
  'Reading rhythm': ('مطالعے کا تسلسل', 'Mutalae ka tasalsul'),
  'Last 28 days': ('گزشتہ ۲۸ دن', 'Guzishta 28 din'),
  'Recent pages': ('حالیہ صفحات', 'Haliya safhay'),
  'Today': ('آج', 'Aaj'),
  'Streak': ('مسلسل دن', 'Musalsal din'),
  'Khatam plans': ('ختم کے منصوبے', 'Khatam ke mansoobay'),
  '{0} days: {1} pages/day': ('{0} دن: روزانہ {1} صفحات', '{0} din: rozana {1} safhay'),
  '{0}-day plan: {1} pages/day': ('{0} دن کا منصوبہ: روزانہ {1} صفحات', '{0} din ka mansooba: rozana {1} safhay'),
  'Continue from page {0}.': ('صفحہ {0} سے جاری رکھیں۔', 'Safha {0} se jari rakhain.'),
  'Continue from {0} - Page {1}.': ('{0} — صفحہ {1} سے جاری رکھیں۔', '{0} — safha {1} se jari rakhain.'),
  'Copy page ref': ('صفحے کا حوالہ نقل کریں', 'Safhay ka hawala copy karein'),
  'Copy summary': ('خلاصہ نقل کریں', 'Khulasa copy karein'),
  'Share summary': ('خلاصہ شیئر کریں', 'Khulasa share karein'),
  'Export notes': ('نوٹس ایکسپورٹ کریں', 'Notes export karein'),
  'Export': ('ایکسپورٹ', 'Export'),
  'Notes export failed: {0}': ('نوٹس ایکسپورٹ نہیں ہوئے: {0}', 'Notes export nahin huay: {0}'),
  'Tap anywhere to focus on reading': ('توجہ سے مطالعے کے لیے کہیں بھی چھوئیں', 'Tawajjoh se mutalae ke liye kahin bhi chhuain'),
  'Welcome to Quran Pak 16 Line: Dual Page': ('Quran Pak 16 Line: Dual Page میں خوش آمدید', 'Welcome to Quran Pak 16 Line: Dual Page'),
  'A quick overview of what you can use in the app.': ('ایپ کی سہولتوں کا مختصر تعارف۔', 'App ki sahulaton ka mukhtasar taaruf.'),
  'Skip': ('آگے بڑھیں', 'Aagay barhain'),
  'Start using the app': ('ایپ شروع کریں', 'App shuru karein'),
  'Read your way': ('اپنے انداز سے پڑھیں', 'Apne andaaz se parhain'),
  'Jump anywhere fast': ('فوراً مطلوبہ مقام کھولیں', 'Foran matlooba maqam kholain'),
  'Study and listen': ('مطالعہ کریں اور سنیں', 'Mutala karein aur sunain'),
  'Use AI study tools': ('اے آئی مطالعہ ٹولز استعمال کریں', 'AI mutala tools istemal karein'),
  'Plan, revise, and scale': ('منصوبہ بنائیں اور دہرائیں', 'Mansooba banayen aur dohrayen'),
  'Built for daily use': ('روزانہ استعمال کے لیے', 'Rozana istemal ke liye'),
  'Switch between multiple Mushaf editions, portrait and landscape reading, and paper-style day or night mode.': ('مختلف مصحف نسخے، عمودی یا افقی مطالعہ، اور کاغذی انداز کا دن یا رات موڈ منتخب کریں۔', 'Mukhtalif Mushaf nuskhay, amoodi ya ufuqi mutala, aur kaghazi andaaz ka din ya raat mode chunain.'),
  '10, 13, 14, 15, 16, and 17 line Mushaf support': ('۱۰، ۱۳، ۱۴، ۱۵، ۱۶ اور ۱۷ سطری مصحف', '10, 13, 14, 15, 16 aur 17 satri Mushaf'),
  'Portrait single-page and landscape spread reading': ('عمودی ایک صفحہ اور افقی دو صفحات کا مطالعہ', 'Amoodi aik safha aur ufuqi do safhon ka mutala'),
  'Day mode, night mode, and reading surface controls': ('دن، رات اور صفحے کی ظاہری ترتیبات', 'Din, raat aur safhay ki zahiri settings'),
  'Find what you need quickly from Surah index, Juz index, exact page jump, bookmarks, and page thumbnails.': ('سورۃ یا جزء کی فہرست، صفحہ نمبر، بک مارکس اور جھلکیوں سے مطلوبہ مقام فوراً تلاش کریں۔', 'Surah ya Juz ki fehrist, safha number, bookmarks aur jhalkiyon se matlooba maqam foran talash karein.'),
  'Surah, Juz, Ayah, and text search': ('سورۃ، جزء، آیت اور متن کی تلاش', 'Surah, Juz, Ayat aur matn ki talash'),
  'Go to page and thumbnail preview navigation': ('صفحہ نمبر اور جھلکیوں سے آگے پیچھے جائیں', 'Safha number aur jhalkiyon se aagay peechhay jayen'),
  'Resume reading and saved bookmarks': ('مطالعہ دوبارہ جاری کریں اور بک مارکس کھولیں', 'Mutala dobara jari karein aur bookmarks kholain'),
  'Use audio recitation, insights, Kanzul Iman study mode, and compare editions side by side for deeper study.': ('گہرے مطالعے کے لیے تلاوت، تفصیل، کنز الایمان اور نسخوں کے ساتھ ساتھ موازنے سے فائدہ اٹھائیں۔', 'Gehray mutalae ke liye tilawat, tafseel, Kanzul Iman aur nuskhon ke saath saath muwaznay se faida uthayen.'),
  'Qari selection, play, pause, stop, and repeat': ('قاری منتخب کریں، چلائیں، روکیں اور دہرائیں', 'Qari chunain, chalayen, rokain aur dohrayen'),
  'Insights, notes, favorites, and daily target tracking': ('تفصیل، نوٹس، پسندیدہ صفحات اور روزانہ ہدف', 'Tafseel, notes, pasandeeda safhay aur rozana hadaf'),
  'Compare editions and Kanzul Iman study pages': ('نسخوں کا موازنہ اور کنز الایمان کا مطالعہ', 'Nuskhon ka muwazna aur Kanzul Iman ka mutala'),
  'Open AI Studio for page explanations, study notes, semantic search, memorization review, and quick tafsir help.': ('صفحے کی وضاحت، نوٹس، معنوی تلاش، حفظ کی دہرائی اور تفسیر میں مدد کے لیے اے آئی اسٹوڈیو کھولیں۔', 'Safhay ki wazahat, notes, maanwi talash, hifz ki dohrayi aur tafsir mein madad ke liye AI Studio kholain.'),
  'Explain the current page in simple language': ('موجودہ صفحے کی آسان زبان میں وضاحت', 'Maujooda safhay ki aasaan zaban mein wazahat'),
  'Generate notes, reflections, and teaching points': ('نوٹس، غور و فکر اور تدریسی نکات بنائیں', 'Notes, ghaur o fikr aur tadreesi nukaat banayen'),
  'Use AI smart search, hifz coach, and tajweed guidance': ('اے آئی تلاش، حفظ کے معاون اور تجوید کی رہنمائی سے مدد لیں', 'AI talash, hifz ke muawin aur tajweed ki rehnumai se madad lain'),
  'Use the new plans hub for reading goals, hifz revision, accessibility, and backup-ready sync settings.': ('مطالعے کے اہداف، حفظ کی دہرائی، آسان استعمال اور بیک اپ کی ترتیبات کے لیے منصوبوں کا مرکز استعمال کریں۔', 'Mutalae ke ahdaf, hifz ki dohrayi, aasaan istemal aur backup ki settings ke liye mansoobon ka markaz istemal karein.'),
  'Reading plans for steady flow, Ramadan, 30-day khatam, and custom goals': ('باقاعدہ مطالعہ، رمضان، ۳۰ دن کے ختم اور ذاتی اہداف کے منصوبے', 'Baqaida mutala, Ramadan, 30 din ke khatam aur zaati ahdaf ke mansoobay'),
  'Weak-page hifz tracking and quick revision queue': ('کمزور صفحات کی نشان دہی اور فوری دہرائی', 'Kamzor safhon ki nishandahi aur foran dohrayi'),
  'AI depth modes, larger text, and backup export': ('اے آئی کی تفصیل، بڑے حروف اور بیک اپ ایکسپورٹ', 'AI ki tafseel, baray huroof aur backup export'),
  'Track streaks, continue from your last page, and keep everything ready from the home menu.': ('مسلسل مطالعے کے دن دیکھیں، آخری صفحے سے جاری رکھیں اور ہوم مینیو سے سہولتیں کھولیں۔', 'Musalsal mutalae ke din dekhain, aakhri safhay se jari rakhain aur home menu se sahulatain kholain.'),
  'Daily target and khatam progress': ('روزانہ ہدف اور ختم کی پیش رفت', 'Rozana hadaf aur khatam ki paish raft'),
  'Reader dashboard and quick access tools': ('ریڈر ڈیش بورڈ اور فوری رسائی کے ٹولز', 'Reader dashboard aur foran rasai ke tools'),
  'Optimized reader flow for fast opening and smooth navigation': ('تیزی سے کھلنے اور آسان مطالعے کا انداز', 'Tezi se khulnay aur aasaan mutalae ka andaaz'),
  'Assalamu Alaikum': ('السلام علیکم', 'Assalamu Alaikum'),
  'YOUR PERSONAL MUSHAF': ('آپ کا ذاتی مصحف', 'AAP KA ZAATI MUSHAF'),
  'READ · REFLECT · RETURN': ('پڑھیں · غور کریں · لوٹیں', 'PARHAIN · GHAUR KAREIN · WAPAS AAYEN'),
  'LIBRARY': ('کتب خانہ', 'KUTUB KHANA'),
  'A quiet moment.\nA lasting connection.': ('سکون کا ایک لمحہ۔\nہمیشہ کا تعلق۔', 'Sukoon ka aik lamha.\nHamesha ka talluq.'),
  'A little, every day.': ('روزانہ تھوڑا سا۔', 'Rozana thora sa.'),
  'A steady practice.': ('مستقل مطالعہ۔', 'Mustaqil mutala.'),
  'Choose your Mushaf': ('اپنا مصحف منتخب کریں', 'Apna Mushaf chunain'),
  'Continue your reading': ('اپنا مطالعہ جاری رکھیں', 'Apna mutala jari rakhain'),
  'Resume Reading': ('مطالعہ جاری رکھیں', 'Mutala jari rakhain'),
  'Save a place. Listen. Study a little deeper.': ('مقام محفوظ کریں۔ سنیں۔ مزید گہرائی سے مطالعہ کریں۔', 'Maqam save karein. Sunain. Mazeed gehrayi se mutala karein.'),
  'Your reading companions': ('آپ کے مطالعے کے ساتھی', 'Aap ke mutalae ke saathi'),
  'Small steps make a beautiful habit.': ('چھوٹے قدم ایک خوب صورت عادت بناتے ہیں۔', 'Chhotay qadam aik khoobsurat aadat banatay hain.'),
  "Today's rhythm": ('آج کا تسلسل', 'Aaj ka tasalsul'),
  ' / {0} pages': (' / {0} صفحات', ' / {0} safhay'),
  '{0} {1} of consistency': ('{0} {1} کا تسلسل', '{0} {1} ka tasalsul'),
  'day': ('دن', 'din'),
  'days': ('دن', 'din'),
  'Saved': ('محفوظ', 'Mehfooz'),
  'Your reading at a glance': ('آپ کے مطالعے کی ایک جھلک', 'Aap ke mutalae ki aik jhalak'),
  'View reading dashboard': ('مطالعے کا ڈیش بورڈ دیکھیں', 'Mutalae ka dashboard dekhain'),
  'Quran Reader': ('قرآن ریڈر', 'Quran Reader'),
  'Surah Index': ('سورۃ کی فہرست', 'Surah ki fehrist'),
  'Juz Index': ('اجزاء کی فہرست', 'Ajza ki fehrist'),
  'Juz': ('جزء', 'Juz'),
  'Go to page': ('صفحہ کھولیں', 'Safha kholain'),
  'Page Thumbnails': ('صفحات کی جھلکیاں', 'Safhon ki jhalkiyan'),
  'Kanzul Iman Study': ('کنز الایمان کا مطالعہ', 'Kanzul Iman ka mutala'),
  'Plans & Hifz': ('منصوبے اور حفظ', 'Mansoobay aur Hifz'),
  'Asset Packs': ('اثاثہ پیکس', 'Asset Packs'),
  'Manage packs': ('پیکس کی ترتیب', 'Packs ki tarteeb'),
  'Announcements': ('اعلانات', 'Elanaat'),
  'Preview of your original Mushaf page': ('آپ کے اصل مصحف کے صفحے کی جھلک', 'Aap ke asal Mushaf ke safhay ki jhalak'),
  'Find your place visually': ('جھلک سے اپنا مقام تلاش کریں', 'Jhalak se apna maqam talash karein'),
  'Pick up exactly where you want': ('اپنا مطلوبہ مقام کھولیں', 'Apna matlooba maqam kholain'),
  'Return to a meaningful place': ('محفوظ مقام پر واپس جائیں', 'Mehfooz maqam par wapas jayen'),
  'Listen with your favourite qari': ('اپنے پسندیدہ قاری کی تلاوت سنیں', 'Apne pasandeeda qari ki tilawat sunain'),
  'Read with a deeper understanding': ('زیادہ سمجھ کے ساتھ پڑھیں', 'Zyada samajh ke saath parhain'),
  'Study Mushaf pages side by side': ('مصحف کے صفحات ساتھ رکھ کر پڑھیں', 'Mushaf ke safhay saath rakh kar parhain'),
  'Translation, notes and reflection': ('ترجمہ، نوٹس اور غور و فکر', 'Tarjuma, notes aur ghaur o fikr'),
  'Explore your study questions': ('اپنے مطالعے کے سوالات پوچھیں', 'Apne mutalae ke sawalat poochhain'),
  'Build a steady reading habit': ('مطالعے کی مستقل عادت بنائیں', 'Mutalae ki mustaqil aadat banayen'),
  'Keep your Mushaf within reach': ('اپنا مصحف پاس رکھیں', 'Apna Mushaf paas rakhain'),
  'Make your reading space your own': ('مطالعے کی جگہ اپنے مطابق بنائیں', 'Mutalae ki jagah apne mutabiq banayen'),
  'Reading settings': ('مطالعے کی ترتیبات', 'Mutalae ki settings'),
  'Use dark app theme': ('ایپ کی گہری تھیم استعمال کریں', 'App ki gehri theme istemal karein'),
  'Use light app theme': ('ایپ کی روشن تھیم استعمال کریں', 'App ki roshan theme istemal karein'),
  'Use dark Quran page': ('قرآن کا گہرا صفحہ دکھائیں', 'Quran ka gehra safha dikhayen'),
  'Use light Quran page': ('قرآن کا روشن صفحہ دکھائیں', 'Quran ka roshan safha dikhayen'),
  'Offline Quran packs': ('آف لائن قرآن پیکس', 'Offline Quran packs'),
  'Download extra editions once, then read them without internet.': ('دوسرے نسخے ایک بار ڈاؤن لوڈ کریں، پھر انٹرنیٹ کے بغیر پڑھیں۔', 'Doosray nuskhay aik baar download karein, phir internet ke baghair parhain.'),
  '{0} downloaded edition(s) are stored on this device.': ('اس ڈیوائس پر {0} ڈاؤن لوڈ شدہ نسخے محفوظ ہیں۔', 'Is device par {0} download shuda nuskhay mehfooz hain.'),
  'Download': ('ڈاؤن لوڈ', 'Download'),
  'Downloading {0} ({1}%)': ('{0} ڈاؤن لوڈ ہو رہا ہے ({1}٪)', '{0} download ho raha hai ({1}%)'),
  'Downloading {0}%': ('ڈاؤن لوڈ ہو رہا ہے {0}٪', 'Download ho raha hai {0}%'),
  'Paused': ('عارضی طور پر رکا ہوا', 'Aarzi taur par ruka hua'),
  'Ready': ('تیار', 'Tayyar'),
  'Not downloaded': ('ڈاؤن لوڈ نہیں ہوا', 'Download nahin hua'),
  'Restart': ('شروع سے چلائیں', 'Shuru se chalayen'),
  'Resume': ('جاری رکھیں', 'Jari rakhain'),
  'Verifying & extracting': ('تصدیق اور فائلیں کھولی جا رہی ہیں', 'Tasdeeq aur files kholi ja rahi hain'),
  'Saving offline pack': ('آف لائن پیک محفوظ ہو رہا ہے', 'Offline pack save ho raha hai'),
  'Downloads are running': ('ڈاؤن لوڈ جاری ہیں', 'Downloads jari hain'),
  'Cancel all': ('سب منسوخ کریں', 'Sab mansookh karein'),
  'Download another edition?': ('ایک اور نسخہ ڈاؤن لوڈ کریں؟', 'Aik aur nuskha download karein?'),
  'Do you want to start downloading {0} too?': ('کیا آپ {0} بھی ڈاؤن لوڈ کرنا چاہتے ہیں؟', 'Kya aap {0} bhi download karna chahtay hain?'),
  '{0} is already downloading. ': ('{0} پہلے ہی ڈاؤن لوڈ ہو رہا ہے۔ ', '{0} pehle hi download ho raha hai. '),
  'Download next': ('اگلا ڈاؤن لوڈ کریں', 'Agla download karein'),
  '{0} is ready offline.': ('{0} آف لائن تیار ہے۔', '{0} offline tayyar hai.'),
  '{0} is ready offline. {1} more pack(s) can be downloaded.': ('{0} آف لائن تیار ہے۔ مزید {1} پیکس ڈاؤن لوڈ ہو سکتے ہیں۔', '{0} offline tayyar hai. Mazeed {1} packs download ho saktay hain.'),
  'Delete pack': ('پیک ہٹائیں', 'Pack hatayen'),
  '{0} pack deleted.': ('{0} پیک ہٹا دیا گیا۔', '{0} pack hata diya gaya.'),
  'Delete failed: {0}': ('ہٹایا نہیں جا سکا: {0}', 'Hataya nahin ja saka: {0}'),
  'Storage & downloads': ('اسٹوریج اور ڈاؤن لوڈز', 'Storage aur downloads'),
  'Checking storage…': ('اسٹوریج کی جانچ ہو رہی ہے…', 'Storage ki jaanch ho rahi hai…'),
  'Device space available: {size}': ('ڈیوائس پر دستیاب جگہ: {size}', 'Device par dastiyab jagah: {size}'),
  'Browser storage available: about {size}': ('براؤزر میں تقریباً دستیاب جگہ: {size}', 'Browser mein taqreeban dastiyab jagah: {size}'),
  'Available space could not be measured.': ('دستیاب جگہ معلوم نہیں ہو سکی۔', 'Dastiyab jagah maloom nahin ho saki.'),
  'Downloaded files: {size}': ('ڈاؤن لوڈ شدہ فائلیں: {size}', 'Download shuda files: {size}'),
  'Paused data: {size}': ('رکے ہوئے ڈاؤن لوڈ کا ڈیٹا: {size}', 'Rukay huay download ka data: {size}'),
  'Browser storage is an estimate and may be cleared by the browser.': ('براؤزر کی جگہ کا اندازہ ہے؛ براؤزر یہ ڈیٹا ہٹا سکتا ہے۔', 'Browser ki jagah ka andaza hai; browser yeh data hata sakta hai.'),
  'Wi-Fi-only downloads': ('صرف وائی فائی پر ڈاؤن لوڈ', 'Sirf Wi-Fi par download'),
  'Pause edition downloads when Wi-Fi disconnects.': ('وائی فائی بند ہونے پر نسخوں کا ڈاؤن لوڈ روکیں۔', 'Wi-Fi band honay par nuskhon ka download rokain.'),
  'Wi-Fi detection is available in the mobile app.': ('وائی فائی کی جانچ موبائل ایپ میں دستیاب ہے۔', 'Wi-Fi ki jaanch mobile app mein dastiyab hai.'),
  'Unable to save download setting.': ('ڈاؤن لوڈ کی ترتیب محفوظ نہیں ہو سکی۔', 'Download ki setting save nahin ho saki.'),
  'Unable to remove partial download.': ('نامکمل ڈاؤن لوڈ ہٹایا نہیں جا سکا۔', 'Namukammal download hataya nahin ja saka.'),
  'Please connect to Wi-Fi and try again.': ('وائی فائی سے جڑ کر دوبارہ کوشش کریں۔', 'Wi-Fi se jur kar dobara koshish karein.'),
  'Wi-Fi-only downloads are enabled. Connect to Wi-Fi to continue.': ('صرف وائی فائی پر ڈاؤن لوڈ فعال ہیں۔ جاری رکھنے کے لیے وائی فائی سے جڑیں۔', 'Sirf Wi-Fi par download faal hain. Jari rakhnay ke liye Wi-Fi se jurain.'),
  'Download paused. Saved data is kept for resume.': ('ڈاؤن لوڈ روک دیا گیا۔ جاری رکھنے کے لیے ڈیٹا محفوظ ہے۔', 'Download rok diya gaya. Jari rakhnay ke liye data mehfooz hai.'),
  'Download cancelled.': ('ڈاؤن لوڈ منسوخ ہو گیا۔', 'Download mansookh ho gaya.'),
  'Download failed. Please try again.': ('ڈاؤن لوڈ ناکام ہو گیا۔ دوبارہ کوشش کریں۔', 'Download nakaam ho gaya. Dobara koshish karein.'),
  'Storage is full or unavailable. Free some space and try again.': ('اسٹوریج بھر گئی ہے یا دستیاب نہیں۔ کچھ جگہ خالی کرکے دوبارہ کوشش کریں۔', 'Storage bhar gayi hai ya dastiyab nahin. Kuch jagah khaali kar ke dobara koshish karein.'),
  'Download at least one more Quran edition to compare pages.': ('صفحات کے موازنے کے لیے کم از کم ایک اور نسخہ ڈاؤن لوڈ کریں۔', 'Safhon ke muwaznay ke liye kam az kam aik aur nuskha download karein.'),
  'Download the Kanzul Iman pack first to open Kanzul study mode.': ('کنز الایمان کے مطالعے کے لیے پہلے اس کا پیک ڈاؤن لوڈ کریں۔', 'Kanzul Iman ke mutalae ke liye pehle us ka pack download karein.'),
  'This page file is missing': ('اس صفحے کی فائل موجود نہیں ہے', 'Is safhay ki file maujood nahin hai'),
  'Unable to load this page': ('یہ صفحہ لوڈ نہیں ہو سکا', 'Yeh safha load nahin ho saka'),
  'Quran page does not have an image source.': ('قرآن کے صفحے کی تصویر کا ذریعہ موجود نہیں ہے۔', 'Quran ke safhay ki tasveer ka zariya maujood nahin hai.'),
  'Download this Quran edition again from Asset Packs to restore the offline pages.': ('آف لائن صفحات بحال کرنے کے لیے اثاثہ پیکس سے یہ نسخہ دوبارہ ڈاؤن لوڈ کریں۔', 'Offline safhay bahaal karnay ke liye Asset Packs se yeh nuskha dobara download karein.'),
  'You may be offline or the server may be unreachable. Connect to the internet, or download this edition from Asset Packs.': ('انٹرنیٹ یا سرور دستیاب نہیں ہو سکتا۔ انٹرنیٹ سے جڑیں یا اثاثہ پیکس سے یہ نسخہ ڈاؤن لوڈ کریں۔', 'Internet ya server dastiyab nahin ho sakta. Internet se jurain ya Asset Packs se yeh nuskha download karein.'),
  'Audio took too long to load. Try again.': ('آڈیو لوڈ ہونے میں زیادہ وقت لگا۔ دوبارہ کوشش کریں۔', 'Audio load honay mein zyada waqt laga. Dobara koshish karein.'),
  'Check your internet connection and try again.': ('اپنا انٹرنیٹ چیک کرکے دوبارہ کوشش کریں۔', 'Apna internet check kar ke dobara koshish karein.'),
  'This audio feature is unavailable on this device.': ('اس ڈیوائس پر یہ آڈیو سہولت دستیاب نہیں ہے۔', 'Is device par yeh audio sahulat dastiyab nahin hai.'),
  'Unable to play or download this recitation. Try again or choose another Qari.': ('یہ تلاوت چلائی یا ڈاؤن لوڈ نہیں کی جا سکی۔ دوبارہ کوشش کریں یا دوسرا قاری منتخب کریں۔', 'Yeh tilawat chalayi ya download nahin ki ja saki. Dobara koshish karein ya doosra qari chunain.'),
  'No Surah selected': ('کوئی سورۃ منتخب نہیں ہے', 'Koi Surah muntakhib nahin hai'),
  'Select reciter': ('قاری منتخب کریں', 'Qari chunain'),
  'Go back': ('پیچھے جائیں', 'Peechhay jayen'),
  'Move forward': ('آگے جائیں', 'Aagay jayen'),
  'Read Quran': ('قرآن پڑھیں', 'Quran parhain'),
  'The Holy Quran': ('قرآن مجید', 'Quran Majeed'),
  'Quran only': ('صرف قرآن', 'Sirf Quran'),
  'Arabic text': ('عربی متن', 'Arabi matn'),
  'Find an ayah': ('آیت تلاش کریں', 'Ayat talash karein'),
  'Unable to load surah search.': ('سورۃ کی تلاش لوڈ نہیں ہو سکی۔', 'Surah ki talash load nahin ho saki.'),
  'Unable to load sipara search.': ('سپارے کی تلاش لوڈ نہیں ہو سکی۔', 'Siparay ki talash load nahin ho saki.'),
  'Enter a page from 1 to {0}.': ('۱ سے {0} کے درمیان صفحہ نمبر لکھیں۔', '1 se {0} ke darmiyan safha number likhain.'),
  'YOUR READING JOURNEY': ('آپ کے مطالعے کا سفر', 'AAP KE MUTALAE KA SAFAR'),
  'Set a comfortable pace, strengthen your memorization, and keep your reading close.': ('آسان رفتار طے کریں، حفظ مضبوط کریں اور مطالعے سے جڑے رہیں۔', 'Aasaan raftaar tay karein, hifz mazboot karein aur mutalae se juray rakhain.'),
  'Reading plan': ('مطالعے کا منصوبہ', 'Mutalae ka mansooba'),
  'Choose a reading goal and keep a clear daily pace.': ('مطالعے کا ہدف منتخب کریں اور روزانہ کی رفتار طے کریں۔', 'Mutalae ka hadaf chunain aur rozana ki raftaar tay karein.'),
  'Custom target days': ('اپنی مرضی کے دن', 'Apni marzi ke din'),
  'Custom pages per day': ('روزانہ اپنی مرضی کے صفحات', 'Rozana apni marzi ke safhay'),
  'Hifz planner': ('حفظ کا منصوبہ', 'Hifz ka mansooba'),
  'Track weak pages, schedule revision, and jump back into review quickly.': ('کمزور صفحات نشان زد کریں، دہرائی طے کریں اور جلدی دوبارہ پڑھیں۔', 'Kamzor safhay nishan zad karein, dohrayi tay karein aur jaldi dobara parhain.'),
  'Mark current as weak': ('موجودہ صفحہ کمزور نشان زد کریں', 'Maujooda safha kamzor nishan zad karein'),
  'Mark current as steady': ('موجودہ صفحہ متوسط نشان زد کریں', 'Maujooda safha darmiyani nishan zad karein'),
  'Mark current as strong': ('موجودہ صفحہ مضبوط نشان زد کریں', 'Maujooda safha mazboot nishan zad karein'),
  'Clear current': ('موجودہ نشان ہٹائیں', 'Maujooda nishan hatayen'),
  'Accessibility & sync': ('آسان استعمال اور سنک', 'Aasaan istemal aur sync'),
  'Larger text mode': ('بڑے حروف کا موڈ', 'Baray huroof ka mode'),
  'Increase app text size slightly.': ('ایپ کے حروف کچھ بڑے کریں۔', 'App ke huroof kuch baray karein.'),
  'High contrast mode': ('واضح رنگوں کا موڈ', 'Wazeh rangon ka mode'),
  'Stronger borders and clearer contrast.': ('نمایاں کنارے اور واضح رنگ۔', 'Numayan kinaray aur wazeh rang.'),
  'Reduced motion': ('کم حرکت', 'Kam harkat'),
  'Prepare the app for lighter transitions.': ('ایپ کی حرکت اور منتقلی ہلکی رکھیں۔', 'App ki harkat aur muntaqili halki rakhain.'),
  'Tajweed mode': ('تجوید موڈ', 'Tajweed mode'),
  'Keep tajweed-ready reading mode enabled.': ('تجوید کے لیے تیار مطالعہ موڈ فعال رکھیں۔', 'Tajweed ke liye tayyar mutala mode faal rakhain.'),
  'Recitation sync': ('تلاوت کی ہم آہنگی', 'Tilawat ki hum aahangi'),
  'Follow timed ayahs during recitation when timing data is available.': ('وقت کا ڈیٹا دستیاب ہو تو تلاوت کے ساتھ آیات کی پیروی کریں۔', 'Waqt ka data dastiyab ho to tilawat ke saath ayaat ki pairvi karein.'),
  'Backup JSON': ('بیک اپ جے سون', 'Backup JSON'),
  'Export backup JSON': ('بیک اپ جے سون ایکسپورٹ کریں', 'Backup JSON export karein'),
  'Restore backup': ('بیک اپ بحال کریں', 'Backup bahaal karein'),
  'Restore backup JSON': ('بیک اپ جے سون بحال کریں', 'Backup JSON bahaal karein'),
  'Restore reader backup': ('ریڈر کا بیک اپ بحال کریں', 'Reader ka backup bahaal karein'),
  'Bookmarks, notes, reading plans and hifz tracking.': ('بک مارکس، نوٹس، مطالعے کے منصوبے اور حفظ کی تفصیل۔', 'Bookmarks, notes, mutalae ke mansoobay aur hifz ki tafseel.'),
  'Paste your exported backup JSON. Restoring replaces your reader data. Export a backup first if you want to keep the current data.': ('ایکسپورٹ شدہ بیک اپ جے سون یہاں پیسٹ کریں۔ بحالی موجودہ ریڈر ڈیٹا بدل دیتی ہے۔ موجودہ ڈیٹا رکھنے کے لیے پہلے بیک اپ ایکسپورٹ کریں۔', 'Export shuda backup JSON yahan paste karein. Bahaali maujooda reader data badal deti hai. Maujooda data rakhnay ke liye pehle backup export karein.'),
  'Reader backup restored.': ('ریڈر کا بیک اپ بحال ہو گیا۔', 'Reader ka backup bahaal ho gaya.'),
  'No bookmarks added yet.': ('ابھی بک مارک شامل نہیں کیا گیا۔', 'Abhi bookmark shamil nahin kiya gaya.'),
  'No favorite pages yet.': ('ابھی کوئی پسندیدہ صفحہ نہیں ہے۔', 'Abhi koi pasandeeda safha nahin hai.'),
  'No pages in this folder yet.': ('ابھی اس فولڈر میں کوئی صفحہ نہیں ہے۔', 'Abhi is folder mein koi safha nahin hai.'),
  'Current page reference copied.': ('موجودہ صفحے کا حوالہ نقل ہو گیا۔', 'Maujooda safhay ka hawala copy ho gaya.'),
  'Reading summary copied.': ('مطالعے کا خلاصہ نقل ہو گیا۔', 'Mutalae ka khulasa copy ho gaya.'),
  'Mushaf Reader summary': ('مصحف ریڈر کا خلاصہ', 'Mushaf Reader ka khulasa'),
  'Mushaf Reader Export': ('مصحف ریڈر ایکسپورٹ', 'Mushaf Reader export'),
  'Mushaf Reader export': ('مصحف ریڈر ایکسپورٹ', 'Mushaf Reader export'),
  'Quran Pak 16 Line: Dual Page backup': ('Quran Pak 16 Line: Dual Page بیک اپ', 'Quran Pak 16 Line: Dual Page backup'),
  'Published edition': ('شائع شدہ نسخہ', 'Shaya shuda nuskha'),
  'Admin-published Quran edition': ('منتظم کا شائع کردہ قرآن نسخہ', 'Muntazim ka shaya kardah Quran nuskha'),
  'A Quran edition published by your administrator.': ('آپ کے منتظم کا شائع کردہ قرآن نسخہ۔', 'Aap ke muntazim ka shaya kardah Quran nuskha.'),
  'Pak Company': ('پاک کمپنی', 'Pak Company'),
  'Qudrat Ullah Company': ('قدرت اللہ کمپنی', 'Qudrat Ullah Company'),
  'Taj Company': ('تاج کمپنی', 'Taj Company'),
  'South Asia large-print use': ('جنوبی ایشیا کا بڑے حروف والا نسخہ', 'Junoobi Asia ka baray huroof wala nuskha'),
  'Pakistan and India': ('پاکستان اور بھارت', 'Pakistan aur Bharat'),
  'Pak print readers': ('پاک کمپنی کے قارئین', 'Pak Company ke qareen'),
  'Pakistan hifz and daily tilawat': ('پاکستان میں حفظ اور روزانہ تلاوت', 'Pakistan mein hifz aur rozana tilawat'),
  'Pakistan, India, Bangladesh': ('پاکستان، بھارت، بنگلہ دیش', 'Pakistan, Bharat, Bangladesh'),
  'South Asia decorative print': ('جنوبی ایشیا کا آرائشی نسخہ', 'Junoobi Asia ka aaraishi nuskha'),
  'Urdu study and tafsir readers': ('اردو مطالعے اور تفسیر کے قارئین', 'Urdu mutalae aur tafsir ke qareen'),
  'Large script reading': ('بڑے حروف میں مطالعہ', 'Baray huroof mein mutala'),
  'Compact page memory': ('مختصر صفحے کے ساتھ حفظ', 'Mukhtasar safhay ke saath hifz'),
  'Balanced print density': ('متوازن طباعت', 'Mutawazan tabaat'),
  'Hifz and common Pakistani layout': ('حفظ اور عام پاکستانی ترتیب', 'Hifz aur aam Pakistani tarteeb'),
  'Taj-style Mushaf experience': ('تاج طرز کا مصحف', 'Taj tarz ka Mushaf'),
  'Dense scan comparison': ('گنجان نسخے کا موازنہ', 'Gunjaan nuskhay ka muwazna'),
  'Translation and tafsir study': ('ترجمے اور تفسیر کا مطالعہ', 'Tarjumay aur tafsir ka mutala'),
  'Quran reading': ('قرآن کا مطالعہ', 'Quran ka mutala'),
  'Large-script Pakistani scan with fewer lines per page for easier single-page reading.': ('ایک صفحہ آسانی سے پڑھنے کے لیے کم سطروں اور بڑے حروف والا پاکستانی نسخہ۔', 'Aik safha aasani se parhnay ke liye kam satron aur baray huroof wala Pakistani nuskha.'),
  'Compact 13-line Pakistani print often used where a lighter page count and tighter layout is preferred.': ('۱۳ سطری مختصر پاکستانی طباعت، کم صفحات اور مختصر ترتیب پسند کرنے والوں کے لیے۔', '13 satri mukhtasar Pakistani tabaat, kam safhay aur mukhtasar tarteeb pasand karnay walon ke liye.'),
  'A balanced Pak-company layout sitting between compact and standard hifz-oriented prints.': ('پاک کمپنی کی متوازن ترتیب، مختصر اور عام حفظ والے نسخوں کے درمیان۔', 'Pak Company ki mutawazan tarteeb, mukhtasar aur aam hifz walay nuskhon ke darmiyan.'),
  'A very common Pakistani Mushaf layout, especially familiar to many huffaz and madrasa readers.': ('پاکستان کی معروف مصحف ترتیب جو بہت سے حفاظ اور مدارس کے قارئین استعمال کرتے ہیں۔', 'Pakistan ki maroof Mushaf tarteeb jo bohat se huffaz aur madaris ke qareen istemal kartay hain.'),
  'The Taj-style 16-line experience, widely recognized across South Asia for physical Mushaf reading.': ('تاج طرز کا ۱۶ سطری مصحف، جو جنوبی ایشیا میں عام مطالعے کے لیے معروف ہے۔', 'Taj tarz ka 16 satri Mushaf, jo Junoobi Asia mein aam mutalae ke liye maroof hai.'),
  'A denser decorative print style that is useful for edition comparison and visual research.': ('گنجان آرائشی طباعت، نسخوں کے موازنے اور بصری تحقیق کے لیے۔', 'Gunjaan aaraishi tabaat, nuskhon ke muwaznay aur basri tehqeeq ke liye.'),
  'An Urdu translation and tafsir presentation built for reflective study, not just page memorization.': ('اردو ترجمے اور تفسیر کی پیش کش جو غور و فکر کے ساتھ مطالعے میں مدد دیتی ہے۔', 'Urdu tarjumay aur tafsir ki paishkash jo ghaur o fikr ke saath mutalae mein madad deti hai.'),
  'Backup export failed: {0}': ('بیک اپ ایکسپورٹ نہیں ہوا: {0}', 'Backup export nahin hua: {0}'),
  '{0} hifz pages': ('حفظ کے {0} صفحات', 'Hifz ke {0} safhay'),
  '{0}/{1}: {2} reading event(s)': ('{0}/{1}: مطالعے کے {2} مواقع', '{0}/{1}: mutalae ke {2} mawaqay'),
  'Steady flow': ('باقاعدہ مطالعہ', 'Baqaida mutala'),
  'Ramadan khatam': ('رمضان کا ختم', 'Ramadan ka khatam'),
  '30-day khatam': ('۳۰ دن کا ختم', '30 din ka khatam'),
  'Hifz revision': ('حفظ کی دہرائی', 'Hifz ki dohrayi'),
  'Custom goal': ('ذاتی ہدف', 'Zaati hadaf'),
  'Balanced reading pace for daily consistency.': ('روزانہ کے تسلسل کے لیے متوازن رفتار۔', 'Rozana ke tasalsul ke liye mutawazan raftaar.'),
  'Daily schedule for a Ramadan khatam rhythm.': ('رمضان کے ختم کے لیے روزانہ کا نظام۔', 'Ramadan ke khatam ke liye rozana ka nizam.'),
  'Finish the Quran in 30 days with a clear target.': ('واضح ہدف کے ساتھ ۳۰ دن میں قرآن مکمل کریں۔', 'Wazeh hadaf ke saath 30 din mein Quran mukammal karein.'),
  'Focus on memorization review and weak pages.': ('حفظ کی دہرائی اور کمزور صفحات پر توجہ دیں۔', 'Hifz ki dohrayi aur kamzor safhon par tawajjoh dein.'),
  'Set your own timeline and pages-per-day target.': ('اپنی مدت اور روزانہ صفحات کا ہدف طے کریں۔', 'Apni muddat aur rozana safhon ka hadaf tay karein.'),
  'Needs review': ('دہرائی درکار', 'Dohrayi darkar'),
  'Steady': ('متوسط', 'Darmiyani'),
  'Strong': ('مضبوط', 'Mazboot'),
  'Local only': ('صرف اس ڈیوائس پر', 'Sirf is device par'),
  'Backup export': ('بیک اپ ایکسپورٹ', 'Backup export'),
  'Cloud-ready': ('کلاؤڈ کے لیے تیار', 'Cloud ke liye tayyar'),
  'Downloading': ('ڈاؤن لوڈ جاری ہے', 'Download jari hai'),
  'Admin-managed': ('منتظم کے زیر انتظام', 'Muntazim ke zer e intizam'),
  'Pack-ready': ('پیک کے لیے تیار', 'Pack ke liye tayyar'),
  'Keep bookmarks, notes, and progress only on this device.': ('بک مارکس، نوٹس اور پیش رفت صرف اسی ڈیوائس پر رکھیں۔', 'Bookmarks, notes aur paish raft sirf isi device par rakhain.'),
  'Use export files as a manual backup between devices.': ('ڈیوائسز کے درمیان دستی بیک اپ کے لیے ایکسپورٹ فائلیں استعمال کریں۔', 'Devices ke darmiyan dasti backup ke liye export files istemal karein.'),
  'Push and pull bookmarks, notes, progress, and hifz data through the admin backend.': ('ایڈمن سرور کے ذریعے بک مارکس، نوٹس، پیش رفت اور حفظ کا ڈیٹا بھیجیں یا حاصل کریں۔', 'Admin server ke zariye bookmarks, notes, paish raft aur hifz ka data bhejain ya hasil karein.'),
  'Surah reference unavailable for this scan': ('اس تصویر کے لیے سورۃ کا حوالہ دستیاب نہیں', 'Is tasveer ke liye Surah ka hawala dastiyab nahin'),
  'Surah {0} • full Surah study': ('سورۃ {0} • مکمل سورۃ کا مطالعہ', 'Surah {0} • mukammal Surah ka mutala'),
  'Canonical page {0}': ('معیاری صفحہ {0}', 'Mayari safha {0}'),
  'Scanned pages use Surah-level study. Exact verse-to-scan-page alignment is unavailable.': ('تصویری صفحات میں سورۃ کی سطح پر مطالعہ ہوتا ہے۔ آیت اور تصویر کے صفحے کی بالکل درست مطابقت دستیاب نہیں۔', 'Tasveeri safhon mein Surah ki satah par mutala hota hai. Ayat aur tasveer ke safhay ki bilkul durust mutabiqat dastiyab nahin.'),
  'Download paused. Resume to continue from the saved data.': ('ڈاؤن لوڈ رکا ہوا ہے۔ محفوظ ڈیٹا سے جاری رکھنے کے لیے دوبارہ چلائیں۔', 'Download ruka hua hai. Mehfooz data se jari rakhnay ke liye dobara chalayen.'),
  'Download paused. This server requires a fresh transfer when resumed.': ('ڈاؤن لوڈ رکا ہوا ہے۔ یہ سرور دوبارہ چلانے پر شروع سے ڈاؤن لوڈ کرتا ہے۔', 'Download ruka hua hai. Yeh server dobara chalanay par shuru se download karta hai.'),
  'Not available': ('دستیاب نہیں', 'Dastiyab nahin'),
  '{0}. This edition is bundled with the app and always available offline.': ('{0}۔ یہ نسخہ ایپ میں شامل ہے اور ہمیشہ آف لائن دستیاب ہے۔', '{0}. Yeh nuskha app mein shamil hai aur hamesha offline dastiyab hai.'),
  '{0}. Downloading {1} for offline use ({2}%).': ('{0}۔ آف لائن استعمال کے لیے {1} ڈاؤن لوڈ ہو رہا ہے ({2}٪)۔', '{0}. Offline istemal ke liye {1} download ho raha hai ({2}%).'),
  '{0}. {1} is stored on this device and will keep working offline.': ('{0}۔ {1} اسی ڈیوائس پر محفوظ ہے اور آف لائن کام کرتا رہے گا۔', '{0}. {1} isi device par mehfooz hai aur offline kaam karta rahe ga.'),
  '{0}. Admin pack {1} with {2} imported pages can be downloaded for offline use.': ('{0}۔ {2} صفحات والا ایڈمن پیک {1} آف لائن استعمال کے لیے ڈاؤن لوڈ ہو سکتا ہے۔', '{0}. {2} safhon wala admin pack {1} offline istemal ke liye download ho sakta hai.'),
  '{0}. ZIP pack is available from the server and will work offline after download.': ('{0}۔ سرور پر زپ پیک موجود ہے اور ڈاؤن لوڈ کے بعد آف لائن کام کرے گا۔', '{0}. Server par ZIP pack maujood hai aur download ke baad offline kaam kare ga.'),
  '{0}. No admin-managed pack is active yet.': ('{0}۔ ابھی منتظم کا کوئی پیک فعال نہیں ہے۔', '{0}. Abhi muntazim ka koi pack faal nahin hai.'),
  '{0}. This edition pack is stored on this device for offline use.': ('{0}۔ یہ نسخہ آف لائن استعمال کے لیے اسی ڈیوائس پر محفوظ ہے۔', '{0}. Yeh nuskha offline istemal ke liye isi device par mehfooz hai.'),
  '{0}. This edition pack is currently downloading to the device.': ('{0}۔ یہ نسخہ اس وقت ڈیوائس پر ڈاؤن لوڈ ہو رہا ہے۔', '{0}. Yeh nuskha is waqt device par download ho raha hai.'),
  '{0}. This edition is currently controlled by the admin dashboard.': ('{0}۔ یہ نسخہ اس وقت ایڈمن ڈیش بورڈ کے زیر انتظام ہے۔', '{0}. Yeh nuskha is waqt admin dashboard ke zer e intizam hai.'),
  '{0}. Keep this as a local-only pack on your device.': ('{0}۔ اسے صرف اپنی ڈیوائس پر مقامی پیک کے طور پر رکھیں۔', '{0}. Isay sirf apni device par maqami pack ke taur par rakhain.'),
  '{0}. Best candidate for a future downloadable edition pack.': ('{0}۔ آئندہ ڈاؤن لوڈ کے قابل نسخے کے لیے موزوں ہے۔', '{0}. Aainda download ke qabil nuskhay ke liye mozoon hai.'),
};
