import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../features/quran_reader/presentation/widgets/reader_motion.dart';

class ReaderHomeWidgetService {
  ReaderHomeWidgetService({required this.snapshot, required this.onOpenReader});
  static const channel = MethodChannel('com.opplexify.quranpakdualpagereader/readingWidget');
  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static final _navigation = <String, ReaderWidgetNavigation>{};
  static ReaderWidgetNavigation navigationFor(String profileId) =>
      _navigation.putIfAbsent(profileId, ReaderWidgetNavigation.new);
  static void registerReaderRoute(Route<dynamic> route) {
    if (!supported) return;
    for (final observer in _navigation.values) {
      if (observer._routes.contains(route)) observer._readerRoutes.add(route);
    }
  }
  final Map<String, Object> Function() snapshot;
  final Future<bool> Function() onOpenReader;
  Timer? _timer;
  bool _disposed = false;

  Future<void> start() async {
    if (!supported || _disposed) return;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'openReader' && !_disposed) return onOpenReader();
      return false;
    });
    await update();
    try {
      if (!_disposed && await channel.invokeMethod<bool>('consumeOpen') == true && !_disposed) {
        await onOpenReader();
      }
    } catch (_) { /* A missing widget bridge must not block reading. */ }
  }

  void scheduleUpdate() {
    if (!supported || _disposed) return;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 200), () => unawaited(update()));
  }

  Future<void> update() async {
    if (!supported || _disposed) return;
    try { await channel.invokeMethod<void>('update', snapshot()); }
    catch (_) { /* The launcher may not support widgets. */ }
  }

  static Future<bool> pin() async {
    if (!supported) return false;
    try { return await channel.invokeMethod<bool>('pin') ?? false; }
    catch (_) { return false; }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    if (supported) channel.setMethodCallHandler(null);
  }
}

class ReaderWidgetNavigation extends NavigatorObserver {
  final _routes = <Route<dynamic>>[];
  final _readerRoutes = <Route<dynamic>>{};
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) { if (previousRoute == null) { _routes.clear(); _readerRoutes.clear(); } _routes.add(route); }
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) { _routes.remove(route); _readerRoutes.remove(route); }
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) { _routes.remove(route); _readerRoutes.remove(route); }
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _readerRoutes.remove(oldRoute);
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (index >= 0 && newRoute != null) _routes[index] = newRoute;
    else if (oldRoute != null) _routes.remove(oldRoute);
  }

  bool openReader(WidgetBuilder builder) {
    final nav = navigator;
    if (nav == null) return false;
    final existing = _routes.where(_readerRoutes.contains).toList();
    if (existing.isNotEmpty) {
      nav.popUntil((route) => identical(route, existing.last));
    } else {
      final route = buildReaderPageRoute<void>(settings: const RouteSettings(name: '/reader-widget'), builder: builder);
      _readerRoutes.add(route);
      unawaited(nav.push<void>(route));
    }
    return true;
  }
}
