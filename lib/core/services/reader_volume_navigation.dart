import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device preference; volume keys remain normal outside the visible reader.
abstract final class ReaderVolumeNavigation {
  static const channel =
      MethodChannel('com.opplexify.quranpakdualpagereader/readerTools');
  static const preferenceKey = 'reader.volumeNavigation';
  static final enabled = ValueNotifier<bool>(false);
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> load() async {
    enabled.value =
        (await SharedPreferences.getInstance()).getBool(preferenceKey) ?? false;
  }

  static Future<void> setEnabled(bool value) async {
    if (!await (await SharedPreferences.getInstance())
        .setBool(preferenceKey, value)) {
      throw StateError('Unable to save volume navigation.');
    }
    enabled.value = value;
  }
}
