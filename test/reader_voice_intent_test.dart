import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_flutter_app/core/services/reader_voice_intent_service.dart';

void main() {
  testWidgets('cold model reply within the backend budget is not discarded at 45 seconds', (tester) async {
    final client = ReaderVoiceIntentService(baseUrl: () async => 'https://quran.opplexify.com',
      client: MockClient((_) => Future.delayed(const Duration(seconds: 60),
        () => http.Response('{"actionId":"settings","value":null}', 200))));
    ReaderVoiceDecision? result;
    Object? error;
    var finished = false;
    final request = client.resolve('show the app options', 'en',
      const [ReaderVoiceChoice('settings', 'Settings', 'tap')]).then<void>((value) {
        result = value; finished = true;
      }, onError: (Object failure) { error = failure; finished = true; });
    await tester.pump();
    await tester.pump(const Duration(seconds: 46));
    expect(error, isNull);
    expect(finished, isFalse);
    await tester.pump(const Duration(seconds: 14));
    await request;
    expect(error, isNull);
    expect(result?.actionId, 'settings');
    client.dispose();
  });

  const choices = [ReaderVoiceChoice('next', 'Next page', 'tap'), ReaderVoiceChoice('query', 'Search', 'setText')];
  ReaderVoiceIntentService service(Object? response, {int status = 200}) => ReaderVoiceIntentService(
    baseUrl: () async => 'https://quran.opplexify.com', client: MockClient((request) async {
      expect(request.url.path, '/public/ai/voice-intent');
      final body = jsonDecode(request.body) as Map;
      expect(body.keys.toSet(), {'text', 'language', 'actions'});
      expect(body['language'], 'ur');
      return http.Response(jsonEncode(response), status, headers: {'content-type':'application/json'});
    }));
  test('only recognized text and control catalogue are sent; valid current id is returned', () async {
    final client = service({'actionId':'next','value':null});
    final result = await client.resolve('اگلا صفحہ دکھائیں', 'ur', choices);
    expect(result?.actionId, 'next'); client.dispose();
  });
  for (final response in [
    {'actionId':'not-on-screen','value':null}, {'actionId':'next','value':'arbitrary'},
    {'actionId':'next','value':null,'url':'https://example.org'},
    {'actionId':'query','value':null}, {'actionId':'next'},
  ]) {
    test('rejects invalid or unauthorized model action $response', () async {
      final client = service(response);
      await expectLater(client.resolve('افتح التالي', 'ur', choices), throwsFormatException);
      client.dispose();
    });
  }
  test('uncertain result performs no action and explicit search preserves source text', () async {
    final uncertain = service({'actionId':null,'value':null});
    expect(await uncertain.resolve('maybe', 'ur', choices), isNull); uncertain.dispose();
    final input = service({'actionId':'query','value':'الرحمن'});
    expect((await input.resolve('الرحمن تلاش کرو', 'ur', choices))?.value, 'الرحمن'); input.dispose();
  });
  test('unavailable service and insecure remote address cannot produce an action', () async {
    final unavailable = service({'actionId':'next','value':null}, status:503);
    await expectLater(unavailable.resolve('next', 'ur', choices), throwsFormatException); unavailable.dispose();
    var sent = false;
    final insecure = ReaderVoiceIntentService(baseUrl: () async => 'http://example.org',
      client: MockClient((_) async { sent=true; return http.Response('{}',200); }));
    await expectLater(insecure.resolve('next', 'ur', choices), throwsFormatException);
    expect(sent, isFalse); insecure.dispose();
  });
}
