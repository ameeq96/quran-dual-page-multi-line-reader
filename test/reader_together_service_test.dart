import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_together_service.dart';
void main() {
  const page=ReaderTogetherPage(edition:'16_lines',page:1,pageCount:548,digest:'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
  Map<String,dynamic> response()=>{'state':page.toJson(),'revision':1,'hostPresent':true,'expires':DateTime.now().add(const Duration(minutes:30)).millisecondsSinceEpoch};
  test('invitation is fragment-only and refuses other sites or invalid tokens',() {
    final invite=ReaderTogetherService.invitation('https://quranreading.online/#together=${'a'*32}.${'b'*32}');
    expect(invite.roomId,'a'*32);
    expect(()=>ReaderTogetherService.invitation('https://evil.test/#together=${'a'*32}.${'b'*32}'),throwsFormatException);
    expect(()=>ReaderTogetherService.invitation('https://quranreading.online/?together=secret'),throwsFormatException);
    expect(()=>ReaderTogetherPage.fromJson({...page.toJson(),'page':549}),throwsFormatException);
  });
  test('create, host publish and close preserve private tokens in authorization only',() async {
    final requests=<http.Request>[];
    final service=ReaderTogetherService(baseUrl:'https://server.test',client:MockClient((request) async {
      requests.add(request);
      if(request.url.path.endsWith('/close')) return http.Response('',204);
      if(request.url.path.endsWith('/state')) return http.Response(jsonEncode(response()),200);
      return http.Response(jsonEncode({...response(),'roomId':'r'*32,'hostToken':'h'*32,'inviteToken':'i'*32}),201);
    }));
    await service.create(page);
    expect(service.inviteUrl,contains('#together='));
    expect(service.inviteUrl, isNot(contains('h'*32)));
    await service.publish(page); await service.leave();
    expect(requests[1].headers['Authorization'],'Bearer ${'h'*32}');
    expect(requests.every((r)=>!r.url.hasQuery && !r.url.hasFragment),true);
    expect(service.roomId,isNull); service.dispose();
  });
  test('guest cannot publish and network failure never invents success',() async {
    final service=ReaderTogetherService(baseUrl:'https://server.test',client:MockClient((request) async {
      if(request.url.path.endsWith('/join')) return http.Response(jsonEncode({...response(),'guestToken':'g'*32}),201);
      return http.Response('{}',404);
    }));
    await service.join('https://quranreading.online/#together=${'r'*32}.${'i'*32}');
    expect(()=>service.publish(page),throwsStateError);
    await expectLater(service.poll(),throwsStateError);
    await expectLater(service.leave(),throwsStateError); expect(service.roomId,isNull);
    service.dispose();
  });
}
