import 'dart:async';
import 'reader_voice_stream.dart';
import 'package:flutter/foundation.dart';
import 'reader_voice_commands_stub.dart'
  if (dart.library.io) 'reader_voice_commands_io.dart'
  if (dart.library.html) 'reader_voice_commands_web.dart' as platform;

enum ReaderVoiceCommand { next, previous, bookmark, openFeature, back, home, page, surah, juz, dark, light, stop }

class ReaderVoiceIntent {
  const ReaderVoiceIntent(this.command, {this.target, this.number, this.query});
  final ReaderVoiceCommand command;
  final String? target;
  final String? query;
  final int? number;
  String get key => '${command.name}:${target ?? ''}:${number ?? ''}:${query ?? ''}';
}

typedef ReaderVoiceHandler = Future<bool> Function(ReaderVoiceIntent);

typedef ReaderVoiceStart = Future<void> Function(String,void Function(String),void Function(String));
class ReaderVoiceCommands extends ChangeNotifier {
  ReaderVoiceCommands({ReaderVoiceStart? startPlatform,Future<void> Function()? stopPlatform})
    : _startPlatform=startPlatform,_stopPlatform=stopPlatform??platform.stopReaderVoice;
  final ReaderVoiceStart? _startPlatform;
  final _stream = ReaderVoiceStream();
  bool _streaming = false;
  static bool get supportsDeviceService => kIsWeb || defaultTargetPlatform == TargetPlatform.android;
  final Future<void> Function() _stopPlatform;
  static final navigation = ValueNotifier<ReaderVoiceHandler?>(null);
  static Future<void> Function()? toggleAssistant;
  static bool Function()? canListen;
  static final _readerHandlers = <ReaderVoiceHandler>[];
  static void registerReader(ReaderVoiceHandler handler) => _readerHandlers.add(handler);
  static void unregisterReader(ReaderVoiceHandler handler) => _readerHandlers.remove(handler);
  static Future<bool> dispatchReader(ReaderVoiceIntent intent) async {
    for (final handler in List<ReaderVoiceHandler>.of(_readerHandlers.reversed)) {
      if (await handler(intent)) return true;
    }
    return false;
  }
  static ReaderVoiceCommands? _active;
  static int _epoch=0;
  static Future<void>? _platformWork;
  static Future<void> _serial(Future<void> Function() task) {
    final next=(_platformWork ?? Future<void>.value()).then((_)=>task());
    final tail=next.then<void>((_) {},onError:(Object _,StackTrace __) {});
    _platformWork=tail;
    unawaited(tail.then<void>((_) { if (identical(_platformWork, tail)) _platformWork=null; }));
    return next;
  }
  static Future<void> stopActive() async { await _active?.stop(); }
  bool listening=false;
  bool starting=false;
  String? _lastHeard;
  String? get lastHeard => _lastHeard;
  String? error;
  Timer? _limit;
  DateTime? _last;
  String? _lastCommand;
  bool unrecognized = false;
  bool _disposed=false;
  static String normalize(String text) {
    var value = text.toLowerCase();
    if (RegExp(r'[\u0600-\u06ff]').hasMatch(value)) {
      value = value.replaceAll(RegExp(r'[\u0610-\u061a\u064b-\u065f\u0670\u06d6-\u06edـ]'), '')
        .replaceAllMapped(RegExp(r'[\u0660-\u0669\u06f0-\u06f9]'), (m) => (m[0]!.codeUnitAt(0) & 15).toString())
        .replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ك', 'ک').replaceAll('ي', 'ی')
        .replaceAll('ى', 'ی').replaceAll('ة', 'ه').replaceAll('ہ', 'ه');
    }
    return value
      .replaceAll(RegExp(r"[.!؟،۔؛,?؟:;\-–—'’]"), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static const featureAliases = <String, List<String>>{
    'currentLocation': ['set location','use current location','set my location','لوکیشن سیٹ کرو','موجودہ مقام استعمال کرو','میری لوکیشن لو','استخدم موقعي','حدد موقعي','الموقع الحالي'],
    'playAudio': ['play', 'play recitation', 'resume listening', 'تلاوت چلاؤ', 'تلاوت چلا دو', 'چلاؤ', 'چلا دو', 'شغل', 'تشغيل', 'شغل التلاوة', 'استأنف التلاوة'],
    'seekBack': ['back 10 seconds', 'rewind 10 seconds', 'دس سیکنڈ پیچھے', '10 سیکنڈ پیچھے', 'ارجع عشر ثوان', 'عشر ثوان للخلف'],
    'seekForward': ['forward 10 seconds', 'skip 10 seconds', 'دس سیکنڈ آگے', '10 سیکنڈ آگے', 'تقدم عشر ثوان', 'عشر ثوان للامام'],
    'pauseAudio': ['pause audio', 'pause recitation', 'تلاوت روک دو', 'اوقف التلاوة مؤقتا'],
    'stopAudio': ['stop', 'stop audio', 'stop recitation', 'بند کرو', 'تلاوت بند کرو', 'اوقف', 'اوقف التلاوة'],
    'replayAudio': ['replay recitation', 'play again', 'دوبارہ سناؤ', 'دوبارہ سناو', 'اعد التلاوة'],
    'nextReciter': ['next qari', 'next reciter', 'اگلا قاری', 'القارئ التالي'],
    'listeningTools': ['listening tools', 'audio guide', 'رہنمائی سناؤ', 'سننے کی سہولت', 'دليل الاستماع'],
    'audioBookmarks': ['audio bookmarks', 'آڈیو بک مارکس', 'علامات الصوت'],
    'reader': ['quran', 'reader', 'continue reading', 'resume reading', 'read quran', 'قرآن', 'قران', 'قرآن پڑھو', 'تلاوت', 'المصحف', 'القرآن', 'قراءة القرآن'],
    'surahs': ['surahs', 'surah list', 'surah index', 'surah', 'سورتیں', 'سورہ', 'فہرست سورت', 'سور', 'السور', 'فهرس السور'],
    'juzs': ['juz', 'juz list', 'sipara', 'para', 'پارہ', 'پارے', 'سیپارے', 'الاجزاء', 'الأجزاء', 'جزء'],
    'bookmarks': ['bookmarks', 'saved pages', 'favorites', 'favourites', 'saved', 'بک مارکس', 'بک مارک', 'محفوظ صفحات', 'پسندیدہ', 'العلامات', 'العلامات المرجعية', 'المفضلة'],
    'settings': ['settings', 'setting', 'preferences', 'سیٹنگ', 'سیٹنگز', 'ترتیبات', 'ایپ کی ترتیبات', 'اعدادات', 'الإعدادات', 'إعدادات التطبيق'],
    'audio': ['audio', 'listen', 'recitation', 'tilawat audio', 'آڈیو', 'تلاوت سناؤ', 'قرآن سناؤ', 'الصوت', 'الاستماع', 'التلاوة'],
    'prayers': ['prayer', 'prayers', 'prayer times', 'namaz', 'azan', 'نماز', 'نماز کے اوقات', 'اذان', 'اوقات الصلاة', 'الصلاة', 'الأذان'],
    'worship': ['worship', 'prayer diary', 'qaza diary', 'عبادت', 'قضا', 'نماز ڈائری', 'العبادات', 'سجل الصلاة'],
    'more': ['more', 'all features', 'tools', 'مزید', 'تمام فیچرز', 'اوزار', 'المزيد', 'الأدوات'],
    'study': ['study', 'word study', 'translation', 'translations', 'مطالعہ', 'لفظی مطالعہ', 'ترجمہ', 'الدراسة', 'الترجمة', 'معاني الكلمات'],
    'learning': ['learning', 'study and learning', 'سیکھنا', 'تعلیم', 'التعلم'],
    'tajweed': ['tajweed', 'tajweed guide', 'تجوید', 'تجوید گائیڈ', 'التجويد', 'دليل التجويد'],
    'insights': ['notes', 'translation and notes', 'نوٹس', 'ترجمہ اور نوٹس', 'الملاحظات'],
    'ai': ['ai studio', 'study assistant', 'ai assistant', 'اسٹڈی اسسٹنٹ', 'اے آئی', 'مساعد الدراسة', 'المساعد'],
    'downloads': ['downloads', 'offline packs', 'editions', 'ڈاؤن لوڈز', 'ڈاؤن لوڈ', 'نسخے', 'التنزيلات', 'التحميلات', 'النسخ'],
    'audioDownloads': ['audio downloads', 'آڈیو ڈاؤن لوڈز', 'تنزيلات الصوت'],
    'history': ['history', 'reading history', 'ہسٹری', 'مطالعے کی تاریخ', 'السجل', 'سجل القراءة'],
    'plans': ['plans', 'reading plans', 'my reading', 'reading time', 'منصوبے', 'مطالعے کا وقت', 'خطط القراءة', 'وقت القراءة'],
    'hifz': ['hifz', 'revision', 'hifz revision', 'حفظ', 'دہرائی', 'حفظ کی مشق', 'الحفظ', 'المراجعة'],
    'reminders': ['reading reminder', 'reminders', 'یاد دہانی', 'التذكيرات'],
    'profiles': ['profiles', 'family profiles', 'پروفائل', 'خاندانی پروفائل', 'الملفات الشخصية'],
    'backup': ['backup', 'restore', 'بیک اپ', 'بحالی', 'النسخ الاحتياطي', 'استعادة'],
    'summary': ['dashboard', 'reading summary', 'خلاصہ', 'ملخص القراءة'],
    'thumbnails': ['thumbnails', 'page thumbnails', 'صفحات کی فہرست', 'صور الصفحات'],
    'compare': ['compare', 'compare editions', 'موازنہ', 'مقارنة النسخ'],
    'kanzul': ['kanzul iman', 'کنز الایمان', 'كنز الإيمان'],
    'travel': ['travel', 'travel mode', 'safar', 'سفر', 'سفر موڈ', 'وضع السفر'],
    'progress': ['hifz progress', 'progress map', 'حفظ کی پیش رفت', 'تقدم الحفظ'],
    'collections': ['collections', 'ayah collections', 'مجموعے', 'آیات کے مجموعے', 'مجموعات الآيات'],
    'family': ['family challenges', 'challenges', 'خاندانی چیلنج', 'التحديات العائلية'],
    'mushafTools': ['mushaf tools', 'page tools', 'مصحف کے اوزار', 'أدوات المصحف'],
    'practice': ['practice', 'practice journal', 'مشق', 'روزنامچہ', 'التدريب'],
    'together': ['read together', 'together', 'saath parho', 'ساتھ پڑھو', 'مل کر پڑھیں', 'اقرأ معا', 'القراءة معا'],
    'scanMatch': ['scan match', 'find my page', 'صفحہ تلاش کرو', 'مطابقة الصفحة'],
    'azkar': ['azkar', 'tasbeeh', 'اذکار', 'تسبیح', 'الأذكار', 'التسبيح'],
    'children': ['children learning', 'children', 'kids learning', 'بچوں کی تعلیم', 'تعليم الأطفال'],
    'namazGuide': ['namaz guide', 'wudu', 'نماز کا طریقہ', 'وضو', 'دليل الصلاة', 'الوضوء'],
    'fullscreen': ['full screen', 'fullscreen', 'فل سکرین', 'پوری سکرین', 'ملء الشاشة'],
  };

  static String _stripRequest(String value) {
    var result = value;
    const prefixes = ['could you please ', 'can you please ', 'please ', 'could you ', 'can you ', 'let me see ', 'show me ',
      'quran app ', 'hey quran ', 'بھائی ', 'اچھا ', 'ذرا ', 'براہ کرم ', 'مہربانی کر کے ', 'من فضلك ', 'لو سمحت '];
    for (var pass = 0; pass < 3; pass++) {
      final before = result;
      for (final prefix in prefixes) { final p = '${normalize(prefix)} '; if (result.startsWith(p)) { result = result.substring(p.length); break; } }
      if (before == result) break;
    }
    return result;
  }
  static String _stripOpen(String value) {
    var result = value;
    for (final prefix in ['open ', 'show ', 'go to ', 'افتح لي ', 'افتح ', 'اعرض ', 'اذهب الى ', 'انتقل الى ', 'کھولو ']) {
      final p = '${normalize(prefix)} '; if (result.startsWith(p)) { result = result.substring(p.length); break; }
    }
    for (final suffix in [' please', ' کو کھول دو', ' کھول دو نا', ' کھول کر دو', ' کھول کے دو', ' پر لے جاؤ',
      ' اوپن کر دو', ' اوپن کرو', ' دکھا دو', ' دکھا دیں', ' کھولو', ' کھول دو', ' کھولیں', ' دکھاؤ', ' دکھاو', ' دکھائیں', ' پر جاؤ', ' پر جاو', ' کھول دیں']) {
      final s = ' ${normalize(suffix)}'; if (result.endsWith(s)) { result = result.substring(0, result.length - s.length); break; }
    }
    if (result.startsWith('the ')) result = result.substring(4);
    return result.trim();
  }
  static int? spokenNumber(String text) {
    final value = normalize(text).replaceFirst(RegExp(r'^(?:number|نمبر|رقم) '),'');
    final numeric = int.tryParse(value); if (numeric != null) return numeric;
    const names = <int,List<String>>{
      1:['one','ایک','واحد','الاول'],2:['two','دو','اثنان','اثنين','الثاني'],3:['three','تین','ثلاثه','الثالث'],
      4:['four','چار','اربعه','الرابع'],5:['five','پانچ','خمسه','الخامس'],6:['six','چھ','سته','السادس'],
      7:['seven','سات','سبعه','السابع'],8:['eight','آٹھ','ثمانیه','الثامن'],9:['nine','نو','تسعه','التاسع'],
      10:['ten','دس','عشره','العاشر'],11:['eleven','گیارہ'],12:['twelve','بارہ'],13:['thirteen','تیرہ'],
      14:['fourteen','چودہ'],15:['fifteen','پندرہ'],16:['sixteen','سولہ'],17:['seventeen','سترہ'],
      18:['eighteen','اٹھارہ'],19:['nineteen','انیس'],20:['twenty','بیس'],21:['twenty one','اکیس'],
      22:['twenty two','بائیس'],23:['twenty three','تئیس'],24:['twenty four','چوبیس'],25:['twenty five','پچیس'],
      26:['twenty six','چھبیس'],27:['twenty seven','ستائیس'],28:['twenty eight','اٹھائیس'],29:['twenty nine','انتیس'],30:['thirty','تیس','ثلاثون'],
    };
    for(final entry in names.entries) { if(entry.value.any((name)=>normalize(name)==value)) return entry.key; }
    const arabic = <int,List<String>>{
      11:['احد عشر','الحادي عشر'],12:['اثنا عشر','اثني عشر','الثاني عشر'],13:['ثلاثة عشر','الثالث عشر'],
      14:['اربعة عشر','الرابع عشر'],15:['خمسة عشر','الخامس عشر'],16:['ستة عشر','السادس عشر'],
      17:['سبعة عشر','السابع عشر'],18:['ثمانية عشر','الثامن عشر'],19:['تسعة عشر','التاسع عشر'],
      20:['عشرون','عشرين','العشرون'],21:['واحد وعشرون','الحادي والعشرون'],22:['اثنان وعشرون','الثاني والعشرون'],
      23:['ثلاثة وعشرون','الثالث والعشرون'],24:['اربعة وعشرون','الرابع والعشرون'],25:['خمسة وعشرون','الخامس والعشرون'],
      26:['ستة وعشرون','السادس والعشرون'],27:['سبعة وعشرون','السابع والعشرون'],28:['ثمانية وعشرون','الثامن والعشرون'],
      29:['تسعة وعشرون','التاسع والعشرون'],30:['الثلاثون','ثلاثين'],
    };
    for(final entry in arabic.entries) { if(entry.value.any((name)=>normalize(name)==value)) return entry.key; }
    return null;
  }
  static ReaderVoiceCommand? parse(String text) => parseIntent(text)?.command;
  static ReaderVoiceIntent? parseIntent(String text) {
    var value = _stripOpen(_stripRequest(normalize(text)));
    if (value.isEmpty || value.length > 140) return null;
    for (final entry in const {
      'ur': ['urdu', 'urdu میں کرو', 'switch to urdu', 'urdu language', 'اردو', 'اردو میں کرو', 'اردو زبان', 'اردو میں بات کرو', 'اللغة الاردية'],
      'ar': ['arabic', 'arabic میں کرو', 'switch to arabic', 'arabic language', 'عربی', 'عربی میں کرو', 'العربية', 'اللغة العربية', 'تحدث بالعربية', 'تحدثوا بالعربية'],
      'en': ['english', 'english میں کرو', 'switch to english', 'english language', 'انگریزی', 'انگلش', 'اللغة الانجليزية'],
    }.entries) {
      if (entry.value.any((alias) => normalize(alias) == value)) {
        return ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: 'voiceLanguage', query: entry.key);
      }
    }
    final namedNumber = RegExp(r'^(page|juz|sipara|para|صفحه|پاره|سپاره|جزء|الجزء|الصفحه) (.+)$').firstMatch(value);
    if(namedNumber != null) {
      final number=spokenNumber(namedNumber.group(2)!);
      if(number!=null) return ReaderVoiceIntent(['page','صفحہ','صفحه','الصفحه'].map(normalize).contains(namedNumber.group(1)) ? ReaderVoiceCommand.page : ReaderVoiceCommand.juz,number:number);
    }
    final reciter = RegExp(r'^(?:(?:select|choose|set) )?(?:qari|reciter|قاری|القارئ)(?: to)? (.+)$').firstMatch(value);
    if (reciter != null && !featureAliases['nextReciter']!.map(normalize).contains(value)) return ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: 'selectReciter', query: reciter.group(1));
    final listenJuz = RegExp(r'^(?:play|listen to|شغل) (?:juz|sipara|para|جزء|الجزء|پاره|سپاره) (.+)$').firstMatch(value) ??
      RegExp(r'^(?:پاره|سپاره) (.+?) (?:چلاو|چلاؤ|سناو|سناؤ)$').firstMatch(value);
    final listenNumber = listenJuz == null ? null : spokenNumber(listenJuz.group(1)!);
    if (listenNumber != null) return ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: 'listenJuz', number: listenNumber);
    final edition = RegExp(r'^(.+) (?:lines|line|لائن|لایں|سطر|سطور)$').firstMatch(value);
    final editionNumber = edition == null ? null : spokenNumber(edition.group(1)!);
    if ([10,13,14,15,16,17].contains(editionNumber)) return ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: 'edition', query: '$editionNumber');
    if (['kanzul iman','کنز الایمان','کنز الایمان','كنز الايمان'].map(normalize).contains(value)) return const ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: 'edition', query: 'kanzul');
    final play = RegExp(r'^(?:play|recite|listen to) (?:surah|sura) (.+)$').firstMatch(value) ??
      RegExp(r'^(?:شغل|اقرا|استمع الى) سوره (.+)$').firstMatch(value);
    final urduPlay = RegExp(r'^(?:سوره|سورت) (.+?) (?:سناو|سناؤ|سنا دو|چلاو|چلاؤ)$').firstMatch(value);
    final spokenSurah = play?.group(1) ?? urduPlay?.group(1);
    if (spokenSurah != null) return ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: 'playSurah', query: spokenSurah);

    bool matches(List<String> aliases) => aliases.any((alias) => normalize(alias) == value);
    if (matches(['confirm','yes','تصدیق','ہاں','نعم','تأكيد'])) {
      return const ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: 'voiceConfirm');
    }
    if (matches(['cancel','منسوخ','إلغاء','الغاء'])) return const ReaderVoiceIntent(ReaderVoiceCommand.back);
    if (matches(['next quran page','قرآن کا اگلا صفحہ'])) return const ReaderVoiceIntent(ReaderVoiceCommand.next);
    if (matches(['previous quran page','قرآن کا پچھلا صفحہ'])) return const ReaderVoiceIntent(ReaderVoiceCommand.previous);
    if (matches(['take me back to the screen i was on before','مجھے پچھلی اسکرین پر واپس جانا ہے','اريد الرجوع الى الشاشة السابقة'])) return const ReaderVoiceIntent(ReaderVoiceCommand.back);
    if (matches(['next page','next','turn page','go forward','اگلا صفحہ','اگلا','اگلا پیج','آگے والا صفحہ','آگے والا پیج','اگلا صفحہ کرو','اگے کا صفحہ','آگے کرو','آگے جاؤ','اگلا صفحہ کھولو','الصفحة التالية','التالي','التالية','الصفحة القادمة','انتقل للصفحة التالية'])) return const ReaderVoiceIntent(ReaderVoiceCommand.next);
    if (matches(['previous page','previous','back page','go backward','پچھلا صفحہ','پچھلا','پچھلا پیج','پیچھے والا صفحہ','پیچھے والا پیج','پچھلے صفحے پر جاؤ','پیچھے کا صفحہ','پیچھے کرو','پچھلا صفحہ کھولو','الصفحة السابقة','السابق','السابقة','الصفحة الماضية','انتقل للصفحة السابقة'])) return const ReaderVoiceIntent(ReaderVoiceCommand.previous);
    if (matches(['bookmark','save bookmark','bookmark this page','save this page','بک مارک','نشان لگاؤ','نشان لگاو','یہ صفحہ محفوظ کرو','حفظ علامة','علامة','احفظ الصفحة','اضف علامة'])) return const ReaderVoiceIntent(ReaderVoiceCommand.bookmark);
    if (matches(['stop listening','stop microphone','microphone off','خاموش ہو جاؤ','مائیک بند کرو','مائک بند کرو','اوقف الميكروفون','توقف عن الاستماع'])) return const ReaderVoiceIntent(ReaderVoiceCommand.stop);
    if (matches(['back','go back','واپس','واپس جاؤ','واپس چلو','واپس لے جاؤ','پیچھے جاؤ','پیچھے چلو','بیک','رجوع','ارجع','ارجع للخلف','ارجع للخلفي','الرجوع','عد للخلف'])) return const ReaderVoiceIntent(ReaderVoiceCommand.back);
    if (matches(['home','go home','home screen','ہوم','ہوم سکرین','الرئيسية','الصفحة الرئيسية'])) return const ReaderVoiceIntent(ReaderVoiceCommand.home);
    if (matches(['dark mode','app dark mode','night mode','enable dark mode','ڈارک موڈ','نائٹ موڈ','رات کا موڈ','الوضع الداكن','الوضع الليلي'])) return const ReaderVoiceIntent(ReaderVoiceCommand.dark);
    if (matches(['light mode','app light mode','day mode','enable light mode','لائٹ موڈ','دن کا موڈ','الوضع الفاتح','الوضع النهاري'])) return const ReaderVoiceIntent(ReaderVoiceCommand.light);
    value = _stripOpen(value);
    final numeric = RegExp(r'^(?:page|page number|صفحه|صفحه نمبر|پیج|الصفحه|صفحه) (\d+)$').firstMatch(value);
    if (numeric != null) return ReaderVoiceIntent(ReaderVoiceCommand.page, number: int.tryParse(numeric.group(1)!));
    final juz = RegExp(r'^(?:juz|juz number|para|sipara|پاره|پاره نمبر|جزء|الجزء) (\d+)$').firstMatch(value);
    if (juz != null) return ReaderVoiceIntent(ReaderVoiceCommand.juz, number: int.tryParse(juz.group(1)!));
    for (final entry in featureAliases.entries) {
      if (entry.value.any((alias) => normalize(alias) == value)) return ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: entry.key);
    }
    final surah = RegExp(r'^(?:surah|sura|سوره|سورت) (.+)$').firstMatch(value);
    if (surah != null) {
      final query = surah.group(1)!;
      return ReaderVoiceIntent(ReaderVoiceCommand.surah, target: query, number: int.tryParse(query));
    }
    return null;
  }
  void _localStop() {
    _limit?.cancel(); _limit=null; listening=false; starting=false;
    if(!_disposed) notifyListeners();
  }
  Future<void> start(String locale,void Function(ReaderVoiceCommand) onCommand) =>
    startIntent(locale, (intent) => onCommand(intent.command));
  Future<void> startIntent(String locale,void Function(ReaderVoiceIntent) onCommand, {bool useDeviceService = false,
      Future<ReaderVoiceIntent?> Function(String)? resolveIntent}) async {
    if(_disposed) return;
    final previous=_active;
    previous?._localStop();
    final epoch=++_epoch;
    _active=this; error=null; unrecognized=false; listening=false; starting=true; _last=null; _lastCommand=null; _lastHeard=null; notifyListeners();
    try {
      if(previous!=null) {
        if (previous._streaming) { previous._streaming = false; await previous._stream.stop(); } else { await previous._stopPlatform(); }
      }
      String? pendingSpeech;
      late void Function(String) receive;
      await _serial(() async {
        if(epoch!=_epoch || _disposed) return;
        _streaming = locale == 'auto' && _startPlatform == null;
        final start = _startPlatform ?? ((String language, void Function(String) result, void Function(String) error) =>
          _streaming ? _stream.start(result, error) : platform.startReaderVoice(language, result, error, useDeviceService: useDeviceService));
        var requestSequence = 0;
        receive = (text) async {
          if (epoch != _epoch || _disposed) return;
          if (starting) {
            if (text.trim().isNotEmpty) pendingSpeech = text;
            return;
          }
          if (!listening) return;
          final heard = text.trim();
          _lastHeard = heard.substring(0, heard.length.clamp(0,400));
          notifyListeners();
          final request = ++requestSequence;
          ReaderVoiceIntent? command = parseIntent(text);
          if (resolveIntent != null && command?.command != ReaderVoiceCommand.back &&
              command?.command != ReaderVoiceCommand.stop &&
              command?.target != 'voiceLanguage' && command?.target != 'voiceConfirm') {
            try { command = await resolveIntent(text) ?? command; }
            catch (_) {
              if (epoch == _epoch && request == requestSequence && !_disposed) {
                error = 'Voice AI is unavailable. Direct commands still work.'; notifyListeners();
              }
              if (command == null) return;
            }
          }
          if (epoch != _epoch || request != requestSequence || !listening || _disposed) return;
          final now=DateTime.now();
          if (command == null) { unrecognized=true; notifyListeners(); return; }
          unrecognized=false; error=null; notifyListeners();
          final signature='${command.key}:${normalize(text)}';
          if((_lastCommand==signature && _last!=null && now.difference(_last!)<const Duration(milliseconds:500))) return;
          _last=now; _lastCommand=signature; onCommand(command);
        };
        await start(locale, receive, (message) {
          if(epoch!=_epoch || _disposed) return;
          error=message; unawaited(stop());
        }).timeout(const Duration(seconds:60));
      });
      if(epoch!=_epoch || _disposed || !starting) return;
      starting=false; listening=true; notifyListeners();
      if (pendingSpeech != null) receive(pendingSpeech!);
      if (epoch != _epoch || _disposed || !listening) return;
      if (!_streaming && locale != 'auto') _limit=Timer(const Duration(minutes:5),()=>unawaited(stop()));
    } catch (_) {
      if(epoch!=_epoch || _disposed) return;
      error='On-device speech recognition is unavailable. Use the page buttons.';
      await stop();
    }
  }
  Future<void> stop() async {
    _localStop();
    if(!identical(_active,this)) return;
    _active=null; _epoch++;
    try { if (_streaming) { _streaming = false; await _stream.stop(); } else { await _stopPlatform(); } } catch (_) { /* Reading remains available. */ }
  }
  @override void dispose() {
    _disposed=true; unawaited(stop()); super.dispose();
  }
}
