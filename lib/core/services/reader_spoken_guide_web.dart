// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:async';
import 'dart:html' as html;

Completer<void>? _pending;
html.SpeechSynthesisUtterance? _utterance;
final _subscriptions = <StreamSubscription<dynamic>>[];
Future<void> speakReaderGuide(String text, String locale) async {
  await stopReaderGuide();
  final speech = html.window.speechSynthesis;
  if (speech == null) throw UnsupportedError('Device speech is unavailable.');
  final voices = speech
      .getVoices()
      .where((v) =>
          v.localService == true &&
          (v.lang ?? '').toLowerCase().split(RegExp('[-_]')).first ==
              locale.split('-').first)
      .toList();
  if (voices.isEmpty) {
    throw UnsupportedError('Install a local voice for this language.');
  }
  final completion = Completer<void>();
  _pending = completion;
  final utterance = html.SpeechSynthesisUtterance(text)
    ..voice = voices.first
    ..lang = locale
    ..rate = 0.9;
  _utterance = utterance;
  _subscriptions.add(utterance.onEnd.listen((_) {
    if (!completion.isCompleted) completion.complete();
  }));
  _subscriptions.add(utterance.onError.listen((_) {
    if (!completion.isCompleted) {
      completion.completeError(StateError('Device speech stopped.'));
    }
  }));
  try {
    speech.speak(utterance);
    await completion.future.timeout(const Duration(minutes: 2));
  } finally {
    if (identical(_utterance, utterance)) await stopReaderGuide();
  }
}

Future<void> stopReaderGuide() async {
  final pending = _pending;
  _pending = null;
  _utterance = null;
  for (final subscription in _subscriptions) {
    await subscription.cancel();
  }
  _subscriptions.clear();
  html.window.speechSynthesis?.cancel();
  if (pending != null && !pending.isCompleted) pending.complete();
}

void prepareReaderGuide() {
  html.window.speechSynthesis?.getVoices();
}
