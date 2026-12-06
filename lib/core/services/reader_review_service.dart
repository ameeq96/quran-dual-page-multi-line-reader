import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ReaderReviewService with WidgetsBindingObserver {
  ReaderReviewService({required bool Function() canPrompt})
      : this._(
          canPrompt: canPrompt,
          supported: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
          requestReview: _requestNativeReview,
          loadPreferences: SharedPreferences.getInstance,
          now: DateTime.now,
        );

  @visibleForTesting
  factory ReaderReviewService.forTesting({
    required bool Function() canPrompt,
    required Future<bool> Function() requestReview,
    bool supported = true,
    Future<SharedPreferences> Function()? loadPreferences,
    DateTime Function()? now,
  }) =>
      ReaderReviewService._(
        canPrompt: canPrompt,
        supported: supported,
        requestReview: requestReview,
        loadPreferences: loadPreferences ?? SharedPreferences.getInstance,
        now: now ?? DateTime.now,
      );

  ReaderReviewService._({
    required bool Function() canPrompt,
    required bool supported,
    required Future<bool> Function() requestReview,
    required Future<SharedPreferences> Function() loadPreferences,
    required DateTime Function() now,
  })  : _canPrompt = canPrompt,
        _supported = supported,
        _requestReview = requestReview,
        _loadPreferences = loadPreferences,
        _now = now;

  static const _channel =
      MethodChannel('com.opplexify.quranpakdualpagereader/review');
  static const _lastAttemptKey = 'reader.review.lastAttemptAt';
  static const _delay = Duration(seconds: 45);
  static const _retryDelay = Duration(seconds: 15);
  static const _cooldown = Duration(days: 90);
  static bool _requestInFlight = false;
  static bool Function()? _pendingEligibility;

  static bool get canOpenStore =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> openStoreListing() async {
    if (!canOpenStore) return false;
    try {
      return await _channel.invokeMethod<bool>('openStoreListing') ?? false;
    } catch (_) {
      return false;
    }
  }

  final bool Function() _canPrompt;
  final bool _supported;
  final Future<bool> Function() _requestReview;
  final Future<SharedPreferences> Function() _loadPreferences;
  final DateTime Function() _now;
  Timer? _timer;
  bool _started = false;
  bool _disposed = false;
  bool _foreground = false;
  bool _attemptedThisSession = false;

  static Future<bool> _requestNativeReview() async {
    return await _channel.invokeMethod<bool>('requestReview') ?? false;
  }

  static Future<Object?> _handleNativeCall(MethodCall call) async {
    if (call.method != 'canShowReview') throw MissingPluginException();
    try {
      return _pendingEligibility?.call() ?? false;
    } catch (_) {
      return false;
    }
  }

  bool get _eligible => !_disposed && _foreground && _canPrompt();

  void start() {
    if (_started || _disposed || !_supported) return;
    _started = true;
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    _channel.setMethodCallHandler(_handleNativeCall);
    WidgetsBinding.instance.addObserver(this);
    _schedule(_delay);
  }

  void _schedule(Duration delay) {
    if (!_started ||
        _disposed ||
        !_foreground ||
        _attemptedThisSession ||
        _timer != null) {
      return;
    }
    _timer = Timer(delay, () {
      _timer = null;
      unawaited(_tryPrompt());
    });
  }

  Future<void> _tryPrompt() async {
    if (_disposed || !_foreground || _attemptedThisSession) return;
    if (!_canPrompt() || _requestInFlight) {
      _schedule(_retryDelay);
      return;
    }
    _requestInFlight = true;
    try {
      final prefs = await _loadPreferences();
      if (!_eligible) {
        _schedule(_retryDelay);
        return;
      }
      final previous = prefs.getString(_lastAttemptKey);
      final lastAttempt = DateTime.tryParse(previous ?? '');
      final now = _now().toUtc();
      if (lastAttempt != null && now.difference(lastAttempt) < _cooldown) {
        _attemptedThisSession = true;
        return;
      }
      final reservation = now.toIso8601String();
      if (!await prefs.setString(_lastAttemptKey, reservation)) return;
      if (!_eligible) {
        await _restorePrevious(prefs, previous, reservation);
        _schedule(_retryDelay);
        return;
      }
      _attemptedThisSession = true;
      _pendingEligibility = () => _eligible;
      // A timeout has an unknown outcome; keep the reservation to avoid duplicates.
      final requested = await Future<bool>.sync(_requestReview)
          .onError(
            (Object _, StackTrace __) => true,
          )
          .timeout(
            const Duration(minutes: 2),
            onTimeout: () => true,
          );
      if (!requested) await _restorePrevious(prefs, previous, reservation);
    } catch (_) {
      // Review availability must never interrupt reading or app startup.
      _attemptedThisSession = true;
    } finally {
      _pendingEligibility = null;
      _requestInFlight = false;
    }
  }

  Future<void> _restorePrevious(
    SharedPreferences prefs,
    String? previous,
    String reservation,
  ) async {
    if (prefs.getString(_lastAttemptKey) != reservation) return;
    if (previous == null) {
      await prefs.remove(_lastAttemptKey);
    } else {
      await prefs.setString(_lastAttemptKey, previous);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _schedule(_delay);
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    if (_started) WidgetsBinding.instance.removeObserver(this);
  }
}
