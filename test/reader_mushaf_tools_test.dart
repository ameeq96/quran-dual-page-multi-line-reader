import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_flutter_app/app/reader_localization.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_mushaf_tools_service.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_offline_audit_service.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_pack_transfer_service.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_offline_pack_service.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_audio_service.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_asset_resolver.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_page.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_reciter.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_settings.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/controllers/quran_reader_controller.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/models/reader_audio_state.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/screens/reader_mushaf_tools_screen.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_scan_magnifier.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_zoom_viewport.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Uint8List png;
  var active = 'default';
  ReaderMushafToolsService store([String id='default']) => ReaderMushafToolsService(profileId:id,activeProfileId:()=>active);
  setUpAll(() async {
    final recorder=ui.PictureRecorder();
    Canvas(recorder).drawRect(const Rect.fromLTWH(0,0,20,30),Paint()..color=Colors.white);
    final picture=recorder.endRecording();
    final image=await picture.toImage(20,30);
    final data=(await image.toByteData(format:ui.ImageByteFormat.png))!;
    png=data.buffer.asUint8List(data.offsetInBytes,data.lengthInBytes);
    image.dispose(); picture.dispose();
  });
  setUp(() { active='default'; SharedPreferences.setMockInitialValues({}); });
  final digest=List.filled(64,'a').join();
  test('printed samples do not infer unknown pages or accept conflicting personal anchors',() async {
    final s=store();await s.load();
    await s.saveAnchor(edition:'16_lines',reference:'1:1',page:1,pageCount:548,sha256:digest);
    await s.saveAnchor(edition:'16_lines',reference:'2:1',page:2,pageCount:548,sha256:digest);
    await s.saveAnchor(edition:'13_lines',reference:'1:1',page:1,pageCount:849,sha256:digest);
    final result=s.matchPrintedSamples({'1:1':1,'2:1':2},{'16_lines':548,'13_lines':849});
    expect(result.first,(edition:'16_lines',matches:2,missing:0));
    expect(result.last,(edition:'13_lines',matches:1,missing:1));
    expect(s.matchPrintedSamples({'1:1':1,'2:1':3},{'16_lines':548}),isEmpty);
    expect(s.matchPrintedSamples({'1:1':1,'2:1':2},{'16_lines':549}),isEmpty);
    expect(()=>s.matchPrintedSamples({'2:2':2,'1:1':1},{'16_lines':548}),throwsFormatException);
    s.dispose();
  });
  Future<Uint8List> transfer() => ReaderPackTransferService.encode(edition:'16_lines',folderName:'16_lines',
    sourceVersion:'v1',leading:1,trailing:1,logicalPages:2,pages:{1:png,2:png,3:png,4:png});
  Uint8List rewrite(Uint8List original,void Function(Map<String,dynamic>) change) {
    final size=ByteData.sublistView(original).getUint32(4,Endian.little);
    final map=Map<String,dynamic>.from(jsonDecode(utf8.decode(original.sublist(8,8+size)))); change(map);
    final header=utf8.encode(jsonEncode(map));
    final prefix=ByteData(8)..setUint32(4,header.length,Endian.little);
    prefix.buffer.asUint8List().setRange(0,4,[81,82,80,49]);
    return (BytesBuilder()..add(prefix.buffer.asUint8List())..add(header)..add(original.sublist(8+size))).takeBytes();
  }
  test('personal anchors isolate profiles, serialize writes and require exact page layout',() async {
    final a=store(), b=store(); await a.load();
    await Future.wait([
      a.saveAnchor(edition:'16_lines',reference:'2:153',page:20,pageCount:548,sha256:digest),
      b.saveAnchor(edition:'13_lines',reference:'2:153',page:30,pageCount:849,sha256:digest),
    ]);
    await a.load(); expect(a.anchors.length,2);
    expect(a.anchorForReference('13_lines','2:153',849)?['page'],30);
    expect(a.anchorForReference('13_lines','2:153',850),isNull);
    expect(a.anchorForPage('16_lines',20,548)?['reference'],'2:153');
    final copy=a.anchors.first; copy['page']=500;
    expect(a.anchorForPage('16_lines',20,548),isNotNull);
    active='p_bbbbbbbbbbbbbbbbbbbbbbbb'; final other=store(active); await other.load(); expect(other.anchors,isEmpty);
    await expectLater(a.savePair('1:1','1:2'),throwsStateError);
    a.dispose(); b.dispose(); other.dispose();
  });
  test('invalid or changed anchors never replace persisted valid data',() async {
    final a=store(); await a.load();
    await a.saveAnchor(edition:'16_lines',reference:'1:1',page:1,pageCount:548,sha256:digest);
    final prefs=await SharedPreferences.getInstance(), before=(await SharedPreferences.getInstance()).getString('reader.mushafTools.v1');
    for(final reference in ['1:8','114:7','01:1']) {
      await expectLater(a.saveAnchor(edition:'16_lines',reference:reference,page:1,pageCount:548,sha256:digest),throwsFormatException);
    }
    await expectLater(a.saveAnchor(edition:'../x',reference:'1:1',page:1,pageCount:548,sha256:digest),throwsFormatException);
    await expectLater(a.saveAnchor(edition:'16_lines',reference:'1:1',page:549,pageCount:548,sha256:digest),throwsFormatException);
    await expectLater(a.saveAnchor(edition:'16_lines',reference:'1:1',page:1,pageCount:548,sha256:'short'),throwsFormatException);
    expect(prefs.getString('reader.mushafTools.v1'),before); a.dispose();
  });
  test('one anchor per edition page or Ayah and corrupt saved data is preserved',() async {
    final a=store(); await a.load();
    await a.saveAnchor(edition:'16_lines',reference:'1:1',page:1,pageCount:548,sha256:digest);
    await a.saveAnchor(edition:'16_lines',reference:'1:2',page:1,pageCount:548,sha256:digest);
    expect(a.anchors.single['reference'],'1:2');
    final prefs=await SharedPreferences.getInstance(); await prefs.setString('reader.mushafTools.v1','broken');
    await expectLater(a.load(),throwsFormatException);
    await expectLater(a.savePair('1:1','1:2'),throwsFormatException);
    expect(prefs.getString('reader.mushafTools.v1'),'broken'); a.dispose();
  });
  test('printed references save only explicit samples and pairs deduplicate in either order',() async {
    final a=store(); await a.load();
    await a.savePrintedProfile(name:'My copy',edition:'16_lines',publisher:'User supplied',samples:{1:5,10:18});
    final entry=a.printedProfiles.single; expect(entry['samples'],{'1':5,'10':18});
    expect((entry['samples'] as Map).containsKey('2'),isFalse);
    await expectLater(a.savePrintedProfile(name:'Invalid',edition:'16_lines',publisher:'',samples:{0:1}),throwsFormatException);
    await a.savePair('1:1','1:2',note:'Repeat'); await a.savePair('1:2','1:1',note:'Again');
    expect(a.pairs.length,1); expect(a.pairs.single['note'],'Again');
    await expectLater(a.savePair('1:1','1:1'),throwsFormatException);
    await expectLater(a.savePair('2:287','1:1'),throwsFormatException);
    await a.removePair('1:1','1:2'); expect(a.pairs,isEmpty); a.dispose();
  });
  test('literal comparison keeps Arabic diacritics and handles inserted words',() {
    const left='قُلْ  هُوَ اللَّهُ أَحَدٌ',right='قُلْ هُوَ اللَّهُ الصَّمَدُ';
    final difference=ReaderMushafToolsService.differingWords(left,right);
    expect(difference.left,{3}); expect(difference.right,{3}); expect(left,'قُلْ  هُوَ اللَّهُ أَحَدٌ');
    expect(ReaderMushafToolsService.differingWords('a b','a x b').right,{1});
    expect(ReaderMushafToolsService.differingWords(left,left).left,isEmpty);
  });
  test('scan package roundtrip preserves original bytes and raw leading/trailing numbering',() async {
    final encoded=await transfer(); final decoded=ReaderPackTransferService.decode(encoded);
    expect(decoded.edition,'16_lines'); expect(decoded.logicalPages,2); expect(decoded.leading,1); expect(decoded.trailing,1);
    expect(decoded.pages.keys,[1,2,3,4]); expect(decoded.pages[2],png); expect(decoded.importedVersion,startsWith('shared_'));
    expect(utf8.decode(encoded,allowMalformed:true),isNot(contains('reader.profile')));
  });
  test('transfer rejects checksum changes, truncated bytes, trailing data and oversized header',() async {
    final original=await transfer(), changed=Uint8List.fromList(await transfer()); changed[changed.length-1]^=1;
    expect(()=>ReaderPackTransferService.decode(changed),throwsFormatException);
    expect(()=>ReaderPackTransferService.decode(Uint8List.sublistView(original,0,original.length-1)),throwsFormatException);
    expect(()=>ReaderPackTransferService.decode(Uint8List.fromList([...original,0])),throwsFormatException);
    final header=Uint8List.fromList(original); ByteData.sublistView(header).setUint32(4,0xffffffff,Endian.little);
    expect(()=>ReaderPackTransferService.decode(header),throwsFormatException);
  });
  test('transfer rejects traversal, private fields, duplicate and missing reading pages',() async {
    final original=await transfer();
    for(final change in <void Function(Map<String,dynamic>)>[
      (m)=>m['folderName']='../../escape', (m)=>m['edition']='../escape',
      (m)=>m['profiles']={'private':'data'}, (m)=>(m['pages'] as List)[1]['number']=1,
      (m)=>(m['pages'] as List)[1]['number']=0,
      (m)=>(m['pages'] as List)[1]['number']=8,
    ]) { expect(()=>ReaderPackTransferService.decode(rewrite(original,change)),throwsFormatException); }
    await expectLater(ReaderPackTransferService.encode(edition:'16_lines',folderName:'16_lines',sourceVersion:'v1',leading:1,trailing:1,logicalPages:2,pages:{1:png,2:png,4:png}),throwsFormatException);
  });
  test('native import publishes complete scans and cancellation preserves the previous pack',() async {
    final root=await Directory.systemTemp.createTemp('reader-transfer-test-');
    try {
      final service=QuranOfflinePackService(documentsDirectory:root,temporaryDirectory:root);
      final pack=ReaderPackTransferService.decode(await transfer());
      final imported=await service.importSharedScans(pack);
      expect(imported.availableImportedPages,[1,2,3,4]);
      final path=service.localFilePathForPage(edition:MushafEdition.lines16,pack:imported.toRemoteAssetPack(),importedPageNumber:2)!;
      expect(await File(path).readAsBytes(),png);
      final reloaded=QuranOfflinePackService(documentsDirectory:root,temporaryDirectory:root);
      expect((await reloaded.loadDownloadedZipPacks())[MushafEdition.lines16]?.version,pack.importedVersion);
      var stop=false;
      await expectLater(service.importSharedScans(pack,cancelled:()=>stop,onProgress:(done,total) { if(done>pack.pages.length) stop=true; }),throwsStateError);
      expect(await File(path).readAsBytes(),png);
      expect((await Directory('${root.path}/quran_offline_packs').list().toList()).whereType<Directory>().where((d)=>d.path.contains('.incoming')),isEmpty);
      final outgoing=await service.scansForLocalTransfer(edition:MushafEdition.lines16,seedSource:path,leading:1);
      expect(outgoing.pages.keys.toSet(),{1,2,3,4}); expect(outgoing.pages[2],png);
    } finally { await root.delete(recursive:true); }
  });
  test('local pack reload replaces cached bundled paths without restarting the resolver',() async {
    final root=await Directory.systemTemp.createTemp('reader-reload-test-');
    const channel=MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel,(call) async=>root.path);
    try {
      final resolver=QuranAssetResolver(); await resolver.initialize();
      final before=resolver.assetPathForEditionPage(MushafEdition.lines16,1);
      final service=QuranOfflinePackService(documentsDirectory:root,temporaryDirectory:root);
      final pack=await service.importSharedScans(ReaderPackTransferService.decode(await transfer()));
      await resolver.reloadLocalPackIndex();
      final after=resolver.assetPathForEditionPage(MushafEdition.lines16,1);
      expect(after,isNot(before)); expect(after,contains(pack.version)); expect(after,endsWith('002.png'));
      expect(resolver.imagePageCountForEdition(MushafEdition.lines16),2);
      expect(await File(after!).readAsBytes(),png);
    } finally {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel,null);
      await root.delete(recursive:true);
    }
  });
  test('offline audit checks every page, reports corrupt/missing and does not fetch remote URLs',() async {
    final calls=<String>[];
    final service=ReaderOfflineAuditService(readBytes:(source,max) async { calls.add(source); return source=='missing' ? null : Uint8List.fromList([source=='broken' ? 0 : 1]); },
      decodeImage:(bytes) async { if(bytes.first==0) throw const FormatException(); });
    final pages=[for(final source in ['ok','missing','broken','last']) QuranPage(number:['ok','missing','broken','last'].indexOf(source)+1,isLeftPage:false,contentType:QuranPageContentType.image,assetPath:source)];
    final report=await service.check(pages:pages);
    expect(calls,['ok','missing','broken','last']); expect(report.rows.map((r)=>r.status),['ready','missing','unreadable','ready']); expect(report.complete,isFalse);
    expect(await ReaderOfflineAuditService().localBytes('https://invalid.test/scan.png'),isNull);
  });
  test('offline audit never calls an incomplete or stopped selection ready',() async {
    var stop=false; final service=ReaderOfflineAuditService(readBytes:(source,max) async=>png,decodeImage:(_)async{});
    final pages=[for(var p=1;p<=3;p++) QuranPage(number:p,isLeftPage:false,contentType:QuranPageContentType.image,assetPath:'test')];
    final cancelled=await service.check(pages:pages,cancelled:()=>stop,onProgress:(_,__)=>stop=true);
    expect(cancelled.complete,isFalse); expect(cancelled.rows.length,1);
    expect((await service.check(pages:pages)).complete,isTrue);
  });
  test('audio validator catches truncated frames instead of accepting file presence',() {
    final frame=Uint8List(417)..setRange(0,4,[0xff,0xfb,0x90,0]);
    final audio=Uint8List.fromList([...frame,...frame]);
    expect(ReaderOfflineAuditService.mp3IsComplete(audio),isTrue);
    expect(ReaderOfflineAuditService.mp3IsComplete(Uint8List.sublistView(audio,0,audio.length-1)),isFalse);
    expect(ReaderOfflineAuditService.mp3IsComplete(png),isFalse);
  });
  for(final size in [const Size(390,844),const Size(844,390)]) {
    testWidgets('magnifier reserves its own strip without duplicating or covering page at $size',(tester) async {
      await tester.binding.setSurfaceSize(size); addTearDown(()=>tester.binding.setSurfaceSize(null));
      const key=ValueKey('original-scan');
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:ReaderScanMagnifier(enabled:true,
        child:const SizedBox.expand(key:key,child:ColoredBox(color:Colors.white))))));
      final page=tester.getRect(find.byKey(key)),lens=tester.getRect(find.byKey(const ValueKey('reader-scan-magnifier-strip')));
      expect(page.bottom,lessThanOrEqualTo(lens.top)); expect(find.byKey(key),findsOneWidget); expect(tester.takeException(),isNull);
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:ReaderScanMagnifier(enabled:true,isCurrent:()=>false,child:const SizedBox(key:key)))));
      expect(find.byKey(const ValueKey('reader-scan-magnifier-strip')),findsNothing); expect(tester.takeException(),isNull);
    });
  }
  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('zoom and magnifier lock page swipes until both are off at $size', (tester) async {
      final controller = PageController();
      final current = ValueNotifier(0);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReaderMagnifierPageLock(
        builder: (physics) => PageView.builder(
          controller: controller, physics: physics, reverse: true, itemCount: 3,
          onPageChanged: (index) => current.value = index,
          itemBuilder: (context, index) => ReaderZoomViewport(
            key: ValueKey('viewport-$index'), rememberZoomKey: 'magnifier-lock-${size.width}',
            visibilityListenable: current, isCurrent: () => current.value == index,
            onZoomChanged: (_) {}, child: SizedBox.expand(key: ValueKey('scan-$index'),
              child: const ColoredBox(color: Colors.white)),
          ),
        ),
      ))));
      await tester.pumpAndSettle();
      Future<void> toggle() async {
        await tester.tap(find.byTooltip('Line magnifier').hitTestable());
        await tester.pumpAndSettle();
      }
      await toggle();
      expect(tester.widget<PageView>(find.byType(PageView)).physics, isA<NeverScrollableScrollPhysics>());
      await tester.dragFrom(tester.getCenter(find.byKey(const ValueKey('scan-0'))), Offset(size.width * .75, 0));
      await tester.pumpAndSettle();
      expect(current.value, 0); expect(controller.page, closeTo(0, .001));
      await toggle();
      expect(tester.widget<PageView>(find.byType(PageView)).physics, isNot(isA<NeverScrollableScrollPhysics>()));
      await tester.tap(find.byTooltip('Zoom in').hitTestable()); await tester.pumpAndSettle();
      expect(tester.widget<PageView>(find.byType(PageView)).physics, isA<NeverScrollableScrollPhysics>());
      final zoom = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer).hitTestable().first);
      final beforePan = zoom.transformationController!.value.clone();
      await tester.drag(find.byKey(const ValueKey('scan-0')), Offset(size.width * .3, 0));
      await tester.pumpAndSettle();
      expect(current.value, 0); expect(controller.page, closeTo(0, .001));
      expect(zoom.transformationController!.value, isNot(beforePan));
      await toggle(); await toggle();
      expect(tester.widget<PageView>(find.byType(PageView)).physics, isA<NeverScrollableScrollPhysics>());
      expect(zoom.transformationController!.value.getMaxScaleOnAxis(), greaterThan(1));
      final reset = find.byTooltip('Reset zoom').hitTestable();
      await tester.ensureVisible(find.byTooltip('Reset zoom').first); await tester.pumpAndSettle();
      await tester.tap(reset); await tester.pumpAndSettle();
      expect(tester.widget<PageView>(find.byType(PageView)).physics, isNot(isA<NeverScrollableScrollPhysics>()));
      await tester.drag(find.byKey(const ValueKey('scan-0')), Offset(size.width * .75, 0));
      await tester.pumpAndSettle(); expect(current.value, 1);
      // A page selected by another navigation control must not inherit a stale lock.
      await tester.tap(find.byTooltip('Zoom in').hitTestable()); await tester.pumpAndSettle();
      await toggle();
      await tester.ensureVisible(find.byTooltip('Reset zoom').first); await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Reset zoom').hitTestable()); await tester.pumpAndSettle();
      expect(tester.widget<PageView>(find.byType(PageView)).physics, isA<NeverScrollableScrollPhysics>());
      controller.jumpToPage(2); await tester.pumpAndSettle();
      expect(tester.widget<PageView>(find.byType(PageView)).physics, isNot(isA<NeverScrollableScrollPhysics>()));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink()); controller.dispose(); current.dispose();
    });
  }
  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('incoming page lock never interrupts an ongoing page drag at $size', (tester) async {
      final controller = PageController();
      final current = ValueNotifier(0);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReaderMagnifierPageLock(
        builder: (physics) => PageView.builder(
          controller: controller, physics: physics, reverse: true, itemCount: 3,
          onPageChanged: (index) => current.value = index,
          itemBuilder: (context, index) => ReaderZoomViewport(
            key: ValueKey('paging-$index'), rememberZoomKey: 'stutter-${size.width}',
            visibilityListenable: current, isCurrent: () => current.value == index,
            onZoomChanged: (_) {}, child: const ColoredBox(color: Colors.white),
          ),
        ),
      ))));
      await tester.pumpAndSettle();
      // A large first movement must page reliably instead of being swallowed by zoom.
      final fast = await tester.startGesture(Offset(size.width * .1, size.height * .4));
      await fast.moveBy(Offset(size.width * .1, 0)); await tester.pump();
      await fast.moveBy(Offset(size.width * .6, 0)); await tester.pump();
      expect(current.value, 1); await fast.up(); await tester.pumpAndSettle();
      await tester.dragFrom(Offset(size.width * .8, size.height * .4), Offset(-size.width * .65, 0));
      await tester.pumpAndSettle(); expect(current.value, 0);
      // One-finger paging must still yield to a real two-finger pinch.
      final first = await tester.startGesture(Offset(size.width * .35, size.height * .4));
      final second = await tester.startGesture(Offset(size.width * .65, size.height * .4), pointer: 2);
      await tester.pump();
      await first.moveBy(Offset(-size.width * .1, 0));
      await second.moveBy(Offset(size.width * .1, 0)); await tester.pump();
      await first.moveBy(Offset(-size.width * .05, 0));
      await second.moveBy(Offset(size.width * .05, 0)); await tester.pump();
      final viewer = tester.widget<InteractiveViewer>(find.descendant(
        of: find.byKey(const ValueKey('paging-0')), matching: find.byType(InteractiveViewer)));
      expect(viewer.transformationController!.value.getMaxScaleOnAxis(), greaterThan(1));
      await first.up(); await second.up(); await tester.pumpAndSettle(); expect(current.value, 0);
      await tester.ensureVisible(find.byTooltip('Reset zoom').hitTestable());
      await tester.tap(find.byTooltip('Reset zoom').hitTestable()); await tester.pumpAndSettle();
      final gesture = await tester.startGesture(Offset(size.width * .1, size.height * .4));
      await gesture.moveBy(const Offset(20, 0)); await tester.pump();
      await gesture.moveBy(Offset(size.width * .6, 0)); await tester.pump();
      expect(current.value, 1);
      // Reproduce an incoming page restoring its own zoom while the finger is down.
      final incoming = tester.widget<InteractiveViewer>(find.descendant(
        of: find.byKey(const ValueKey('paging-1')), matching: find.byType(InteractiveViewer)));
      incoming.onInteractionStart?.call(ScaleStartDetails());
      incoming.transformationController!.value = Matrix4.diagonal3Values(1.25, 1.25, 1);
      await tester.pump();
      final before = controller.page!;
      await gesture.moveBy(Offset(size.width * .15, 0)); await tester.pump();
      expect(controller.page!, greaterThan(before + .08));
      await gesture.up(); await tester.pumpAndSettle();
      expect(controller.page, closeTo(1, .001));
      expect(tester.widget<PageView>(find.byType(PageView)).physics, isA<NeverScrollableScrollPhysics>());
      await tester.ensureVisible(find.byTooltip('Reset zoom').hitTestable());
      await tester.tap(find.byTooltip('Reset zoom').hitTestable()); await tester.pumpAndSettle();
      expect(tester.widget<PageView>(find.byType(PageView)).physics, isNot(isA<NeverScrollableScrollPhysics>()));
      for (var i = 0; i < 3; i++) {
        await tester.dragFrom(Offset(size.width * .8, size.height * .4), Offset(-size.width * .65, 0));
        await tester.pumpAndSettle(); expect(current.value, 0);
        await tester.dragFrom(Offset(size.width * .1, size.height * .4), Offset(size.width * .65, 0));
        await tester.pumpAndSettle(); expect(current.value, 1);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink()); controller.dispose(); current.dispose();
    });
  }
  for(final language in [ReaderLanguage.english,ReaderLanguage.urdu,ReaderLanguage.arabic]) {
    testWidgets('Mushaf tool tabs remain usable at large text in ${language.name}',(tester) async {
      final prefs=await tester.runAsync(SharedPreferences.getInstance);
      final localization=ReaderLocalization(preferences:prefs); await tester.runAsync(()=>localization.setLanguage(language));
      final controller=_ToolsController();
      await tester.binding.setSurfaceSize(const Size(390,844)); addTearDown(()=>tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(ReaderLocalizationScope(localization:localization,child:MaterialApp(locale:localization.locale,
        supportedLocales:const[Locale('en'),Locale('ur'),Locale('ar')],localizationsDelegates:GlobalMaterialLocalizations.delegates,
        builder:(context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(textScaler:const TextScaler.linear(1.5)),child:child!),
        home:ReaderMushafToolsScreen(controller:controller))));
      for(var i=0;i<50 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty;i++) {
        await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:10))); await tester.pump();
      }
      await tester.pumpAndSettle(); expect(tester.takeException(),isNull);
      for(final title in ['Revision pairs','Offline & transfer','My Mushaf']) {
        final label=find.text(localization.translate(title)); await tester.ensureVisible(label); await tester.tap(label); await tester.pumpAndSettle();
        expect(tester.takeException(),isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink()); localization.dispose(); controller.dispose();
    });
  }
}
class _ToolsController extends ChangeNotifier implements QuranReaderController {
  @override int get currentPageNumber=>1;
  @override ReaderSettings get settings=>const ReaderSettings.defaults();
  @override ReaderAudioState get audioState=>const ReaderAudioState.idle();
  @override List<QuranReciter> get reciters=>const[];
  @override List<MushafEdition> get availableImageEditions=>const[MushafEdition.lines16];
  @override int scanPageCountForEdition(MushafEdition edition)=>548;
  @override QuranAudioService get audioPracticeService=>throw UnimplementedError();
  @override dynamic noSuchMethod(Invocation invocation)=>super.noSuchMethod(invocation);
}
