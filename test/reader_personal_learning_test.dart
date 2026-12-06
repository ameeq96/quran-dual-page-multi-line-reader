import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_flutter_app/core/services/reader_recording_store.dart';
import 'package:my_flutter_app/core/storage/reader_preferences.dart';
import 'package:my_flutter_app/features/quran_reader/data/repositories/quran_reader_repository.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_audio_service.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_reader_sync_service.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_mushaf_tools_service.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/quran_page.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_settings.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/controllers/quran_reader_controller.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_personal_learning_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var active='default';
  ReaderPersonalLearningService store([String profile='default'])=>ReaderPersonalLearningService(profileId:profile,activeProfileId:()=>active);
  final hash='a'*64;
  final word=[.5,.2,.7,.25],line=[.1,.18,.9,.27];
  setUp(() { active='default'; SharedPreferences.setMockInitialValues({}); });
  ReaderLocalRecording recording(String id,{String profile='default',String reference='2:153'})=>ReaderLocalRecording(
    id:id*22,profileId:profile,createdAt:DateTime.utc(2026),durationMillis:2500,bytes:8,mimeType:'audio/webm',reference:reference);
  test('scan hints require the same edition, page count and byte fingerprint',() async {
    final s=store(); await s.load();
    await s.saveHint(edition:'16_lines',page:20,pageCount:548,sha256:hash,word:word,line:line);
    expect(s.hintFor('16_lines',20,548,hash),isNotNull);
    for(final lookup in [s.hintFor('13_lines',20,548,hash),s.hintFor('16_lines',20,549,hash),s.hintFor('16_lines',20,548,'b'*64)]) { expect(lookup,isNull); }
    final copy=s.hints.first; copy['word'][0]=0;
    expect(s.hints.first['word'][0],.5);
    final reopened=store(); await reopened.load(); expect(reopened.hints,s.hints);
    reopened.dispose();s.dispose();
  });
  test('invalid regions do not overwrite a valid scan hint',() async {
    final s=store(); await s.load();
    await s.saveHint(edition:'16_lines',page:1,pageCount:548,sha256:hash,word:word,line:line);
    for(final region in [[double.nan,.2,.7,.25],[.7,.2,.5,.25],[.5,.2,1.5,.25],[.5,.2,.7,.9]]) {
      await expectLater(s.saveHint(edition:'16_lines',page:1,pageCount:548,sha256:hash,word:region,line:line),throwsFormatException);
    }
    await s.load();expect(s.hints.single['word'],word);s.dispose();
  });
  test('concurrent profile writes merge, and stale profile writes are rejected',() async {
    final a=store(),b=store(); await a.load();
    await Future.wait([a.savePace('16_lines',pages:2,seconds:180),b.ratePair('1:1','1:2',remembered:true)]);
    await a.load();expect(a.reviews,hasLength(1));expect(a.pagesForMinutes('16_lines',3,remaining:10),2);
    active='p_bbbbbbbbbbbbbbbbbbbbbbbb'; final other=store(active);await other.load();expect(other.reviews,isEmpty);
    await expectLater(a.savePace('16_lines',pages:3,seconds:90),throwsStateError);
    a.dispose();b.dispose();other.dispose();
  });
  test('self-rated confusion pairs deduplicate and failed recall returns to next day',() async {
    final s=store();await s.load();final now=DateTime.utc(2026,11,27);
    await s.ratePair('1:1','1:2',remembered:true,now:now);
    await s.ratePair('1:2','1:1',remembered:true,now:now);
    expect(s.reviews.single['streak'],2);expect(DateTime.parse(s.reviews.single['due']),now.add(const Duration(days:3)));
    await s.ratePair('1:1','1:2',remembered:false,now:now);
    expect(s.reviews.single['streak'],0);expect(DateTime.parse(s.reviews.single['due']),now.add(const Duration(days:1)));
    await expectLater(s.ratePair('1:8','1:1',remembered:true),throwsFormatException);s.dispose();
  });
  test('reading estimates are edition specific, rounded down and bounded by remaining pages',() async {
    final s=store();await s.load();expect(s.pagesForMinutes('16_lines',7,remaining:40),isNull);
    await s.savePace('16_lines',pages:2,seconds:180);
    expect(s.pagesForMinutes('16_lines',7,remaining:40),4);
    expect(s.pagesForMinutes('16_lines',7,remaining:2),2);
    expect(s.pagesForMinutes('16_lines',1,remaining:40),0);
    expect(s.pagesForMinutes('13_lines',7,remaining:40),isNull);
    expect(s.pagesForMinutes('16_lines',181,remaining:40),isNull);
    await expectLater(s.savePace('16_lines',pages:0,seconds:180),throwsFormatException);s.dispose();
  });
  test('timestamp notes enforce actual recording bounds and profile ownership',() async {
    final s=store();await s.load();final clip=recording('a');
    await s.saveNote(clip,atMillis:1000,text:'Teacher: repeat this phrase');
    await s.saveNote(clip,atMillis:1000,text:'Corrected note');expect(s.notes,hasLength(1));
    for(final at in [-1,2500,60000]) { await expectLater(s.saveNote(clip,atMillis:at,text:'x'),throwsFormatException); }
    await expectLater(s.saveNote(recording('b',profile:'p_bbbbbbbbbbbbbbbbbbbbbbbb'),atMillis:0,text:'x'),throwsFormatException);
    expect(ReaderPersonalLearningService.comparable(clip,recording('b')),isTrue);
    expect(ReaderPersonalLearningService.comparable(clip,recording('b',reference:'2:154')),isFalse);
    expect(ReaderPersonalLearningService.comparable(recording('a',reference:''),recording('b',reference:'')),isFalse);s.dispose();
  });
  test('corrupt local learning data is preserved instead of silently replaced',() async {
    final prefs=await SharedPreferences.getInstance();
    for(final raw in ['broken',jsonEncode({'version':1,'hints':[],'reviews':[],'speeds':[],
      'notes':[{'id':'a'*22,'at':0,'duration':'bad','text':'x'}]})]) {
      await prefs.setString('reader.personalLearning.v1',raw);final s=store();
      await expectLater(s.load(),throwsFormatException);
      await expectLater(s.savePace('16_lines',pages:1,seconds:60),throwsFormatException);
      expect(prefs.getString('reader.personalLearning.v1'),raw);s.dispose();
    }
  });
  test('exact edition switching cannot fall back to a Surah or a stale scan',() async {
    final repository=_Repository();
    final controller=QuranReaderController(repository:repository,audioService:_Audio(),readerSyncService:_Sync(),preferences:ReaderPreferences());
    expect(await controller.selectMushafEditionAtPersonalAyah(MushafEdition.lines13),isFalse);
    expect(controller.settings.mushafEdition,MushafEdition.lines16);expect(repository.mutations,0);
    final tools=ReaderMushafToolsService(profileId:'default');await tools.load();
    await tools.saveAnchor(edition:'16_lines',reference:'1:1',page:1,pageCount:548,sha256:hash);
    await tools.saveAnchor(edition:'13_lines',reference:'1:1',page:1,pageCount:849,sha256:hash);
    final temporary=await Directory.systemTemp.createTemp('quran-anchor-check-');
    final source=File('${temporary.path}/scan.bin');await source.writeAsBytes([1,2,3]);repository.path=source.path;
    expect(await controller.selectMushafEditionAtPersonalAyah(MushafEdition.lines13),isFalse);
    expect(controller.settings.mushafEdition,MushafEdition.lines16);expect(repository.mutations,0);
    controller.dispose();tools.dispose();await source.delete();await temporary.delete();
    await Future<void>.delayed(Duration.zero);
  });
}

class _Repository implements QuranReaderRepository {
  String? path;
  int mutations=0;
  @override bool hasAssetsForEdition(MushafEdition edition)=>true;
  @override int totalPagesForEdition(MushafEdition edition)=>edition==MushafEdition.lines16?548:849;
  @override QuranPage scanPageForEdition(int page,MushafEdition edition)=>QuranPage(number:page,isLeftPage:false,contentType:QuranPageContentType.image,assetPath:path);
  @override Future<void> setMushafEdition(MushafEdition edition) async { mutations++; }
  @override Future<void> saveAudioChapterId(int? chapterId) async {}
  @override Future<void> saveAudioPositionMillis(int millis) async {}
  @override Future<void> saveAudioRepeatEnabled(bool enabled) async {}
  @override void dispose() {}
  @override dynamic noSuchMethod(Invocation call)=>super.noSuchMethod(call);
}
class _Audio implements QuranAudioService {
  @override void dispose() {}
  @override dynamic noSuchMethod(Invocation call)=>super.noSuchMethod(call);
}
class _Sync implements QuranReaderSyncService {
  @override void cancelPending() {}
  @override void dispose() {}
  @override dynamic noSuchMethod(Invocation call)=>super.noSuchMethod(call);
}
