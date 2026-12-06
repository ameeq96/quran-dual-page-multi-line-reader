import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'system_ui_fullscreen_stub.dart'
    if (dart.library.js_interop) 'system_ui_fullscreen_web.dart' as browser_ui;

abstract final class SystemUiService {
  static const _readerTools = MethodChannel('com.opplexify.quranpakdualpagereader/readerTools');
  static Object? _awakeOwner;
  static Future<bool> setReaderAwake(bool enabled, {Object? owner}) async {
    if (!enabled && owner != null && !identical(owner, _awakeOwner)) return true;
    _awakeOwner = enabled ? owner : null;
    try {
      if (kIsWeb) return await browser_ui.setReaderAwake(enabled);
      if (defaultTargetPlatform != TargetPlatform.android) return false;
      await _readerTools.invokeMethod<void>('keepScreenOn', enabled);
      return true;
    } catch (_) { return false; }
  }
  static Future<Map<String, Object?>> appInfo() async {
    if (kIsWeb) return const {'platform': 'web', 'version': String.fromEnvironment('APP_VERSION', defaultValue: 'unavailable')};
    try { return Map<String, Object?>.from(await _readerTools.invokeMapMethod<String, Object?>('appInfo') ?? const {}); }
    catch (_) { return {'platform': defaultTargetPlatform.name, 'version': 'unavailable'}; }
  }

  static String healthSummary({required Map<String, Object?> app, int? scanBytes, int? audioFiles, String scanCheck = 'not checked'}) {
    final version = app['version'] is String ? app['version'] : 'unavailable';
    final build = app['build'] is num ? ' (${app['build']})' : '';
    return 'Quran app health\nPlatform: ${app['platform'] ?? 'unavailable'}\nVersion: $version$build\n'
      'Downloaded scan bytes: ${scanBytes ?? 'unavailable'}\nSaved audio files found: ${audioFiles ?? 'unavailable'}\n'
      'Current scan check: $scanCheck\n'
      'Local checks only. This report contains no account, location, notes, bookmarks or reading history.\n';
  }

  static Future<void> allowReaderOrientations() {
    return SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  static Future<void> setFullscreen(bool enabled) async {
    if (kIsWeb) {
      await browser_ui.setBrowserFullscreen(enabled);
      return;
    }
    await SystemChrome.setEnabledSystemUIMode(
      enabled ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Color(0x00000000),
        systemNavigationBarColor: Color(0x00000000),
      ),
    );
  }

  static Future<void> restoreDefaultUi() async {
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    await setFullscreen(false);
  }
}
