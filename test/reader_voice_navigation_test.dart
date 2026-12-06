import 'package:my_flutter_app/core/services/reader_voice_commands_io.dart' as native_voice;
import 'package:my_flutter_app/features/quran_reader/presentation/screens/reader_practice_screen.dart';
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_flutter_app/core/services/reader_voice_intent_service.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_surah_navigation_entry.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_flutter_app/core/storage/reader_preferences.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_audio_service.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_audio_practice.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_admin_config.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_growth_models.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_settings.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_ai_models.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_chapter_summary.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_reciter.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/controllers/quran_reader_controller.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/models/reader_audio_state.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/quran_home_screen.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/quran_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_flutter_app/core/services/reader_voice_commands.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_voice_assistant.dart';
import 'package:my_flutter_app/app/reader_localization.dart';

void main() {
  test('Urdu and Arabic punctuation preserves direct language and navigation commands', () {
    expect(ReaderVoiceCommands.parseIntent('اردو میں کرو۔')?.query, 'ur');
    expect(ReaderVoiceCommands.parseIntent('Urdu میں کرو۔')?.query, 'ur');
    expect(ReaderVoiceCommands.parseIntent('Arabic میں کرو۔')?.query, 'ar');
    expect(ReaderVoiceCommands.parseIntent('English میں کرو۔')?.query, 'en');
    expect(ReaderVoiceCommands.parseIntent('ترتیبات کھول دو۔')?.target, 'settings');
    expect(ReaderVoiceCommands.parseIntent('اگلا صفحہ۔')?.command, ReaderVoiceCommand.next);
    expect(ReaderVoiceCommands.parseIntent('ارجع؛')?.command, ReaderVoiceCommand.back);
  });

  test('Arabic plural language command selects Arabic locally', () {
    final intent = ReaderVoiceCommands.parseIntent('تحدثوا بالعربية.');
    expect(intent?.target, 'voiceLanguage');
    expect(intent?.query, 'ar');
  });

  testWidgets('a noisy request naming Settings cannot offer Quran reading to AI', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(()=>ReaderLocalization.instance.setLanguage(ReaderLanguage.english));
    late void Function(String) heard;var settings=0,reading=0;
    final voice=ReaderVoiceCommands(startPlatform:(_,result,__) async {heard=result;},stopPlatform:() async {});
    final intents=ReaderVoiceIntentService(baseUrl:() async=>'https://example.org',client:MockClient((request) async {
      final actions=(jsonDecode(request.body) as Map<String,dynamic>)['actions'] as List;
      expect(actions.any((item)=>item['id']=='feature:reader'||item['label']=='Continue reading'),isFalse);
      final target=actions.singleWhere((item)=>item['kind']=='tap'&&item['label']=='Settings');
      return http.Response(jsonEncode({'actionId':target['id'],'value':null}),200);
    }));
    final navigator=GlobalKey<NavigatorState>();ReaderVoiceCommands.navigation.value=(_) async=>false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(navigatorKey:navigator,
      builder:(_,child)=>ReaderVoiceAssistant(navigatorKey:navigator,voice:voice,intentService:intents,child:child!),
      home:Scaffold(appBar:AppBar(actions:const[ReaderVoiceControlButton()]),body:Column(children:[
        TextButton(onPressed:()=>settings++,child:const Text('Settings')),
        TextButton(onPressed:()=>reading++,child:const Text('Continue reading'))]))));
    await tester.tap(find.byKey(const ValueKey('reader-voice-toggle')));await tester.pumpAndSettle();
    await tester.tap(find.text('Enable microphone'));await tester.pumpAndSettle();
    for(final request in ['ترتیبات، قول بو.','please show settings for me','الإعدادات افتحها لو سمحت']) {
      await tester.runAsync(() async {heard(request);await Future<void>.delayed(Duration.zero);});
      await tester.pumpAndSettle();
    }
    expect(settings,3);expect(reading,0);
    await tester.pumpWidget(const SizedBox());voice.dispose();intents.dispose();
  });
  testWidgets('More tool top-bar mic switches real tabs in all three languages without restarting', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(()=>ReaderLocalization.instance.setLanguage(ReaderLanguage.english));
    late void Function(String) heard;var starts=0;
    final voice=ReaderVoiceCommands(startPlatform:(_,result,__) async {starts++;heard=result;},stopPlatform:() async {});
    final intents=ReaderVoiceIntentService(baseUrl:() async=>'https://example.org',client:MockClient((_) async => throw StateError('Visible tab should resolve locally')));
    final navigator=GlobalKey<NavigatorState>();
    ReaderVoiceCommands.navigation.value=(_) async=>false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(navigatorKey:navigator,
      builder:(_,child)=>ReaderVoiceAssistant(navigatorKey:navigator,voice:voice,intentService:intents,child:child!),
      home:const ReaderPracticeScreen()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-voice-toggle')),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reader-voice-toggle')));await tester.pumpAndSettle();
    await tester.tap(find.text('Enable microphone'));await tester.pumpAndSettle();
    for(final request in [('افتح أوراق العمل',1),('عمل کی ڈائری کھولو',0),('open Worksheets',1)]) {
      heard(request.$1);await tester.pumpAndSettle();
      expect(DefaultTabController.of(tester.element(find.byType(TabBar))).index,request.$2,reason:request.$1);
      expect(voice.listening,isTrue);expect(starts,1);
    }
    await tester.pumpWidget(const SizedBox());voice.dispose();intents.dispose();
  });
  tearDown(() {
    ReaderVoiceCommands.navigation.value = null;
    ReaderVoiceCommands.canListen = null;
  });
  test('native speech errors distinguish missing language, unsupported language and permission', () {
    expect(native_voice.readerVoiceErrorMessage(12), contains('does not support'));
    expect(native_voice.readerVoiceErrorMessage('12'), contains('does not support'));
    expect(native_voice.readerVoiceErrorMessage(13), contains('not downloaded'));
    expect(native_voice.readerVoiceErrorMessage(9), contains('permission'));
    expect(native_voice.readerVoiceErrorMessage(2), contains('internet'));
    expect(native_voice.readerVoiceErrorMessage('unavailable'), contains('On-device'));
    expect(native_voice.readerVoiceErrorMessage('unavailable', useDeviceService: true), contains('No device speech'));
  });

  testWidgets('multilingual consent has no language picker and repeats only after app restart', (tester) async {
    var starts=0; String? locale;
    final voice=ReaderVoiceCommands(startPlatform:(language,_,__) async { starts++; locale=language; },stopPlatform:() async {});
    final navigator=GlobalKey<NavigatorState>(); ReaderVoiceCommands.navigation.value=(_) async=>true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(navigatorKey:navigator,
      builder:(_,child)=>ReaderVoiceAssistant(navigatorKey:navigator,voice:voice,child:child!),
      home:Scaffold(appBar:AppBar(actions:const[ReaderVoiceControlButton()]),body:const Text('Reader'))));
    await tester.tap(find.byKey(const ValueKey('reader-voice-toggle'))); await tester.pumpAndSettle();
    expect(starts,0); expect(find.byType(ChoiceChip),findsNothing);
    expect(find.textContaining('Short microphone recordings'),findsOneWidget);
    await tester.tap(find.text('Cancel'));await tester.pumpAndSettle();expect(starts,0);
    await tester.tap(find.byKey(const ValueKey('reader-voice-toggle')));await tester.pumpAndSettle();
    await tester.tap(find.text('Enable microphone'));await tester.pumpAndSettle();
    expect(starts,1);expect(locale,'auto');expect(voice.listening,isTrue);
    await tester.tap(find.byKey(const ValueKey('reader-voice-toggle')));await tester.pumpAndSettle();
    expect(voice.listening,isFalse);
    await tester.tap(find.byKey(const ValueKey('reader-voice-toggle')));await tester.pumpAndSettle();
    expect(starts,2);expect(find.byType(AlertDialog),findsNothing);
    await tester.pumpWidget(const SizedBox());voice.dispose();
  });

  test('Arabic voice labels use the Arabic translation map instead of falling back to English', () async {
    SharedPreferences.setMockInitialValues({});
    final localization=ReaderLocalization(preferences:await SharedPreferences.getInstance());
    await localization.setLanguage(ReaderLanguage.arabic);
    for(final label in ['Voice control','Last heard','Device speech service','Understand commands with AI',
      'Enable microphone','Enable device speech service','Confirm voice action','Confirm',
      'Optional. Your device or browser speech provider may process microphone audio online. The app does not save audio.']) {
      expect(localization.translate(label),isNot(label),reason:label);
      expect(RegExp(r'[\u0600-\u06ff]').hasMatch(localization.translate(label)),isTrue,reason:label);
    }
    localization.dispose();
  });

  test('explicit English Urdu Arabic alternatives resolve the same actions', () {
    for(final request in [('الجزء الحادي عشر',11),('الجزء الثاني والعشرون',22),('الجزء الثلاثون',30)]) {
      expect(ReaderVoiceCommands.parseIntent(request.$1)?.number,request.$2,reason:request.$1);
    }
    for(final request in ['play juz two','پارہ دو چلاؤ','شغل الجزء الثاني']) {
      expect(ReaderVoiceCommands.parseIntent(request)?.target,'listenJuz',reason:request);
      expect(ReaderVoiceCommands.parseIntent(request)?.number,2,reason:request);
    }
    for(final request in ['sixteen lines','سولہ لائن','ستة عشر سطر']) {
      expect(ReaderVoiceCommands.parseIntent(request)?.query,'16',reason:request);
    }
    for(final request in ['juz two','پارہ دو','الجزء الثاني']) {
      expect(ReaderVoiceCommands.parseIntent(request)?.command,ReaderVoiceCommand.juz);
      expect(ReaderVoiceCommands.parseIntent(request)?.number,2);
    }
    for(final request in ['back 10 seconds','دس سیکنڈ پیچھے','عشر ثوان للخلف']) {
      expect(ReaderVoiceCommands.parseIntent(request)?.target,'seekBack');
    }
    expect(ReaderVoiceCommands.parseIntent('qari Sudais')?.query,'sudais');
    expect(ReaderVoiceCommands.parseIntent('16 lines')?.target,'edition');
    for (final text in ['next page', 'Let me see the next Quran page.', 'قرآن کا اگلا صفحہ دکھا دو', 'اگلا پیج', 'آگے والا صفحہ', 'الصفحة التالية', 'الصفحة التَّالِيَة']) {
      expect(ReaderVoiceCommands.parse(text), ReaderVoiceCommand.next, reason: text);
    }
    for (final text in ['previous page', 'پیچھے کا صفحہ', 'پچھلا پیج', 'الصفحة السابقة']) {
      expect(ReaderVoiceCommands.parse(text), ReaderVoiceCommand.previous, reason: text);
    }
    expect(ReaderVoiceCommands.parse('ارجع للخلفي'), ReaderVoiceCommand.back);
    for (final text in ['please open settings', 'ترتیبات کھول دو', 'ایپ کی ترتیبات دکھا دیں', 'افتح الإعدادات', 'من فضلك افتح إعدادات التطبيق']) {
      expect(ReaderVoiceCommands.parseIntent(text)?.target, 'settings', reason: text);
    }
    expect(ReaderVoiceCommands.parseIntent('open surah list')?.target, 'surahs');
    expect(ReaderVoiceCommands.parseIntent('open page 20')?.number, 20);
    expect(ReaderVoiceCommands.parseIntent('صفحہ ۲۰ کھولو')?.number, 20);
    expect(ReaderVoiceCommands.parseIntent('افتح الصفحة ٢٠')?.number, 20);
    expect(ReaderVoiceCommands.parseIntent('پارہ نمبر ۳')?.number, 3);
    expect(ReaderVoiceCommands.parseIntent('open Surah Yasin')?.target, 'yasin');
    for (final text in ['play Surah Yasin', 'سورہ یاسین سناؤ', 'شغل سورة يس']) {
      expect(ReaderVoiceCommands.parseIntent(text)?.target, 'playSurah', reason: text);
      expect(ReaderVoiceCommands.parseIntent(text)?.query, isNotEmpty);
    }
    expect(ReaderVoiceCommands.parseIntent('سورہ یاسین کھولو')?.command, ReaderVoiceCommand.surah);
    for (final text in ['delete my notes', 'share my profile', 'please next page in this conversation', '']) {
      expect(ReaderVoiceCommands.parseIntent(text), isNull, reason: text);
    }
  });
  testWidgets('mic waits for readiness and stale AI results cannot override a newer direct command', (tester) async {
    final ready = Completer<void>(), resolved = Completer<ReaderVoiceIntent?>();
    late void Function(String) heard;
    final commands = <ReaderVoiceCommand>[];
    final voice = ReaderVoiceCommands(startPlatform: (_, result, __) async { heard=result; await ready.future; }, stopPlatform: () async {});
    final start = voice.startIntent('ur-PK', (intent) => commands.add(intent.command), resolveIntent: (_) => resolved.future);
    await tester.pump(); expect(voice.starting,isTrue); expect(voice.listening,isFalse);
    ready.complete(); await start;
    expect(voice.starting,isFalse); expect(voice.listening,isTrue);
    heard('take me somewhere unknown'); await tester.pump();
    heard('back'); expect(commands,[ReaderVoiceCommand.back]);
    expect(voice.lastHeard,'back');
    resolved.complete(const ReaderVoiceIntent(ReaderVoiceCommand.home)); await tester.pump();
    expect(commands,[ReaderVoiceCommand.back]);
    await voice.stop(); voice.dispose();
  });
  testWidgets('Back pops the actual current screen while the microphone remains enabled', (tester) async {
    late void Function(String) heard;
    final voice = ReaderVoiceCommands(startPlatform: (_, result, __) async { heard=result; }, stopPlatform: () async {});
    final navigator=GlobalKey<NavigatorState>(); var delegated=0;
    ReaderVoiceCommands.navigation.value=(_) async { delegated++; return true; };
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(navigatorKey:navigator,
      builder:(_,child)=>ReaderVoiceAssistant(navigatorKey:navigator,voice:voice,child:child!),
      home:Scaffold(appBar:AppBar(actions:const[ReaderVoiceControlButton()]),body:const Text('Home'))));
    await tester.tap(find.byKey(const ValueKey('reader-voice-toggle'))); await tester.pumpAndSettle();
    await tester.tap(find.text('Enable microphone')); await tester.pumpAndSettle();
    unawaited(navigator.currentState!.push(MaterialPageRoute<void>(builder:(_)=>const Scaffold(body:Text('Child screen')))));
    await tester.pumpAndSettle(); heard('واپس جاؤ'); await tester.pumpAndSettle();
    expect(find.text('Child screen'),findsNothing); expect(delegated,0); expect(voice.listening,isTrue);
    await tester.pumpWidget(const SizedBox()); voice.dispose();
  });
  testWidgets('all interface languages share the same multilingual mic without a restart', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(()=>ReaderLocalization.instance.setLanguage(ReaderLanguage.english));
    final languages=<String>[];late void Function(String) heard;final commands=<ReaderVoiceIntent>[];
    final voice=ReaderVoiceCommands(startPlatform:(language,result,__) async {languages.add(language);heard=result;},stopPlatform:() async {});
    final navigator=GlobalKey<NavigatorState>();ReaderVoiceCommands.navigation.value=(intent) async {commands.add(intent);return true;};
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(navigatorKey:navigator,builder:(_,child)=>ReaderVoiceAssistant(navigatorKey:navigator,voice:voice,child:child!),
      home:Scaffold(appBar:AppBar(actions:const[ReaderVoiceControlButton()]),body:const Text('Reader'))));
    await tester.tap(find.byKey(const ValueKey('reader-voice-toggle')));await tester.pumpAndSettle();
    await tester.tap(find.text('Enable microphone'));await tester.pumpAndSettle();
    for(final language in [ReaderLanguage.urdu,ReaderLanguage.arabic,ReaderLanguage.english]) {
      await tester.runAsync(()=>ReaderLocalization.instance.setLanguage(language));await tester.pumpAndSettle();
      for(final command in ['open settings','ترتیبات کھول دو','افتح الإعدادات']) {heard(command);await tester.pumpAndSettle();}
      expect(voice.listening,isTrue);expect(find.byType(AlertDialog),findsNothing);
    }
    expect(languages,['auto']);expect(commands.length,9);
    expect(commands.every((intent)=>intent.target=='settings'),isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);await tester.pumpAndSettle();expect(voice.listening,isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox());voice.dispose();
  });
  testWidgets('visible Continue reading takes priority over the global reader shortcut without AI', (tester) async {
    late void Function(String) heard;
    var taps=0, delegated=0, tabTaps=0;
    final voice=ReaderVoiceCommands(startPlatform:(_,result,__) async {heard=result;},stopPlatform:() async {});
    final navigator=GlobalKey<NavigatorState>();
    ReaderVoiceCommands.navigation.value=(_) async {delegated++;return true;};
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(navigatorKey:navigator,
      builder:(_,child)=>ReaderVoiceAssistant(navigatorKey:navigator,voice:voice,child:child!),
      home:Scaffold(appBar:AppBar(actions:const[ReaderVoiceControlButton()]),
        body:TextButton(onPressed:(){taps++;},child:const Text('Continue reading')),
        bottomNavigationBar:NavigationBar(selectedIndex:1,onDestinationSelected:(_){tabTaps++;},
          destinations:const[NavigationDestination(icon:Icon(Icons.book),label:'Quran'),
            NavigationDestination(icon:Icon(Icons.headphones),label:'Listen')]))));
    await tester.tap(find.byKey(const ValueKey('reader-voice-toggle'))); await tester.pumpAndSettle();
    await tester.tap(find.text('Enable microphone')); await tester.pumpAndSettle();
    heard('continue reading'); await tester.pumpAndSettle();
    expect(taps,1); expect(delegated,0);
    await tester.pump(const Duration(milliseconds:600));
    heard('open the Quran'); await tester.pumpAndSettle();
    expect(taps,2); expect(delegated,0); expect(tabTaps,0);
    await tester.pump(const Duration(milliseconds:600));
    heard('next page'); await tester.pumpAndSettle();
    expect(taps,3); expect(delegated,0);
    await tester.pumpWidget(const SizedBox()); voice.dispose();
  });
  testWidgets('natural multilingual reading uses the current Continue control through AI', (tester) async {
    late void Function(String) heard;
    var taps=0, delegated=0, requests=0;
    final client=MockClient((request) async {
      requests++;
      final body=jsonDecode(request.body) as Map<String,dynamic>;
      expect((body['actions'] as List).any((item)=>
        ['Continue reading','پڑھنا جاری رکھیں','متابعة القراءة'].contains(item['label'])),isTrue);
      return http.Response(jsonEncode({'actionId':'feature:reader','value':null}),200);
    });
    final intents=ReaderVoiceIntentService(client:client,baseUrl:() async=>'https://example.org');
    final voice=ReaderVoiceCommands(startPlatform:(_,result,__) async {heard=result;},stopPlatform:() async {});
    final navigator=GlobalKey<NavigatorState>(); late StateSetter update;
    var label='Continue reading';var duplicate=false;
    ReaderVoiceCommands.navigation.value=(_) async {delegated++;return true;};
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(navigatorKey:navigator,
      builder:(_,child)=>ReaderVoiceAssistant(navigatorKey:navigator,voice:voice,intentService:intents,child:child!),
      home:StatefulBuilder(builder:(_,setState){update=setState;return Scaffold(
        appBar:AppBar(actions:const[ReaderVoiceControlButton()]),
        body:Column(children:[TextButton(onPressed:(){taps++;},child:Text(label)),
          if(duplicate) TextButton(onPressed:(){taps++;},child:Text(label))]));})));
    await tester.tap(find.byKey(const ValueKey('reader-voice-toggle'))); await tester.pumpAndSettle();
    await tester.tap(find.text('Enable microphone')); await tester.pumpAndSettle();
    for(final phrase in ['carry on with my reading','پڑھو','آگے پیج','اقرأ','أكمل القراءة']) {
      update(()=>label=RegExp(r'[\u0600-\u06ff]').hasMatch(phrase)
        ? (phrase.contains('اقرأ')||phrase.contains('أكمل')?'متابعة القراءة':'پڑھنا جاری رکھیں'):'Continue reading');
      await tester.pumpAndSettle();
      await tester.runAsync(() async {heard(phrase);await Future<void>.delayed(Duration.zero);});
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds:600));
    }
    expect(requests,5);expect(taps,5);expect(delegated,0);
    update(()=>duplicate=true);await tester.pumpAndSettle();
    heard('next page');await tester.pumpAndSettle();
    expect(delegated,1);expect(taps,5);
    update((){label='Reading tools';duplicate=false;});await tester.pumpAndSettle();
    heard('next quran page');await tester.pumpAndSettle();
    expect(delegated,2);expect(requests,5);
    await tester.pumpWidget(const SizedBox());voice.dispose();intents.dispose();
  });
  testWidgets('failed contextual resolver preserves an understood direct page command', (tester) async {
    late void Function(String) heard;
    final received=<ReaderVoiceCommand>[];
    final voice=ReaderVoiceCommands(startPlatform:(_,result,__) async {heard=result;},stopPlatform:() async {});
    await voice.startIntent('ur-PK',(intent)=>received.add(intent.command),
      resolveIntent:(_) async=>throw StateError('offline'));
    heard('اگلا صفحہ');await tester.pump();
    expect(received,[ReaderVoiceCommand.next]);
    await voice.stop();voice.dispose();
  });
  testWidgets('visible controls need AI opt-in for natural wording and reject changed-screen responses', (tester) async {
    late void Function(String) heard;
    var taps=0, requests=0; var changed=false; String? pendingId, stoppedId;
    final pending=Completer<http.Response>();
    final stopped=Completer<http.Response>();
    final shapes=<Set<String>>[];
    final client=MockClient((request) async {
      requests++;
      final body=jsonDecode(request.body) as Map<String,dynamic>;
      shapes.add(body.keys.toSet());
      final choice=(body['actions'] as List).cast<Map<String,dynamic>>().singleWhere((item)=>item['label']=='Reading tools');
      if(requests==2) {pendingId=choice['id'] as String; return pending.future;}
      if(requests==3) {stoppedId=choice['id'] as String; return stopped.future;}
      return http.Response(jsonEncode({'actionId':choice['id'],'value':null}),200);
    });
    final intents=ReaderVoiceIntentService(client:client,baseUrl:() async=>'https://example.org');
    final voice=ReaderVoiceCommands(startPlatform:(_,result,__) async {heard=result;},stopPlatform:() async {});
    final navigator=GlobalKey<NavigatorState>(); late StateSetter update;
    ReaderVoiceCommands.navigation.value=(_) async=>false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(navigatorKey:navigator,
      builder:(_,child)=>ReaderVoiceAssistant(navigatorKey:navigator,voice:voice,intentService:intents,child:child!),
      home:StatefulBuilder(builder:(_,setState) {update=setState; return Scaffold(
        appBar:AppBar(actions:const[ReaderVoiceControlButton()]),body:TextButton(
          onPressed:(){taps++;},child:Text(changed?'Different screen':'Reading tools')));})));
    await tester.tap(find.byKey(const ValueKey('reader-voice-toggle'))); await tester.pumpAndSettle();
    await tester.tap(find.text('Enable microphone')); await tester.pumpAndSettle();
    await tester.runAsync(() async {heard('I need those tools for reading'); await Future<void>.delayed(Duration.zero);});
    await tester.pumpAndSettle(); expect(requests,1); expect(taps,1);
    heard('Bring those reading tools up for me'); await tester.pump(); expect(requests,2);
    update(()=>changed=true); await tester.pump();
    await tester.runAsync(() async {pending.complete(http.Response(jsonEncode({'actionId':pendingId,'value':null}),200));
      await Future<void>.delayed(Duration.zero);}); await tester.pumpAndSettle();
    expect(taps,1);
    update(()=>changed=false); await tester.pump();
    heard('Please bring those reading tools onto my screen'); await tester.pump();
    expect(requests,3); await tester.pump(); expect(find.byType(CircularProgressIndicator),findsOneWidget);
    await voice.stop(); await tester.pump();
    expect(find.byType(CircularProgressIndicator),findsNothing);
    await tester.runAsync(() async {stopped.complete(http.Response(jsonEncode({'actionId':stoppedId,'value':null}),200));
      await Future<void>.delayed(Duration.zero);}); await tester.pumpAndSettle();
    expect(taps,1);
    await tester.pumpWidget(const SizedBox()); voice.dispose(); intents.dispose();
    expect(shapes,everyElement(equals({'text','language','actions'})));
  });
  testWidgets('sensitive visible action waits for spoken confirmation', (tester) async {
    final semantics=tester.ensureSemantics();
    late void Function(String) heard; var deleted=0;
    final voice=ReaderVoiceCommands(startPlatform:(_,result,__) async {heard=result;},stopPlatform:() async {});
    final navigator=GlobalKey<NavigatorState>(); ReaderVoiceCommands.navigation.value=(_) async=>false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(navigatorKey:navigator,
      builder:(_,child)=>ReaderVoiceAssistant(navigatorKey:navigator,voice:voice,child:child!),
      home:Scaffold(appBar:AppBar(actions:const[ReaderVoiceControlButton()]),body:TextButton(
        onPressed:(){deleted++;},child:const Text('Delete bookmark')))));
    await tester.tap(find.byKey(const ValueKey('reader-voice-toggle'))); await tester.pumpAndSettle();
    await tester.tap(find.text('Enable microphone')); await tester.pumpAndSettle();
    heard('Delete bookmark'); await tester.pumpAndSettle();
    expect(deleted,0); expect(find.text('Confirm voice action'),findsOneWidget);
    heard('confirm'); await tester.pumpAndSettle();
    expect(find.text('Confirm voice action'),findsNothing); expect(deleted,1);
    heard('Delete bookmark'); await tester.pumpAndSettle();
    expect(find.text('Confirm voice action'),findsOneWidget);
    await voice.stop(); await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm')); await tester.pumpAndSettle();
    expect(deleted,1); expect(voice.unrecognized,isFalse);
    await tester.pumpWidget(const SizedBox()); voice.dispose();
    semantics.dispose();
  });
  test('all feature aliases remain exact and reachable', () {
    for (final entry in ReaderVoiceCommands.featureAliases.entries) {
      for (final alias in entry.value) {
        final intent = ReaderVoiceCommands.parseIntent(alias);
        // Singular bookmark is the existing save-page command.
        if (intent?.command == ReaderVoiceCommand.bookmark) continue;
        if (entry.key == 'kanzul') { expect(intent?.target,'edition',reason:alias); expect(intent?.query,'kanzul'); }
        else { expect(intent?.target, entry.key, reason: alias); }
      }
    }
  });
  test('different page numbers are not suppressed as duplicate commands', () async {
    late void Function(String) result;
    final intents = <ReaderVoiceIntent>[];
    final voice = ReaderVoiceCommands(startPlatform: (_, r, __) async { result = r; }, stopPlatform: () async {});
    await voice.startIntent('ur-PK', intents.add);
    result('صفحہ ۲۰'); result('صفحہ ۲۰'); result('صفحہ ۲۱');
    expect(intents.map((e) => e.number), [20, 21]);
    result('delete all bookmarks'); expect(voice.unrecognized, isTrue);
    await voice.stop(); result('next page'); expect(intents.length, 2);
    voice.dispose();
  });
  test('reader dispatch uses current handler and falls through unsupported routes', () async {
    Future<bool> old(ReaderVoiceIntent _) async => true;
    Future<bool> current(ReaderVoiceIntent _) async => false;
    ReaderVoiceCommands.registerReader(old); ReaderVoiceCommands.registerReader(current);
    expect(await ReaderVoiceCommands.dispatchReader(const ReaderVoiceIntent(ReaderVoiceCommand.next)), isTrue);
    ReaderVoiceCommands.unregisterReader(old); ReaderVoiceCommands.unregisterReader(current);
    expect(await ReaderVoiceCommands.dispatchReader(const ReaderVoiceIntent(ReaderVoiceCommand.next)), isFalse);
  });
  testWidgets('uncertain spoken Surah offers choices and never starts audio before confirmation', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = _SpokenController();
    await tester.pumpWidget(MaterialApp(home: QuranHomeScreen(controller: controller))); await tester.pumpAndSettle();
    final pending = ReaderVoiceCommands.navigation.value!(const ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: 'playSurah', query: 'mu'));
    await tester.pumpAndSettle();
    final choices = find.descendant(of: find.byType(Dialog), matching: find.byType(ListTile));
    expect(choices, findsNWidgets(3)); expect(controller.played, isNull);
    await tester.tap(choices.at(1)); await tester.pumpAndSettle();
    expect(await pending, isTrue); expect(controller.played, 23);
    await tester.pumpWidget(const SizedBox()); controller.dispose();
  });

  testWidgets('shared navigation opens settings and resolves Surah in the existing reader', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = _VoiceFixtureController();
    final assistantVoice = ReaderVoiceCommands(startPlatform: (_, __, ___) async {}, stopPlatform: () async {});
    final navigator = GlobalKey<NavigatorState>();
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final pages = <int>[];
    Future<bool> reader(ReaderVoiceIntent intent) async {
      if (intent.command != ReaderVoiceCommand.page) return false;
      pages.add(intent.number!); return true;
    }
    ReaderVoiceCommands.registerReader(reader);
    addTearDown(() { ReaderVoiceCommands.unregisterReader(reader); controller.dispose(); assistantVoice.dispose(); });
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator,
      builder: (_, child) => ReaderVoiceAssistant(navigatorKey: navigator, voice: assistantVoice, child: child!),
      home: QuranHomeScreen(controller: controller)));
    await tester.pumpAndSettle();
    final mic = find.byKey(const ValueKey('reader-voice-toggle'));
    expect(mic, findsOneWidget);
    expect(tester.getBottomLeft(mic).dy, lessThanOrEqualTo(tester.getBottomLeft(find.byType(AppBar)).dy));
    expect(find.text('Voice control'), findsNothing);
    final handler = ReaderVoiceCommands.navigation.value!;
    expect(await handler(ReaderVoiceCommands.parseIntent('ترتیبات کھول دو')!), isTrue);
    await tester.pumpAndSettle(); expect(find.byType(QuranSettingsScreen), findsOneWidget);
    expect(await handler(const ReaderVoiceIntent(ReaderVoiceCommand.back)), isTrue);
    await tester.pumpAndSettle(); expect(find.byType(QuranSettingsScreen), findsNothing);
    expect(await handler(ReaderVoiceCommands.parseIntent('open Surah Fatiha')!), isTrue);
    expect(pages, [1]); expect(find.byType(QuranHomeScreen), findsOneWidget);
    expect(await handler(ReaderVoiceCommands.parseIntent('open ai studio')!), isFalse);
    final voice = ReaderVoiceCommands(startPlatform: (_, __, ___) async {}, stopPlatform: () async {});
    await voice.startIntent('en-US', (_) {});
    controller._audio.value = const ReaderAudioState.idle().copyWith(isPlaying: true);
    await tester.pump(); expect(voice.listening, isTrue); expect(ReaderVoiceCommands.canListen!(), isTrue);
    voice.dispose();
    await tester.pumpWidget(const SizedBox()); await tester.pump();
    expect(ReaderVoiceCommands.navigation.value, isNull); expect(tester.takeException(), isNull);
  });
  testWidgets('multilingual foreground recognition stays enabled until stopped', (tester) async {
    var stops = 0;
    final voice = ReaderVoiceCommands(startPlatform: (_, __, ___) async {}, stopPlatform: () async { stops++; });
    await voice.startIntent('auto', (_) {});
    await tester.pump(const Duration(minutes: 4, seconds: 59));
    expect(voice.listening, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(voice.listening, isTrue); expect(stops, 0);
    await voice.stop();expect(voice.listening,isFalse);expect(stops,1);
    voice.dispose();
  });
  for (final direction in [TextDirection.ltr, TextDirection.rtl]) {
    testWidgets('shared mic is explicit, preserves content space and stops in background $direction', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      late void Function(String) result;
      String? locale;
      final handled = <ReaderVoiceIntent>[];
      final voice = ReaderVoiceCommands(startPlatform: (l, r, _) async { locale = l; result = r; }, stopPlatform: () async {});
      ReaderVoiceCommands.navigation.value = (intent) async { handled.add(intent); return true; };
      final navigator = GlobalKey<NavigatorState>();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(MaterialApp(navigatorKey: navigator,
        builder: (_, child) => Directionality(textDirection: direction, child: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
          child: ReaderVoiceAssistant(navigatorKey: navigator, voice: voice, child: child!))),
        home: Scaffold(appBar: AppBar(actions: const [ReaderVoiceControlButton()]),
          body: const SizedBox.expand(key: ValueKey('reader-content')))));
      expect(locale, isNull);
      ReaderVoiceCommands.canListen = () => false;
      await tester.tap(find.byKey(const ValueKey('reader-voice-toggle'))); await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing); expect(locale, isNull);
      ReaderVoiceCommands.canListen = null;
      expect(tester.getBottomLeft(find.byKey(const ValueKey('reader-voice-toggle'))).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.byKey(const ValueKey('reader-content'))).dy));
      expect(tester.getBottomLeft(find.byKey(const ValueKey('reader-content'))).dy, 640);
      expect(find.text('Voice control'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('reader-voice-toggle'))); await tester.pumpAndSettle();
      await tester.tap(find.text('Enable microphone')); await tester.pumpAndSettle();
      expect(locale, 'auto', reason: 'listening=${voice.listening}, error=${voice.error}, lifecycle=${tester.binding.lifecycleState}, nav=${ReaderVoiceCommands.navigation.value}'); expect(voice.listening, isTrue);
      expect(find.byTooltip('Stop microphone'), findsOneWidget);
      result('ترتیبات کھول دو'); await tester.pumpAndSettle();
      expect(handled.single.target, 'settings');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle(); expect(voice.listening, isFalse);
      result('next page'); expect(handled.length, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox()); voice.dispose();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
  }
  for(final language in [ReaderLanguage.urdu,ReaderLanguage.arabic]) {
    for(final size in [const Size(360,740),const Size(740,360)]) {
      testWidgets('voice dialog fits actual ${language.name} large text $size', (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(()=>ReaderLocalization.instance.setLanguage(language));
        tester.view.physicalSize=size; tester.view.devicePixelRatio=1;
        addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
        final voice=ReaderVoiceCommands(startPlatform:(_,__,___) async {},stopPlatform:() async {});
        final navigator=GlobalKey<NavigatorState>(); ReaderVoiceCommands.navigation.value=(_) async=>true;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        try {
          await tester.pumpWidget(MaterialApp(navigatorKey:navigator,builder:(context,child)=>MediaQuery(
            data:MediaQuery.of(context).copyWith(textScaler:const TextScaler.linear(2)),child:Directionality(
              textDirection:TextDirection.rtl,child:ReaderVoiceAssistant(navigatorKey:navigator,voice:voice,child:child!))),
            home:Scaffold(appBar:AppBar(actions:const[ReaderVoiceControlButton()]),body:const Text('Reader'))));
          await tester.tap(find.byKey(const ValueKey('reader-voice-toggle'))); await tester.pumpAndSettle();
          expect(find.text(ReaderLocalization.instance.translate('Speak in English, Urdu or Arabic. No language selection is needed.')),findsOneWidget);
          expect(tester.getRect(find.byType(AlertDialog)).height,lessThanOrEqualTo(size.height));
          expect(tester.takeException(),isNull); expect(voice.listening,isFalse);
          await tester.tap(find.text(ReaderLocalization.instance.translate('Cancel'))); await tester.pumpAndSettle();
        } finally {
          await tester.pumpWidget(const SizedBox()); voice.dispose();
          await tester.runAsync(()=>ReaderLocalization.instance.setLanguage(ReaderLanguage.english));
        }
      });
    }
  }
}

class _VoiceFixtureController extends ChangeNotifier implements QuranReaderController {
  @override
  int navigationPageForSurahEntry(QuranSurahNavigationEntry entry) => entry.standardStartPage;
  int restoreCalls = 0;
  int revisionSaves = 0;
  final List<ReaderSurahRevision> _surahRevisions = [];
  @override
  Map<String, int> get readingTime => {};
  @override
  List<String> get customBookmarkFolders => [];
  @override
  List<ReaderSurahRevision> get surahRevisions => List.unmodifiable(_surahRevisions);
  @override
  List<QuranSurahNavigationEntry> get surahEntries => const [
    QuranSurahNavigationEntry(id: 1, nameSimple: 'Al-Fatihah', nameComplex: 'Al-Fatihah',
      nameArabic: 'الفاتحة', translatedName: 'The Opening', standardStartPage: 1, tajScanStartPage: 1),
    QuranSurahNavigationEntry(id: 2, nameSimple: 'Al-Baqarah', nameComplex: 'Al-Baqarah',
      nameArabic: 'البقرة', translatedName: 'The Cow', standardStartPage: 2, tajScanStartPage: 2),
  ];
  @override
  Future<void> setEasyMode(bool enabled) async {
    _experience.value = _experience.value.copyWith(easyMode: enabled);
  }
  @override
  Future<void> scheduleSurahRevision(int chapterId, int intervalDays, {DateTime? now}) async {
    revisionSaves++;
    final today = now ?? DateTime.now();
    _surahRevisions.removeWhere((entry) => entry.chapterId == chapterId);
    _surahRevisions.add(ReaderSurahRevision(chapterId: chapterId, intervalDays: intervalDays,
      dueDate: DateTime(today.year, today.month, today.day + intervalDays)));
    _page.value++;
  }

  final _settings =
      ValueNotifier<ReaderSettings>(const ReaderSettings.defaults());
  final _experience = ValueNotifier<ReaderExperienceSettings>(
      const ReaderExperienceSettings.defaults());
  final _page = ValueNotifier<int>(1);
  final _loading = ValueNotifier<bool>(false);
  final _audio = ValueNotifier<ReaderAudioState>(const ReaderAudioState.idle());
  final _ai =
      ValueNotifier<ReaderAiSettings>(const ReaderAiSettings.defaults());
  final _service = _VoiceFixtureAudio();
  @override
  ReaderSettings get settings => _settings.value;
  @override
  ReaderExperienceSettings get experienceSettings => _experience.value;
  @override
  ValueListenable<ReaderSettings> get settingsListenable => _settings;
  @override
  ValueListenable<ReaderExperienceSettings> get experienceListenable =>
      _experience;
  @override
  ValueListenable<int> get pageListenable => _page;
  @override
  ValueListenable<int> get contentListenable => _page;
  @override
  ValueListenable<bool> get loadingListenable => _loading;
  @override
  ValueListenable<ReaderAudioState> get audioListenable => _audio;
  @override
  ValueListenable<ReaderAiSettings> get aiSettingsListenable => _ai;
  @override
  ReaderAudioState get audioState => _audio.value;
  @override
  List<MushafEdition> get availableImageEditions => [MushafEdition.lines16];
  @override
  List<ReaderAdminAnnouncement> get adminAnnouncements => [];
  @override
  List<QuranChapterSummary> get chapters => [];
  @override
  List<QuranReciter> get reciters => [];
  @override
  QuranAudioService get audioPracticeService => _service;
  @override
  ReaderPreferences get readerPreferences => ReaderPreferences();
  @override
  ReaderReadingPlan get readingPlan => const ReaderReadingPlan.defaults();
  @override
  List<ReaderHifzReviewEntry> get hifzRevisionQueue => [];
  @override
  List<ReaderHifzReviewEntry> get hifzReviewEntries => [];
  @override
  int get remainingPages => 547;
  @override
  int get totalPages => 548;
  @override
  String get pageProgressLabel => 'Page 1 / 1439';
  @override
  String get spreadProgressLabel => 'Spread 1 / 720';
  @override
  int get dailyTargetPages => 8;
  @override
  String buildCurrentPageReference() => 'Page 1';
  @override
  String get readerSyncStatusLabel => 'Local data';
  @override
  Future<void> restoreStateBackupJson(String payload) async {
    restoreCalls++;
  }

  @override
  void dispose() {
    _settings.dispose();
    _experience.dispose();
    _page.dispose();
    _loading.dispose();
    _audio.dispose();
    _ai.dispose();
    _service.practice.dispose();
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation call) {
    final name = call.memberName;
    if (const [
      #currentChapterSummary,
      #selectedAudioChapter,
      #currentAudioVerse,
      #currentRecitationVerseKey,
      #chapterForId
    ].contains(name)) { return null; }
    if (const [#chapters, #reciters].contains(name)) { return []; }
    if (const [#isPlansPacksEnabled, #isAudioEnabled].contains(name)) {
      return true;
    }
    if (const [#currentPageNumber].contains(name)) { return 1; }
    if (const [#audioResumePositionMillis, #readingStreakCount, #totalPagesRead]
        .contains(name)) { return 0; }
    if (const [#recitationFollowStatus, #adminSyncBaseUrl].contains(name)) {
      return '';
    }
    if (call.isGetter &&
        (name.toString().startsWith('Symbol("is') ||
            name.toString().startsWith('Symbol("has'))) {
      return false;
    }
    if (call.isMethod) { return Future<void>.value(); }
    return super.noSuchMethod(call);
  }
}

class _VoiceFixtureAudio implements QuranAudioService {
  @override
  double get playbackSpeed => 1.0;

  @override
  final practice = ReaderAudioPractice(
      positions: const Stream.empty(),
      duration: () => null,
      source: () => null,
      playing: () => false,
      pause: () async {},
      seek: (_) async {},
      play: () {},
      loop: (_) async {},
      repeatChapter: () => false);
  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);
}


class _SpokenController extends _VoiceFixtureController {
  int? selected, played;
  @override List<QuranChapterSummary> get chapters => [
    for (final entry in [(67, 'Al-Mulk'), (23, 'Al-Muminun'), (73, 'Al-Muzzammil'), (74, 'Al-Muddaththir')])
      QuranChapterSummary(id: entry.$1, nameSimple: entry.$2, nameArabic: '', translatedName: '', revelationPlace: '', versesCount: 1, pages: const [1])];
  @override Future<void> selectAudioChapter(QuranChapterSummary chapter) async { selected = chapter.id; }
  @override Future<void> playSelectedSurah({bool forceReload = false}) async { played = selected; }
}
