import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:async';

@JS('globalThis.SpeechRecognition')
external JSFunction? get _constructor;
@JS('globalThis.webkitSpeechRecognition')
external JSFunction? get _webkitConstructor;
extension type _Recognition(JSObject _) implements JSObject {
  external set processLocally(bool value);
  external set lang(String value);
  external set continuous(bool value);
  external set interimResults(bool value);
  external set onresult(JSFunction value);
  external set onerror(JSFunction value);
  external set onend(JSFunction value);
  external set onstart(JSFunction value);
  external void start();
  external void abort();
}
extension type _ResultEvent(JSObject _) implements JSObject {
  external int get resultIndex;
  external _Results get results;
}
extension type _Results(JSObject _) implements JSObject {
  external int get length;
  external _Result item(int index);
}
extension type _Result(JSObject _) implements JSObject {
  external bool get isFinal;
  external _Alternative item(int index);
}
extension type _Alternative(JSObject _) implements JSObject {
  external String get transcript;
}
_Recognition? _recognizer;
Timer? _restart, _readyTimeout;
Completer<void>? _pendingStart;
int _generation=0;
Future<void> startReaderVoice(String locale,void Function(String) result,void Function(String) error, {bool useDeviceService = false}) async {
  await stopReaderVoice();
  final generation=++_generation;
  final constructor=useDeviceService ? (_constructor ?? _webkitConstructor) : _constructor;
  if(constructor==null) { error('Speech recognition is unavailable in this browser.'); return; }
  if (!useDeviceService) {
    if (!constructor.has('available')) { error('On-device speech is unavailable. Enable Device speech service or use a supported browser.'); return; }
    final status=await constructor.callMethod<JSPromise<JSString>>('available'.toJS,
      {'langs':[locale],'processLocally':true}.jsify()).toDart;
    if(generation!=_generation) return;
    if(status.toDart!='available') { error('The selected speech language is not installed. Enable Device speech service or install the language.'); return; }
  }
  final recognition=_Recognition(constructor.callAsConstructor<JSObject>());
  if(!useDeviceService && !recognition.has('processLocally')) { error('On-device speech recognition is unavailable.'); return; }
  _recognizer=recognition;
  if (recognition.has('processLocally')) recognition.processLocally=!useDeviceService;
  recognition.lang=locale;
  recognition.continuous=true;
  recognition.interimResults=false;
  final ready = Completer<void>(); _pendingStart = ready;
  void fail(String message) {
    if (generation != _generation) return;
    _generation++; _restart?.cancel(); _readyTimeout?.cancel(); _recognizer=null;
    if (!ready.isCompleted) ready.complete();
    _pendingStart=null;
    try { recognition.abort(); } catch (_) {}
    error(message);
  }
  recognition.onstart=((JSObject _) {
    if (generation != _generation) return;
    _readyTimeout?.cancel();
    if (!ready.isCompleted) ready.complete();
    _pendingStart=null;
  }).toJS;
  recognition.onresult=((JSObject event) {
    if(generation!=_generation) return;
    final data=_ResultEvent(event);
    for(int i=data.resultIndex;i<data.results.length;i++) {
      final item=data.results.item(i);
      if(item.isFinal) result(item.item(0).transcript);
    }
  }).toJS;
  recognition.onerror=((JSObject event) {
    final code = event.getProperty<JSString>('error'.toJS).toDart;
    if (code == 'no-speech') return;
    fail(switch (code) {
      'not-allowed' || 'service-not-allowed' => 'Microphone permission is blocked. Allow access in browser settings.',
      'language-not-supported' => 'This speech service does not support the selected language. Choose another speech service.',
      'network' => 'The browser speech service could not connect. Check your internet connection and try again.',
      _ => 'Speech recognition stopped. Check the selected language and try again.',
    });
  }).toJS;
  recognition.onend=((JSObject _) {
    if (generation != _generation) return;
    _restart?.cancel();
    _restart=Timer(const Duration(milliseconds:700), () {
      if (generation == _generation) {
        try { recognition.start(); } catch (_) { fail('The browser speech service could not restart.'); }
      }
    });
  }).toJS;
  _readyTimeout=Timer(const Duration(seconds:60), () => fail('The speech service did not become ready. Check the selected language and try again.'));
  try { recognition.start(); } catch (_) { fail('Speech recognition could not start. Check microphone access.'); }
  await ready.future;
}
Future<void> stopReaderVoice() async {
  _generation++;
  _restart?.cancel(); _readyTimeout?.cancel();
  final pending = _pendingStart; _pendingStart=null;
  if (pending != null && !pending.isCompleted) pending.complete();
  final recognition=_recognizer; _recognizer=null;
  recognition?.abort();
}
