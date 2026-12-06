import 'dart:io';
import 'package:flutter/services.dart';
const _channel=MethodChannel('com.opplexify.quranpakdualpagereader/readerAssist');
String readerVoiceErrorMessage(Object? code, {bool useDeviceService = false}) => switch (code is String ? int.tryParse(code) ?? code : code) {
  12 => 'This speech service does not support the selected language. Choose another language or speech service.',
  13 => 'The selected speech language is not downloaded. Install it in phone speech settings, or enable Device speech service.',
  9 || 'permission' => 'Microphone permission is blocked. Allow microphone access in Android app settings.',
  1 || 2 || 4 => 'The device speech service could not connect. Check your internet connection and try again.',
  8 || 'busy' => 'The microphone is busy. Close other microphone apps and try again.',
  3 => 'The microphone could not capture audio. Check microphone access and try again.',
  'background' => 'Microphone stopped because the app left the foreground.',
  'not_ready' => 'The speech service did not become ready. Check the selected language and try again.',
  'unavailable' => useDeviceService
    ? 'No device speech service is available. Check your phone speech settings.'
    : 'On-device speech is unavailable. Install a supported speech language, or enable Device speech service.',
  _ => 'Speech recognition stopped. Check the selected language and try again.',
};
Future<void> startReaderVoice(String locale,void Function(String) result,void Function(String) error, {bool useDeviceService = false}) async {
  if (!Platform.isAndroid) throw UnsupportedError('Android only.');
  _channel.setMethodCallHandler((call) async {
    if (call.method=='voiceResult' && call.arguments is String) result(call.arguments as String);
    if (call.method=='voiceError') error(readerVoiceErrorMessage(call.arguments, useDeviceService: useDeviceService));
  });
  try {
    await _channel.invokeMethod<void>('voiceStart',{'locale':locale, 'useDeviceService':useDeviceService});
  } on PlatformException catch (failure) {
    error(readerVoiceErrorMessage(failure.code, useDeviceService: useDeviceService));
  }
}
Future<void> stopReaderVoice() async {
  if (Platform.isAndroid) { _channel.setMethodCallHandler(null); await _channel.invokeMethod<void>('voiceStop'); }
}
