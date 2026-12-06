import 'dart:async';
import 'package:flutter/material.dart';
import '../prayer/prayer_reminder_service.dart';
import 'reader_voice_commands.dart';
import 'reader_spoken_guide_stub.dart'
    if (dart.library.io) 'reader_spoken_guide_io.dart'
    if (dart.library.html) 'reader_spoken_guide_web.dart' as platform;

class ReaderSpokenGuide extends ChangeNotifier with WidgetsBindingObserver {
  ReaderSpokenGuide(
      {Future<void> Function(String, String)? speakPlatform,
      Future<void> Function()? stopPlatform})
      : _speak = speakPlatform ?? platform.speakReaderGuide,
        _stop = stopPlatform ?? platform.stopReaderGuide {
    platform.prepareReaderGuide();
    WidgetsBinding.instance.addObserver(this);
    PrayerReminderService.instance.addListener(_prayerChanged);
  }
  final Future<void> Function(String, String) _speak;
  final Future<void> Function() _stop;
  static ReaderSpokenGuide? _owner;
  bool active = false, _disposed = false;
  int _generation = 0;
  static Future<void> stopActive() async {
    await _owner?.stop();
  }

  void _prayerChanged() {
    if (PrayerReminderService.instance.playing) unawaited(stop());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(stop());
  }

  Future<bool> speak(String text, String locale) async {
    if (_disposed ||
        !const ['en-US', 'ur-PK', 'ar-SA'].contains(locale) ||
        text.trim().isEmpty ||
        text.length > 2000 ||
        RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]').hasMatch(text)) {
      throw const FormatException('Choose valid guide text and language.');
    }
    if (PrayerReminderService.instance.playing) {
      throw StateError('Pause audio before starting the guide.');
    }
    final previous = _owner;
    previous?._cancelState();
    final generation = ++_generation;
    _owner = this;
    try {
      if (previous != null) {
        try {
          await previous._stop();
        } catch (_) {}
      }
      await ReaderVoiceCommands.stopActive();
      if (_disposed ||
          generation != _generation ||
          !identical(_owner, this) ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          PrayerReminderService.instance.playing) {
        return false;
      }
      active = true;
      notifyListeners();
      await _speak(text, locale);
      return !_disposed && generation == _generation && identical(_owner, this);
    } catch (_) {
      if (generation == _generation && !_disposed) {
        try {
          await _stop();
        } catch (_) {}
        rethrow;
      }
      return false;
    } finally {
      if (generation == _generation && identical(_owner, this)) {
        _owner = null;
        active = false;
        if (!_disposed) notifyListeners();
      }
    }
  }

  void _cancelState() {
    ++_generation;
    active = false;
    if (!_disposed) notifyListeners();
  }

  Future<void> stop() async {
    _cancelState();
    if (!identical(_owner, this)) return;
    _owner = null;
    try {
      await _stop();
    } catch (_) {/* The operating system may have already stopped speech. */}
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    PrayerReminderService.instance.removeListener(_prayerChanged);
    unawaited(stop());
    super.dispose();
  }
}
