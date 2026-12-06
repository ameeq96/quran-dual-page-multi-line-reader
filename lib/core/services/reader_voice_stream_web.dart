import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

@JS('navigator.mediaDevices.getUserMedia')
external JSPromise<_Stream> _getMicrophone(JSObject constraints);
@JS('AudioContext')
external JSFunction get _audioConstructor;
extension type _Track(JSObject _) implements JSObject { external void stop(); }
extension type _Stream(JSObject _) implements JSObject { external JSArray<_Track> getTracks(); }
extension type _Node(JSObject _) implements JSObject {
  external void connect(_Node node);
  external void disconnect();
}
extension type _Buffer(JSObject _) implements JSObject { external JSFloat32Array getChannelData(int channel); }
extension type _Event(JSObject _) implements JSObject { external _Buffer get inputBuffer; }
extension type _Processor(JSObject _) implements _Node {
  external set onaudioprocess(JSFunction? callback);
}
extension type _Context(JSObject _) implements JSObject {
  external double get sampleRate;
  external _Node get destination;
  external _Node createMediaStreamSource(_Stream stream);
  external _Processor createScriptProcessor(int size, int inputs, int outputs);
  external JSPromise<JSAny?> resume();
  external JSPromise<JSAny?> close();
}
_Stream? _stream;
_Context? _context;
_Processor? _processor;
int _generation = 0;

Future<void> startVoiceStream(Future<void> Function(Uint8List) onAudio, void Function(String) error) async {
  await stopVoiceStream();
  final generation = ++_generation;
  final stream = await _getMicrophone({'audio': {
    'channelCount': 1, 'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true,
  }, 'video': false}.jsify() as JSObject).toDart;
  if (generation != _generation) { for (final track in stream.getTracks().toDart) { track.stop(); } return; }
  _stream = stream;
  final context = _Context(_audioConstructor.callAsConstructor<JSObject>()); _context = context;
  final source = context.createMediaStreamSource(stream);
  final processor = context.createScriptProcessor(2048, 1, 1); _processor = processor;
  final samples = <double>[];
  final preRoll = <double>[];
  var voiced = 0, silence = 0;
  final rate = context.sampleRate;
  processor.onaudioprocess = ((_Event event) {
    if (generation != _generation) return;
    final input = event.inputBuffer.getChannelData(0).toDart;
    final rms = math.sqrt(input.fold<double>(0, (sum, value) => sum + value * value) / input.length);
    final speech = rms >= 0.018;
    if (samples.isEmpty && !speech) {
      preRoll.addAll(input);
      if (preRoll.length > rate * .2) preRoll.removeRange(0, preRoll.length - (rate * .2).round());
      return;
    }
    if (samples.isEmpty) { samples.addAll(preRoll); preRoll.clear(); }
    samples.addAll(input);
    if (speech) { voiced += input.length; silence = 0; } else { silence += input.length; }
    if (silence < rate * .55 && samples.length < rate * 10) return;
    final captured = List<double>.of(samples);
    final valid = voiced >= rate * .2;
    samples.clear(); voiced = 0; silence = 0;
    if (!valid) return;
    final count = (captured.length * 16000 / rate).floor().clamp(0,192000);
    if (count < 4800) return;
    final wave = ByteData(44 + count * 2);
    void ascii(int offset, String value) { for (var i = 0; i < value.length; i++) { wave.setUint8(offset+i,value.codeUnitAt(i)); } }
    ascii(0,'RIFF'); wave.setUint32(4,36+count*2,Endian.little); ascii(8,'WAVEfmt ');
    wave.setUint32(16,16,Endian.little); wave.setUint16(20,1,Endian.little); wave.setUint16(22,1,Endian.little);
    wave.setUint32(24,16000,Endian.little); wave.setUint32(28,32000,Endian.little); wave.setUint16(32,2,Endian.little);
    wave.setUint16(34,16,Endian.little); ascii(36,'data'); wave.setUint32(40,count*2,Endian.little);
    for (var i=0;i<count;i++) {
      final from = (i * rate / 16000).floor();
      final to = math.min(captured.length, ((i+1)*rate/16000).floor());
      var sum=0.0; for (var j=from;j<to;j++) { sum += captured[j]; }
      wave.setInt16(44+i*2, ((sum / math.max(1,to-from)).clamp(-1.0,1.0)*32767).round(),Endian.little);
    }
    unawaited(onAudio(wave.buffer.asUint8List()).catchError((Object _) {
      if (generation == _generation) { error('Speech service is warming up or unavailable. Try again.'); }
    }));
  }).toJS;
  source.connect(processor); processor.connect(context.destination);
  await context.resume().toDart;
}
Future<void> stopVoiceStream() async {
  _generation++;
  _processor?.onaudioprocess = null;
  _processor?.disconnect(); _processor = null;
  for (final track in _stream?.getTracks().toDart ?? <_Track>[]) { track.stop(); }
  _stream = null;
  final context = _context; _context = null;
  if (context != null) await context.close().toDart;
}
