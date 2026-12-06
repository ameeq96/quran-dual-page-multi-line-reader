import 'dart:typed_data';
Future<void> startVoiceStream(Future<void> Function(Uint8List) audio, void Function(String) error) async {
  throw UnsupportedError('Multilingual microphone capture is unavailable on this platform.');
}
Future<void> stopVoiceStream() async {}
