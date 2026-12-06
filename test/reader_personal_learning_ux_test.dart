import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_flutter_app/app/app_theme.dart';
import 'package:my_flutter_app/app/reader_localization.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_growth_models.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_settings.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/controllers/quran_reader_controller.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/reader_personal_learning_screen.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_hifz_hint_view.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_searchable_dropdown.dart';

class _Controller extends ChangeNotifier implements QuranReaderController {
  final _settings=ValueNotifier<ReaderSettings>(const ReaderSettings.defaults());
  ReaderExperienceSettings experience=const ReaderExperienceSettings.defaults();
  int exactAttempts=0;
  @override ReaderSettings get settings=>_settings.value;
  @override ValueListenable<ReaderSettings> get settingsListenable=>_settings;
  @override ReaderExperienceSettings get experienceSettings=>experience;
  @override List<MushafEdition> get availableImageEditions=>[MushafEdition.lines16,MushafEdition.lines13];
  @override int get currentPageNumber=>1;
  @override int scanPageCountForEdition(MushafEdition edition)=>edition==MushafEdition.lines16?548:849;
  @override Future<bool> selectMushafEditionAtPersonalAyah(MushafEdition edition) async { exactAttempts++;return false; }
  @override Future<void> setLargerTextMode(bool enabled) async { experience=experience.copyWith(largerTextMode:enabled); }
  @override Future<void> setHighContrastMode(bool enabled) async { experience=experience.copyWith(highContrastMode:enabled); }
  @override Future<void> setPagePreset(PagePreset preset) async { _settings.value=settings.copyWith(pagePreset:preset,pagePresetEnabled:true); }
  @override void dispose() { _settings.dispose();super.dispose(); }
  @override dynamic noSuchMethod(Invocation invocation)=>super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final boundary=GlobalKey();
  setUpAll(() async {
    for(final family in ['WorkSans','Outfit','NotoNaskhArabic','NotoNastaliqUrdu']) {
      final bytes=await File('assets/fonts/$family.ttf').readAsBytes();
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });
  setUp(()=>SharedPreferences.setMockInitialValues({}));
  Future<void> pump(WidgetTester tester,_Controller controller,{ReaderLanguage language=ReaderLanguage.english,int tab=0,double scale=1}) async {
    final localization=ReaderLocalization(preferences:await SharedPreferences.getInstance());
    await localization.setLanguage(language);
    final base=AppTheme.light();
    final font=language==ReaderLanguage.urdu?AppTheme.urduFontFamily:language==ReaderLanguage.arabic?AppTheme.arabicFontFamily:AppTheme.bodyFontFamily;
    final theme=base.copyWith(textTheme:base.textTheme.apply(fontFamily:font),
      inputDecorationTheme:base.inputDecorationTheme.copyWith(
        labelStyle:base.inputDecorationTheme.labelStyle?.copyWith(fontFamily:font),
        floatingLabelStyle:base.inputDecorationTheme.floatingLabelStyle?.copyWith(fontFamily:font),
        helperStyle:base.inputDecorationTheme.helperStyle?.copyWith(fontFamily:font),
        hintStyle:base.inputDecorationTheme.hintStyle?.copyWith(fontFamily:font),
        counterStyle:base.inputDecorationTheme.counterStyle?.copyWith(fontFamily:font)),
      filledButtonTheme:FilledButtonThemeData(style:base.filledButtonTheme.style?.copyWith(
        textStyle:WidgetStatePropertyAll(base.textTheme.labelLarge?.copyWith(fontFamily:font)))),
      textButtonTheme:TextButtonThemeData(style:base.textButtonTheme.style?.copyWith(
        textStyle:WidgetStatePropertyAll(base.textTheme.labelLarge?.copyWith(fontFamily:font)))),
      appBarTheme:base.appBarTheme.copyWith(titleTextStyle:base.appBarTheme.titleTextStyle?.copyWith(fontFamily:font)),
      tabBarTheme:base.tabBarTheme.copyWith(labelStyle:base.tabBarTheme.labelStyle?.copyWith(fontFamily:font),
        unselectedLabelStyle:base.tabBarTheme.unselectedLabelStyle?.copyWith(fontFamily:font)));
    await tester.pumpWidget(ReaderLocalizationScope(localization:localization,child:MaterialApp(
      theme:theme,locale:localization.locale,supportedLocales:const [Locale('en'),Locale('ur'),Locale('ar')],
      localizationsDelegates:GlobalMaterialLocalizations.delegates,
      builder:(context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(textScaler:TextScaler.linear(scale)),child:child!),
      home:RepaintBoundary(key:boundary,child:ReaderPersonalLearningScreen(controller:controller,initialTab:tab)))));
    await tester.pumpAndSettle();
  }
  Future<void> scrollTo(WidgetTester tester,String text,String tab) async {
    final scroll=find.descendant(of:find.byKey(PageStorageKey('personal-$tab')),matching:find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text(text),200,scrollable:scroll,maxScrolls:40);await tester.pumpAndSettle();
  }
  testWidgets('exact edition action reports unavailable without replacing current edition',(tester) async {
    final c=_Controller();await pump(tester,c);
    final selector=tester.widgetList<ReaderSearchableDropdown<MushafEdition>>(find.byType(ReaderSearchableDropdown<MushafEdition>)).first;
    selector.onChanged!(MushafEdition.lines13);await tester.pumpAndSettle();
    await scrollTo(tester,'Switch at my saved Ayah','mushaf');await tester.tap(find.text('Switch at my saved Ayah'));await tester.pumpAndSettle();
    expect(c.exactAttempts,1);expect(c.settings.mushafEdition,MushafEdition.lines16);
    expect(find.text('Exact Ayah match unavailable. Your edition was not changed.'),findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());c.dispose();
  });
  testWidgets('comfort setup applies existing preferences and preserves easy-mode large text',(tester) async {
    final c=_Controller()..experience=const ReaderExperienceSettings.defaults().copyWith(easyMode:true);
    await pump(tester,c,tab:3);
    await scrollTo(tester,'Apply reading comfort','reading');await tester.tap(find.text('Apply reading comfort'));await tester.pumpAndSettle();
    expect(c.experienceSettings.largerTextMode,isTrue);expect(c.settings.pagePresetEnabled,isTrue);
    expect(find.text('Reading comfort saved.'),findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());c.dispose();
  });
  for(final language in [ReaderLanguage.urdu,ReaderLanguage.arabic]) {
    testWidgets('${language.name} tabs remain scrollable at large text on a narrow phone',(tester) async {
      tester.view.physicalSize=const Size(360,800);tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
      final c=_Controller();await pump(tester,c,language:language,scale:1.6);
      for(var i=0;i<4;i++) {
        final context=tester.element(find.byType(TabBar));
        DefaultTabController.of(context).index=i;await tester.pumpAndSettle();
        expect(tester.takeException(),isNull);
        const output=String.fromEnvironment('LEARNING_QA_DIR');
        if(output.isNotEmpty) await tester.runAsync(() async {
          final image=await (boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
          final data=await image.toByteData(format:ui.ImageByteFormat.png);
          await Directory(output).create(recursive:true);
          await File('$output/${language.name}-tab-$i.png').writeAsBytes(data!.buffer.asUint8List());image.dispose();
        });
      }
      await tester.pumpWidget(const SizedBox.shrink());c.dispose();
    });
  }
  testWidgets('personal hint hides the scan and reveals only a user-marked region',(tester) async {
    final bytes=(await tester.runAsync(() async {
      final recorder=ui.PictureRecorder();final canvas=Canvas(recorder);
      canvas.drawColor(Colors.white,BlendMode.src);final picture=recorder.endRecording();
      final image=await picture.toImage(100,150);final data=(await image.toByteData(format:ui.ImageByteFormat.png))!;
      final bytes=Uint8List.fromList(data.buffer.asUint8List(data.offsetInBytes,data.lengthInBytes));image.dispose();picture.dispose();return bytes;
    }))!;
    final key=GlobalKey();
    Future<void> render(int reveal) async {
      await tester.pumpWidget(MaterialApp(home:Center(child:RepaintBoundary(key:key,child:SizedBox(width:200,height:300,
        child:ReaderHifzHintView(bytes:bytes,word:const Rect.fromLTRB(.5,.2,.7,.3),line:const Rect.fromLTRB(.1,.18,.9,.35),reveal:reveal))))));
      await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:100)));await tester.pumpAndSettle();
    }
    Future<ByteData> pixels() async {
      late ByteData result;
      await tester.runAsync(() async { final im=await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
        result=(await im.toByteData(format:ui.ImageByteFormat.rawRgba))!;im.dispose(); });return result;
    }
    await render(0);final hidden=await pixels();
    expect(hidden.getUint8((75*200+120)*4),lessThan(100));
    await render(1);final hint=await pixels();expect(hint.getUint8((75*200+120)*4),255);
    expect(hint.getUint8((150*200+120)*4),lessThan(100));
    await render(3);final all=await pixels();expect(all.getUint8((150*200+120)*4),255);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
