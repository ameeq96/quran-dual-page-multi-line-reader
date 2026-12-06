import 'dart:js_interop';

@JS('document')
external _FullscreenDocument get _document;

extension type _FullscreenDocument(JSObject _) implements JSObject {
  external bool? get fullscreenEnabled;
  external JSObject? get fullscreenElement;
  external _FullscreenElement? get documentElement;
  external JSPromise<JSAny?> exitFullscreen();
}

extension type _FullscreenElement(JSObject _) implements JSObject {
  external JSPromise<JSAny?> requestFullscreen(_FullscreenOptions options);
}

extension type _FullscreenOptions._(JSObject _) implements JSObject {
  external factory _FullscreenOptions({String navigationUI});
}

Future<void> setBrowserFullscreen(bool enabled) async {
  try {
    if (enabled) {
      if (_document.fullscreenElement == null &&
          _document.fullscreenEnabled == true) {
        await _document.documentElement
            ?.requestFullscreen(_FullscreenOptions(navigationUI: 'hide'))
            .toDart;
      }
    } else if (_document.fullscreenElement != null) {
      await _document.exitFullscreen().toDart;
    }
  } catch (_) {
    // Keep in-app reading available if the browser refuses fullscreen.
  }
}

@JS('navigator')
external _WakeNavigator get _wakeNavigator;
extension type _WakeNavigator(JSObject _) implements JSObject { external _WakeLock? get wakeLock; }
extension type _WakeLock(JSObject _) implements JSObject { external JSPromise<_WakeSentinel> request(String type); }
extension type _WakeSentinel(JSObject _) implements JSObject {
  external bool get released;
  external JSPromise<JSAny?> release();
}
_WakeSentinel? _wakeSentinel;
bool _wakeWanted = false;
Future<bool>? _wakeRequest;
Future<bool> setReaderAwake(bool enabled) async {
  _wakeWanted = enabled;
  if (!enabled) {
    final held = _wakeSentinel; _wakeSentinel = null;
    try { if (held != null && !held.released) await held.release().toDart; } catch (_) {}
    return true;
  }
  if (_wakeSentinel != null && !_wakeSentinel!.released) return true;
  if (_wakeRequest != null) return _wakeRequest!;
  final request = () async {
    try {
      final lock = _wakeNavigator.wakeLock;
      if (lock == null) return false;
      final held = await lock.request('screen').toDart;
      if (!_wakeWanted) { await held.release().toDart; return false; }
      _wakeSentinel = held;
      return true;
    } catch (_) { return false; }
  }();
  _wakeRequest = request;
  try { return await request; } finally { if (identical(_wakeRequest, request)) _wakeRequest = null; }
}
