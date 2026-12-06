import 'dart:async';
import 'package:flutter/services.dart';

const _channel = MethodChannel('com.opplexify.quranpakdualpagereader/readerAssist');
Future<void> startVoiceStream(Future<void> Function(Uint8List) audio, void Function(String) error) async {
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'voiceAudio' && call.arguments is Uint8List) {
      try { await audio(call.arguments as Uint8List); }
      catch (_) { error('Speech service is warming up or unavailable. Try again.'); }
    } else if (call.method == 'voiceError') { error('Microphone stopped. Check microphone access and the speech service.'); }
  });
  await _channel.invokeMethod<void>('voiceStreamStart');
}
Future<void> stopVoiceStream() async {
  _channel.setMethodCallHandler(null);
  await _channel.invokeMethod<void>('voiceStop');
}
