import 'dart:typed_data';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../storage/reader_preferences.dart';
import 'reader_voice_stream_stub.dart'
  if (dart.library.html) 'reader_voice_stream_web.dart'
  if (dart.library.io) 'reader_voice_stream_io.dart' as platform;

/// Foreground-only multilingual command audio. No audio or transcript history.
class ReaderVoiceStream {
  ReaderVoiceStream({http.Client? client, Future<String> Function()? baseUrl,
    Future<void> Function(Future<void> Function(Uint8List),void Function(String))? startCapture,
    Future<void> Function()? stopCapture})
      : _client = client ?? http.Client(), _baseUrl = baseUrl,
        _startCapture = startCapture ?? platform.startVoiceStream, _stopCapture = stopCapture ?? platform.stopVoiceStream;
  final http.Client _client;
  final Future<String> Function()? _baseUrl;
  final Future<void> Function(Future<void> Function(Uint8List),void Function(String)) _startCapture;
  final Future<void> Function() _stopCapture;
  int _generation = 0;
  Future<String> transcribe(Uint8List wave) async {
    if (wave.length < 9644 || wave.length > 384044) throw const FormatException('Invalid command recording.');
    const prototype = String.fromEnvironment('READER_VOICE_BASE_URL');
    final base = _baseUrl != null ? await _baseUrl() : prototype.isNotEmpty ? prototype : await ReaderPreferences().loadAdminPublicBaseUrl();
    final uri = Uri.parse('${base.replaceFirst(RegExp(r'/+$'), '')}/public/ai/voice-transcribe');
    if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment || uri.host.isEmpty ||
        (uri.scheme != 'https' && !(uri.scheme == 'http' && ['127.0.0.1','localhost','::1'].contains(uri.host)))) {
      throw const FormatException('Invalid speech service address.');
    }
    final response = await _client.post(uri, headers: {'Content-Type':'audio/wav'}, body: wave)
        .timeout(const Duration(seconds: 22));
    if (response.statusCode != 200 || response.bodyBytes.length > 8192) {
      throw const FormatException('Speech service is warming up or unavailable. Try again.');
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map || data['text'] is! String || (data['text'] as String).length > 400 ||
        ![null,'en','ur','ar'].contains(data['language'])) {
      throw const FormatException('Invalid speech response.');
    }
    return (data['text'] as String).trim();
  }
  Future<void> start(void Function(String) result, void Function(String) error) async {
    final generation = ++_generation;
    final queued = <Uint8List>[];
    var processing = false;
    await _startCapture((wave) async {
      if (generation != _generation) return;
      if (queued.length >= 2) { error('Please wait for the current voice command, then try again.'); return; }
      queued.add(wave);
      if (processing) return;
      processing = true;
      try {
        while (queued.isNotEmpty && generation == _generation) {
          try {
            final text = await transcribe(queued.removeAt(0));
            if (generation == _generation && text.isNotEmpty) result(text);
          } catch (_) {
            if (generation == _generation) error('Speech service is warming up or unavailable. Try again.');
          }
        }
      } finally { processing = false; }
    }, error);
  }
  Future<void> stop() async { _generation++; await _stopCapture(); }
}
