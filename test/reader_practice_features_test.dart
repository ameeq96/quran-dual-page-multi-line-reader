import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_practice_store.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_interruption_service.dart';
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(()=>SharedPreferences.setMockInitialValues({}));
  test('journal validates references, serializes writes, roundtrips and keeps profiles separate',() async {
    final store=ReaderPracticeStore(profileId:'default',activeProfileId:()=> 'default');
    await Future.wait([store.add('1:1','Be grateful'),store.add('112:1','Revise with my teacher')]);
    var entries=await store.load(); expect(entries.length,2);
    await store.complete(entries.first['id'],true);
    expect((await store.load()).first['done'],true);
    final raw=await store.export(); await store.import(raw); expect((await store.load()).length,2);
    await expectLater(store.add('115:1','Invalid'),throwsFormatException);
    expect((await store.load()).length,2);
    const second='p_123456789012345678901234';
    final other=ReaderPracticeStore(profileId:second,activeProfileId:()=>second);
    expect(await other.load(),isEmpty); await other.import(raw); expect((await other.load()).length,2);
    final altered=jsonDecode(raw); altered['entries'][0]['goal']='changed';
    await expectLater(store.import(jsonEncode(altered)),throwsFormatException);
    expect(await store.export(),raw);
  });
  test('journal accepts Arabic and Urdu numeric references without changing Ayah bounds',() async {
    final store=ReaderPracticeStore(profileId:'default',activeProfileId:()=> 'default');
    await store.add('۱۱۲:۱','Review');await store.add('١:٢','Reflect');
    expect((await store.load()).map((e)=>e['reference']),containsAll(['112:1','1:2']));
    await expectLater(store.add('۱۱۵:۱','Invalid'),throwsFormatException);
  });
  test('profile switch refuses writes and leaves saved entries intact',() async {
    var active='default'; final store=ReaderPracticeStore(profileId:'default',activeProfileId:()=>active);
    await store.add('1:1','Keep my promise'); active='p_123456789012345678901234';
    await expectLater(store.add('1:2','No cross-profile write'),throwsStateError);
    expect((await store.load()).length,1);
  });
  test('recovery is page-specific, delayed, expires and is acknowledged',() async {
    var now=DateTime.utc(2026,11,27);
    final service=ReaderInterruptionService(profileId:'default',now:()=>now);
    await service.save(edition:'16_lines',page:10);
    expect(await service.shouldOffer(edition:'16_lines',page:10),false);
    now=now.add(const Duration(minutes:1));
    expect(await service.shouldOffer(edition:'16_lines',page:10),true);
    expect(await service.shouldOffer(edition:'13_lines',page:10),false);
    expect(await service.shouldOffer(edition:'16_lines',page:11),false);
    await service.acknowledge(); expect(await service.shouldOffer(edition:'16_lines',page:10),false);
  });
}
