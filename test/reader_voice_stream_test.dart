import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_flutter_app/core/services/reader_voice_stream.dart';

void main() {
  test('a failed recording does not block the next command', () async {
    late Future<void> Function(Uint8List) capture;
    var calls=0;final heard=<String>[];final errors=<String>[];
    final stream=ReaderVoiceStream(baseUrl:() async=>'http://127.0.0.1:8750',
      startCapture:(audio,_) async {capture=audio;},stopCapture:() async {},
      client:MockClient((_) async => ++calls==1 ? http.Response('unavailable',503)
        : http.Response('{"text":"next page","language":"en"}',200)));
    await stream.start(heard.add,errors.add);
    await capture(Uint8List(9644));await capture(Uint8List(9644));
    expect(errors,hasLength(1));expect(heard,['next page']);await stream.stop();
  });
  test('rapid recordings are serialized and Stop discards queued and late results', () async {
    late Future<void> Function(Uint8List) capture;
    final replies=<Completer<http.Response>>[];final heard=<String>[];
    final stream=ReaderVoiceStream(baseUrl:() async=>'http://127.0.0.1:8750',
      startCapture:(audio,_) async {capture=audio;},stopCapture:() async {},
      client:MockClient((_) {final reply=Completer<http.Response>();replies.add(reply);return reply.future;}));
    await stream.start(heard.add,(_)=>fail('Unexpected speech error'));
    final first=capture(Uint8List(9644));await Future<void>.delayed(Duration.zero);
    await capture(Uint8List(9644));expect(replies.length,1);
    replies.first.complete(http.Response('{"text":"next page","language":"en"}',200));
    await Future<void>.delayed(Duration.zero);await Future<void>.delayed(Duration.zero);
    expect(heard,['next page']);expect(replies.length,2);
    await stream.stop();
    replies.last.complete(http.Response('{"text":"previous page","language":"en"}',200));
    await first;expect(heard,['next page']);
  });
  for (final entry in {'en':'open settings','ur':'ترتیبات کھولو','ar':'افتح الإعدادات'}.entries) {
    test('transcription preserves ${entry.key} without an interface-language request', () async {
      final audio = Uint8List(9644);
      final stream = ReaderVoiceStream(baseUrl: () async => 'https://quran.example', client: MockClient((request) async {
        expect(request.url.path,'/public/ai/voice-transcribe');
        expect(request.headers['Content-Type'],'audio/wav');
        expect(request.bodyBytes,audio);
        return http.Response.bytes(utf8.encode(jsonEncode({'text':entry.value,'language':entry.key})),200);
      }));
      expect(await stream.transcribe(audio),entry.value);
    });
  }
  test('insecure destinations and invalid recordings do not transmit audio', () async {
    var calls=0;
    final stream=ReaderVoiceStream(baseUrl:() async=>'http://untrusted.example',client:MockClient((_) async { calls++; return http.Response('{}',200); }));
    await expectLater(stream.transcribe(Uint8List(100)),throwsFormatException);
    await expectLater(stream.transcribe(Uint8List(9644)),throwsFormatException);
    expect(calls,0);
  });
  for(final response in [http.Response('unavailable',503),http.Response('{"text":"x","language":"unexpected"}',200),http.Response('[]',200)]) {
    test('invalid or unavailable speech cannot become a command ${response.body}',() async {
      final stream=ReaderVoiceStream(baseUrl:() async=>'http://127.0.0.1:8750',client:MockClient((_) async=>response));
      await expectLater(stream.transcribe(Uint8List(9644)),throwsFormatException);
    });
  }
}
