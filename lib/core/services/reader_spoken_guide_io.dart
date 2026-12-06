import 'dart:io';
import 'package:flutter/services.dart';

const _channel = MethodChannel('com.opplexify.quran/prayer_reminders');
Future<void> speakReaderGuide(String text, String locale) async {
  if (!Platform.isAndroid) {
    throw UnsupportedError('Device speech is unavailable.');
  }
  final result = await _channel.invokeMapMethod<String, dynamic>(
      'readerGuideSpeak',
      {'text': text, 'locale': locale}).timeout(const Duration(minutes: 2));
  if (result?['completed'] != true) {
    throw StateError('Device speech did not complete.');
  }
}

Future<void> stopReaderGuide() async {
  if (Platform.isAndroid) {
    await _channel
        .invokeMethod<void>('readerGuideStop')
        .timeout(const Duration(seconds: 3));
  }
}

void prepareReaderGuide() {}
