import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

@immutable
class ReaderUpdateState {
  const ReaderUpdateState({
    this.available = false,
    this.flexibleAllowed = false,
    this.versionCode = 0,
    this.installStatus = 0,
    this.revision = -1,
  });

  factory ReaderUpdateState.fromMap(Map<Object?, Object?> value) {
    int number(String key, [int fallback = 0]) =>
        value[key] is num ? (value[key] as num).toInt() : fallback;
    return ReaderUpdateState(
      available: value['available'] == true,
      flexibleAllowed: value['flexibleAllowed'] == true,
      versionCode: number('versionCode'),
      installStatus: number('installStatus'),
      revision: number('revision', -1),
    );
  }

  final bool available;
  final bool flexibleAllowed;
  final int versionCode;
  final int installStatus;
  final int revision;

  bool get downloaded => installStatus == 11;
  bool get inProgress => const [1, 2, 3].contains(installStatus);
}

class ReaderUpdateService with WidgetsBindingObserver {
  ReaderUpdateService(
      {required bool Function() canPrompt, required VoidCallback onDownloaded})
      : this._(
          canPrompt: canPrompt,
          onDownloaded: onDownloaded,
          supported: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
          invoke: _invokeNative,
          loadPreferences: SharedPreferences.getInstance,
          now: DateTime.now,
        );

  @visibleForTesting
  factory ReaderUpdateService.forTesting({
    required bool Function() canPrompt,
    required VoidCallback onDownloaded,
    required Future<Object?> Function(String, Map<String, Object?>?) invoke,
    bool supported = true,
    Future<SharedPreferences> Function()? loadPreferences,
    DateTime Function()? now,
  }) =>
      ReaderUpdateService._(
        canPrompt: canPrompt,
        onDownloaded: onDownloaded,
        supported: supported,
        invoke: invoke,
        loadPreferences: loadPreferences ?? SharedPreferences.getInstance,
        now: now ?? DateTime.now,
      );

  ReaderUpdateService._({
    required bool Function() canPrompt,
    required VoidCallback onDownloaded,
    required bool supported,
    required Future<Object?> Function(String, Map<String, Object?>?) invoke,
    required Future<SharedPreferences> Function() loadPreferences,
    required DateTime Function() now,
  })  : _canPrompt = canPrompt,
        _onDownloaded = onDownloaded,
        _supported = supported,
        _invoke = invoke,
        _loadPreferences = loadPreferences,
        _now = now;

  static const _channel =
      MethodChannel('com.opplexify.quranpakdualpagereader/update');
  static const _lastVersionKey = 'reader.update.lastPromptVersionCode';
  static const _lastPromptKey = 'reader.update.lastPromptAt';
  static const _offerDelay = Duration(seconds: 15);
  static const _promptGap = Duration(days: 1);
  static int _nextOwner = 0;
  static ReaderUpdateService? _owner;
  static String? _reservationOwnerId;

  final bool Function() _canPrompt;
  final VoidCallback _onDownloaded;
  final bool _supported;
  final Future<Object?> Function(String, Map<String, Object?>?) _invoke;
  final Future<SharedPreferences> Function() _loadPreferences;
  final DateTime Function() _now;
  final String _ownerId =
      'reader-update-${DateTime.now().microsecondsSinceEpoch}-${_nextOwner++}';
  ReaderUpdateState _state = const ReaderUpdateState();
  Timer? _timer;
  bool _started = false, _disposed = false, _foreground = false;
  bool _checking = false, _prompting = false, _completing = false;
  bool _readyNoticeSent = false;
  int? _offeredVersion;

  ReaderUpdateState get state => _state;
  bool get blocksReview => _prompting || _completing || _state.downloaded;
  bool get _live => !_disposed && identical(_owner, this);
  bool get _eligible =>
      _live &&
      _foreground &&
      !_state.downloaded &&
      !_state.inProgress &&
      _canPrompt();

  static Future<Object?> _invokeNative(
          String method, Map<String, Object?>? args) =>
      _channel.invokeMethod<Object?>(method, args);

  static Future<Object?> _handleNativeCall(MethodCall call) async {
    final owner = _owner;
    if (call.method == 'canShowUpdate') {
      final args = call.arguments;
      try {
        return owner != null &&
            args is Map &&
            args['ownerId'] == owner._ownerId &&
            owner._prompting &&
            owner._eligible;
      } catch (_) {
        return false;
      }
    }
    if (call.method == 'onState') {
      if (owner != null && call.arguments is Map) {
        owner._applyState(call.arguments as Map<Object?, Object?>);
      }
      return null;
    }
    throw MissingPluginException();
  }

  Future<Object?> _call(String method, [Map<String, Object?>? args]) =>
      Future<Object?>.sync(() => _invoke(method, args))
          .onError((Object _, StackTrace __) => null)
          .timeout(
              method == 'startFlexible'
                  ? const Duration(minutes: 2)
                  : const Duration(seconds: 15),
              onTimeout: () => null);

  void start() {
    if (_started || _disposed || !_supported) return;
    _started = true;
    _owner = this;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _channel.setMethodCallHandler(_handleNativeCall);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_check(allowPrompt: false));
    _scheduleOffer();
  }

  void _scheduleOffer() {
    if (!_live ||
        !_foreground ||
        _timer != null ||
        _state.downloaded ||
        _state.inProgress ||
        (_state.versionCode > 0 && _offeredVersion == _state.versionCode)) {
      return;
    }
    _timer = Timer(_offerDelay, () {
      _timer = null;
      unawaited(_check(allowPrompt: true));
    });
  }

  void _applyState(Map<Object?, Object?> value) {
    if (!_live) return;
    final next = ReaderUpdateState.fromMap(value);
    if (next.revision < _state.revision) return;
    _state = next;
    if (!next.downloaded) _readyNoticeSent = false;
    if (next.downloaded || next.inProgress) {
      _timer?.cancel();
      _timer = null;
    }
    _notifyDownloaded();
  }

  void _notifyDownloaded() {
    if (!_live || !_foreground || !_state.downloaded || _readyNoticeSent) {
      return;
    }
    _readyNoticeSent = true;
    _onDownloaded();
  }

  Future<void> _check({required bool allowPrompt}) async {
    if (!_live || !_foreground) return;
    if (_checking) {
      if (allowPrompt) _scheduleOffer();
      return;
    }
    _checking = true;
    try {
      final result = await _call('getState');
      if (!_live || result is! Map) return;
      _applyState(result.cast<Object?, Object?>());
      if (allowPrompt) await _offerUpdate();
    } catch (_) {
      /* Google Play availability must not block Quran reading. */
    } finally {
      _checking = false;
    }
  }

  Future<void> _offerUpdate() async {
    if (!_live ||
        !_foreground ||
        !_state.available ||
        !_state.flexibleAllowed ||
        _state.downloaded ||
        _state.inProgress ||
        _offeredVersion == _state.versionCode) {
      return;
    }
    if (!_canPrompt()) {
      _scheduleOffer();
      return;
    }
    final prefs = await _loadPreferences();
    if (!_eligible) {
      _scheduleOffer();
      return;
    }
    final version = _state.versionCode;
    if (version <= 0) return;
    final previousVersion = prefs.getInt(_lastVersionKey);
    final previousAt = prefs.getString(_lastPromptKey);
    final lastPrompt = DateTime.tryParse(previousAt ?? '');
    final now = _now().toUtc();
    if (previousVersion == version &&
        lastPrompt != null &&
        now.difference(lastPrompt) < _promptGap) {
      _offeredVersion = version;
      return;
    }
    _prompting = true;
    _reservationOwnerId = _ownerId;
    final reservation = now.toIso8601String();
    try {
      if (!await prefs.setInt(_lastVersionKey, version) ||
          !await prefs.setString(_lastPromptKey, reservation)) {
        return;
      }
      if (!_eligible) {
        await _restoreReservation(
            prefs, version, reservation, previousVersion, previousAt);
        _scheduleOffer();
        return;
      }
      _offeredVersion = version;
      final result = await _call('startFlexible', {'ownerId': _ownerId});
      if (result is Map && result['launched'] == false) {
        await _restoreReservation(
            prefs, version, reservation, previousVersion, previousAt);
      } else if (result is Map &&
          result['launched'] == true &&
          result['versionCode'] is num) {
        final actualVersion = (result['versionCode'] as num).toInt();
        if (actualVersion > 0 &&
            _reservationOwnerId == _ownerId &&
            prefs.getString(_lastPromptKey) == reservation &&
            prefs.getInt(_lastVersionKey) == version) {
          await prefs.setInt(_lastVersionKey, actualVersion);
          _offeredVersion = actualVersion;
        }
      }
      // An unknown response keeps the reservation, since consent may have appeared.
    } finally {
      _prompting = false;
      _notifyDownloaded();
    }
  }

  Future<void> _restoreReservation(SharedPreferences prefs, int version,
      String reservation, int? previousVersion, String? previousAt) async {
    if (_reservationOwnerId != _ownerId ||
        prefs.getInt(_lastVersionKey) != version ||
        prefs.getString(_lastPromptKey) != reservation) {
      return;
    }
    if (previousVersion == null) {
      await prefs.remove(_lastVersionKey);
    } else {
      await prefs.setInt(_lastVersionKey, previousVersion);
    }
    if (previousAt == null) {
      await prefs.remove(_lastPromptKey);
    } else {
      await prefs.setString(_lastPromptKey, previousAt);
    }
  }

  Future<bool> completeUpdate() async {
    if (!_live || !_foreground || !_state.downloaded || _completing) {
      return false;
    }
    _completing = true;
    final completed = await _call('complete') == true;
    _completing = false;
    if (!completed) {
      _readyNoticeSent = false;
      _notifyDownloaded();
    }
    return completed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      _timer?.cancel();
      _timer = null;
    } else {
      _readyNoticeSent = false;
      unawaited(_check(allowPrompt: false));
      _scheduleOffer();
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    if (_started) WidgetsBinding.instance.removeObserver(this);
    if (identical(_owner, this)) _owner = null;
  }
}
