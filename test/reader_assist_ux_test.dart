import 'package:my_flutter_app/features/quran_reader/data/services/reader_interruption_service.dart';
import 'dart:async';
import 'dart:ui' as ui;
import 'package:archive/archive.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_flutter_app/core/services/reader_voice_commands.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_worksheet_service.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_interruption_sheet.dart';
import 'reader_scan_match_test.dart' as fixtures;
import 'package:my_flutter_app/features/quran_reader/data/services/reader_page_pin_store.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_page_pin_overlay.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/reader_practice_screen.dart';
import 'package:my_flutter_app/core/storage/reader_profile_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:my_flutter_app/app/reader_localization.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/reader_together_screen.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/reader_scan_match_screen.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/controllers/quran_reader_controller.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_settings.dart';
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('voice accepts explicit localized commands only',() {
    expect(ReaderVoiceCommands.parse('next page.'),ReaderVoiceCommand.next);
    expect(ReaderVoiceCommands.parse('پچھلا صفحہ'),ReaderVoiceCommand.previous);
    expect(ReaderVoiceCommands.parse('حفظ علامة'),ReaderVoiceCommand.bookmark);
    expect(ReaderVoiceCommands.parse('please next page in this conversation'),isNull);
    expect(ReaderVoiceCommands.parse(''),isNull);
    expect(ReaderVoiceCommands.parseIntent('افتح الإعدادات')?.target, 'settings');
    expect(ReaderVoiceCommands.parseIntent('بک مارکس کھول دو')?.target, 'bookmarks');
  });
  test('microphone ownership, stale results, duplicate commands and errors are safe',() async {
    void Function(String)? deliver;
    void Function(String)? fail;
    var stopped=0; final commands=<ReaderVoiceCommand>[];
    final voice=ReaderVoiceCommands(startPlatform:(locale,result,error) async { deliver=result;fail=error; },stopPlatform:() async { stopped++; });
    await voice.start('en-US',commands.add);
    final old=deliver!;
    deliver!('next page');deliver!('next page');deliver!('bookmark');
    expect(commands,[ReaderVoiceCommand.next,ReaderVoiceCommand.bookmark]);
    await voice.stop();old('previous page');expect(commands.length,2);
    await voice.start('en-US',commands.add);old('previous page');expect(commands.length,2);
    fail!('Microphone stopped.');await Future<void>.delayed(Duration.zero);
    expect(voice.listening,false);expect(voice.error,'Microphone stopped.');
    expect(stopped,greaterThanOrEqualTo(2));voice.dispose();
  });
  test('stop never waits for pending microphone permission and invalidates late callbacks',() async {
    final pending=Completer<void>();void Function(String)? deliver;var stops=0;
    final voice=ReaderVoiceCommands(startPlatform:(locale,result,error) { deliver=result;return pending.future; },stopPlatform:()async {stops++;});
    var commands=0;final started=voice.start('en-US',(_)=>commands++);
    await Future<void>.delayed(Duration.zero);
    await voice.stop().timeout(const Duration(seconds:1));expect(stops,1);pending.complete();await started;
    deliver!('next page');expect(commands,0);expect(stops,1);expect(voice.listening,false);voice.dispose();
  });
  test('saved marker recap requires the exact original image identity',() async {
    final bytes=await fixtures.image();
    final codec=await ui.instantiateImageCodec(bytes);final frame=await codec.getNextFrame();codec.dispose();
    final identity=await fingerprintReaderScan(frame.image);frame.image.dispose();
    ReaderPagePin pin(String digest)=>ReaderPagePin(id:'abcdefghijklmnop',imageIdentity:digest,x:.2,y:.5,kind:ReaderPagePinKind.readingPosition,note:'',createdAt:'2026-11-27',updatedAt:'2026-11-27');
    expect(await ReaderInterruptionSheet.savedMarkerCrop(bytes,[pin('a'*64)]),isNull);
    final crop=await ReaderInterruptionSheet.savedMarkerCrop(bytes,[pin(identity)]);
    expect(crop,isNotNull);expect(crop!.length,greaterThan(0));
  });
  test('worksheet has separate instructions page and unmodified scan dimensions',() async {
    final bytes=await fixtures.image();
    final pdf=await ReaderWorksheetService.create(scans:[bytes],instructions:'Revise this original page.');
    final text=latin1.decode(pdf);
    expect(text,startsWith('%PDF-1.4')); expect(text,contains('/Count 2'));
    expect(text,contains('/Width 192 /Height 256'));
    final match=RegExp(r'/Width 192 /Height 256[^>]+/Length (\d+) >>\nstream\n').firstMatch(text)!;
    final compressed=pdf.sublist(match.end,match.end+int.parse(match.group(1)!));
    final rgb=const ZLibDecoder().decodeBytes(compressed);
    final codec=await ui.instantiateImageCodec(bytes);final frame=await codec.getNextFrame();codec.dispose();
    final rgba=(await frame.image.toByteData(format:ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();frame.image.dispose();
    final expected=<int>[];
    for(int i=0;i<rgba.length;i+=4) {expected.addAll(rgba.sublist(i,i+3));}
    expect(rgb,orderedEquals(expected));
    await expectLater(ReaderWorksheetService.create(scans:[],instructions:''),throwsFormatException);
    await expectLater(ReaderWorksheetService.create(scans:[bytes],instructions:'',cancelled:()=>true),throwsStateError);
  });
  testWidgets('journal UI saves a private action and remains usable at large text',(tester) async {
    SharedPreferences.setMockInitialValues({});await ReaderProfileStore.instance.load();
    await tester.pumpWidget(const MaterialApp(home:ReaderPracticeScreen(initialReference:'1:1')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save action'));await tester.tap(find.text('Save action'));await tester.pumpAndSettle();
    expect(find.text('Invalid private journal entry.'),findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1),'Be kind to my family');
    await tester.ensureVisible(find.text('Save action'));await tester.tap(find.text('Save action'));await tester.pumpAndSettle();
    expect(find.text('Be kind to my family'),findsOneWidget);
    expect(find.byType(CheckboxListTile),findsOneWidget);expect(find.text('Invalid private journal entry.'),findsNothing);expect(tester.takeException(),isNull);
  });
  for(final language in [ReaderLanguage.english,ReaderLanguage.urdu,ReaderLanguage.arabic]) {
    testWidgets('new tool forms support large text and ${language.name}',(tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs=await tester.runAsync(SharedPreferences.getInstance);
      final localization=ReaderLocalization(preferences:prefs);
      await tester.runAsync(()=>localization.setLanguage(language));
      await tester.binding.setSurfaceSize(const Size(360,640));
      addTearDown(()=>tester.binding.setSurfaceSize(null));
      final controller=_AssistController();addTearDown(controller.dispose);
      Future<void> show(Widget screen) async {
        await tester.pumpWidget(ReaderLocalizationScope(localization:localization,child:MaterialApp(locale:localization.locale,
          supportedLocales:const [Locale('en'),Locale('ur'),Locale('ar')],
          localizationsDelegates:GlobalMaterialLocalizations.delegates,
          home:MediaQuery(data:const MediaQueryData(size:Size(360,640),textScaler:TextScaler.linear(1.8)),child:screen))));
        await tester.pumpAndSettle();expect(tester.takeException(),isNull);
      }
      await show(ReaderPracticeScreen(controller:controller));
      await tester.tap(find.widgetWithText(Tab,tr(tester.element(find.byType(Tab).last),'Worksheets')));
      await tester.pumpAndSettle();expect(DefaultTabController.of(tester.element(find.byType(TabBar))).index,1);
      expect(tester.takeException(),isNull);
      await show(ReaderTogetherScreen(controller:controller));
      final joinLabel=tr(tester.element(find.byType(ListView)),'Join session');
      final scroll=find.descendant(of:find.byType(ListView),matching:find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text(joinLabel),200,scrollable:scroll);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,joinLabel)).onPressed,isNull);
      await tester.ensureVisible(find.byType(CheckboxListTile));await tester.tap(find.byType(CheckboxListTile));await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text(joinLabel),200,scrollable:scroll);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,joinLabel)).onPressed,isNotNull);
      await show(ReaderScanMatchScreen(controller:controller));
      expect(find.byType(OutlinedButton),findsNWidgets(2));
      await tester.pumpWidget(const SizedBox.shrink());await tester.pumpAndSettle();

    });
  }
  testWidgets('page-only recovery stays honest and large RTL text has no overflow',(tester) async {
    await tester.pumpWidget(MaterialApp(home:MediaQuery(data:const MediaQueryData(size:Size(360,640),textScaler:TextScaler.linear(2)),
      child:Directionality(textDirection:TextDirection.rtl,child:Scaffold(body:ReaderInterruptionSheet(page:10))))));
    expect(find.textContaining('Save a reading-position pin'),findsOneWidget);
    expect(find.textContaining('Around your manually'),findsNothing);
    expect(tester.takeException(),isNull);
  });
  test('unexpected exits recover immediately but clean exits retain the recap delay', () async {
    SharedPreferences.setMockInitialValues({});
    var now = DateTime.utc(2026, 12, 4, 12);
    final recovery = ReaderInterruptionService(profileId: ReaderProfileStore.instance.activeId, now: () => now);
    await recovery.save(edition: '16', page: 42, active: true);
    expect(await recovery.shouldOffer(edition: '16', page: 42), isTrue);
    expect(await recovery.shouldOffer(edition: '16', page: 43), isFalse);
    await recovery.save(edition: '16', page: 42);
    expect(await recovery.shouldOffer(edition: '16', page: 42), isFalse);
    now = now.add(const Duration(minutes: 1));
    expect(await recovery.shouldOffer(edition: '16', page: 42), isTrue);
    await recovery.acknowledge();
    expect(await recovery.shouldOffer(edition: '16', page: 42), isFalse);
    await recovery.save(edition: '16', page: 42, active: true);
    now = now.add(const Duration(days: 31));
    expect(await recovery.shouldOffer(edition: '16', page: 42), isFalse);
  });


}

class _AssistController extends ChangeNotifier implements QuranReaderController {
  @override ReaderSettings get settings=>const ReaderSettings.defaults();
  @override int get currentPageNumber=>1;
  @override String get adminSyncBaseUrl=>'https://server.invalid';
  @override int scanPageCountForEdition(MushafEdition edition)=>548;
  @override dynamic noSuchMethod(Invocation invocation)=>super.noSuchMethod(invocation);
}
