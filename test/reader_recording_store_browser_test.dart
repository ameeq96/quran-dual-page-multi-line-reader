@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_flutter_app/core/services/reader_recording_store.dart';

@JS('eval')
external JSAny? _evaluate(JSString code);
Object? _read(String code) => _evaluate(code.toJS)?.dartify();

void main() {
  if (const bool.fromEnvironment('RECORDING_BROWSER_PROBE')) {
    WidgetsFlutterBinding.ensureInitialized();
    _runBrowserProbe();
    return;
  }
  const profileA = 'p_aaaaaaaaaaaaaaaaaaaaaaaa';
  const profileB = 'p_bbbbbbbbbbbbbbbbbbbbbbbb';
  late ReaderRecordingStore first;
  late ReaderRecordingStore second;
  final stores = <ReaderRecordingStore>[];
  const limits =
      ReaderRecordingLimits(count: 2, totalBytes: 16, singleBytes: 8);
  Future<ReaderLocalRecording> save(ReaderRecordingStore store, String label) =>
      store.save(
          bytes: Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]),
          mimeType: 'audio/webm',
          duration: const Duration(seconds: 2),
          label: label,
          reference: 'Al-Fatihah',
          chapterId: 1);
  Future<void> waitFor(bool Function() done) async {
    final until = DateTime.now().add(const Duration(seconds: 3));
    while (!done() && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(done(), isTrue);
  }

  setUp(() async {
    _evaluate(_fakePlayback.toJS);
    first = ReaderRecordingStore(profileId: profileA, limits: limits);
    second = ReaderRecordingStore(profileId: profileB, limits: limits);
    stores.addAll([first, second]);
    for (final store in [first, second]) {
      await store.refresh();
      for (final recording in store.recordings) {
        await store.delete(recording.id);
      }
    }
  });
  tearDown(() async {
    for (final store in [first, second]) {
      await store.refresh();
      for (final recording in store.recordings) {
        await store.delete(recording.id);
      }
    }
    for (final store in stores) {
      store.dispose();
    }
    stores.clear();
    _evaluate('window.__recordingPlayback.restore()'.toJS);
  });
  test('saved audio and metadata survive opening a new library instance',
      () async {
    final saved = await save(first, 'First practice');
    final reopened = ReaderRecordingStore(profileId: profileA, limits: limits);
    stores.add(reopened);
    await reopened.refresh();
    expect(reopened.recordings.single.id, saved.id);
    expect(reopened.recordings.single.reference, 'Al-Fatihah');
    expect(reopened.recordings.single.bytes, 8);
  });
  test('profiles cannot read or delete each other recordings', () async {
    final saved = await save(first, 'Private to A');
    await second.refresh();
    expect(second.recordings, isEmpty);
    await second.delete(saved.id);
    await first.refresh();
    expect(first.recordings.single.id, saved.id);
    await expectLater(
        second.play(saved.id), throwsA(isA<ReaderRecordingFailure>()));
  });
  test('quota rejection retains both clips and deletion makes space', () async {
    await save(first, 'One');
    await save(first, 'Two');
    final ids = first.recordings.map((entry) => entry.id).toSet();
    await expectLater(
        save(first, 'Three'), throwsA(isA<ReaderRecordingFailure>()));
    await first.refresh();
    expect(first.recordings.map((entry) => entry.id).toSet(), ids);
    await first.delete(ids.first);
    await save(first, 'Replacement');
    expect(first.recordings.length, 2);
  });
  test(
      'comparison plays exactly two selected clips sequentially and revokes URLs',
      () async {
    final a = await save(first, 'One');
    final b = await save(first, 'Two');
    await first.compare(a.id, b.id);
    expect(first.playingId, a.id);
    expect(first.comparisonIndex, 1);
    _evaluate('window.__recordingPlayback.finish(0)'.toJS);
    await waitFor(() => first.playingId == b.id);
    expect(first.comparisonIndex, 2);
    _evaluate('window.__recordingPlayback.finish(1)'.toJS);
    await waitFor(() => first.playingId == null);
    expect(_read('window.__recordingPlayback.plays'), 2);
    expect(_read('window.__recordingPlayback.revokes'), 2);
  });
  test('stop during an asynchronous playback lookup cannot restart audio',
      () async {
    final a = await save(first, 'One');
    final playing = first.play(a.id);
    first.stopPlayback();
    await playing;
    expect(first.playingId, isNull);
    expect(_read('window.__recordingPlayback.plays'), 0);
  });
  test('timestamp playback starts at the saved offset and rejects out-of-bounds offsets',() async {
    final clip=await save(first,'Timestamp test');
    await first.playFrom(clip.id,const Duration(milliseconds:1200));
    expect(first.playingId,clip.id);
    expect(_read('window.__recordingPlayback.elements[0].currentTime'),1.2);
    await expectLater(first.playFrom(clip.id,const Duration(seconds:2)),throwsA(isA<ReaderRecordingFailure>()));
    await expectLater(second.playFrom(clip.id,Duration.zero),throwsA(isA<ReaderRecordingFailure>()));
    first.stopPlayback();
  });
  test('stopping while timestamp metadata loads cannot restart playback',() async {
    final clip=await save(first,'Cancelled timestamp');
    final playing=first.playFrom(clip.id,const Duration(milliseconds:500));
    first.stopPlayback();await playing;
    expect(first.playingId,isNull);expect(_read('window.__recordingPlayback.plays'),0);
  });
}

Future<void> _runBrowserProbe() async {
  final results=<String>[];
  void check(bool value,String message) { if(!value) throw StateError(message); }
  void show() => runApp(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:Padding(
    padding:const EdgeInsets.all(24),child:SelectableText(results.join('\n'),style:const TextStyle(fontSize:22)))))));
  final suffix=DateTime.now().microsecondsSinceEpoch.toRadixString(16).padLeft(24,'0');
  final a=ReaderRecordingStore(profileId:'p_$suffix');
  final b=ReaderRecordingStore(profileId:'p_${suffix.substring(0,23)}${suffix.endsWith('f')?'e':'f'}');
  final ids=<String>[];
  ReaderRecordingStore? reopened;
  _evaluate(_fakePlayback.toJS);
  try {
    await a.refresh();
    for(final label in ['Earlier','Later']) {
      final clip=await a.save(bytes:Uint8List.fromList([1,2,3,4,5,6,7,8]),mimeType:'audio/webm',duration:const Duration(seconds:2),label:label,reference:'2:153');
      ids.add(clip.id);
    }
    reopened=ReaderRecordingStore(profileId:a.profileId);await reopened.refresh();
    check(reopened.recordings.length==2,'Saved recordings did not persist.');
    results.add('PASS: browser recordings persist in their local profile');show();
    await a.compare(ids[0],ids[1]);check(a.playingId==ids[0],'Comparison did not start at first clip.');
    final elementIndex=(_read('window.__recordingPlayback.elements.length') as num).toInt()-1;
    _evaluate('window.__recordingPlayback.finish($elementIndex)'.toJS);
    for(var n=0;n<100 && a.playingId!=ids[1];n++) { await Future<void>.delayed(const Duration(milliseconds:20)); }
    check(a.playingId==ids[1] && a.comparisonIndex==2,'Second selected clip did not follow.');a.stopPlayback();
    results.add('PASS: only the two selected clips play in order');show();
    await a.playFrom(ids[0],const Duration(milliseconds:1200));
    check(_read('window.__recordingPlayback.elements.slice(-1)[0].currentTime')==1.2,'Timestamp was not applied.');a.stopPlayback();
    var rejected=false;
    try { await a.playFrom(ids[0],const Duration(seconds:2)); } on ReaderRecordingFailure { rejected=true; }
    check(rejected,'Out-of-range timestamp was accepted.');
    rejected=false;
    try { await b.playFrom(ids[0],Duration.zero); } on ReaderRecordingFailure { rejected=true; }
    check(rejected,'Another profile could play the clip.');
    results.add('PASS: timestamp seeking, duration bounds and profile isolation');show();
    final before=_read('window.__recordingPlayback.plays');
    final pending=a.playFrom(ids[0],const Duration(milliseconds:500));a.stopPlayback();await pending;
    check(a.playingId==null && _read('window.__recordingPlayback.plays')==before,'Cancelled timestamp restarted playback.');
    results.add('PASS: stopping during lookup prevents delayed audio');show();
  } catch(error) { results.add('FAIL: $error');show(); }
  finally {
    a.stopPlayback();
    for(final id in ids) { await a.delete(id); }
    reopened?.dispose();a.dispose();b.dispose();_evaluate('window.__recordingPlayback.restore()'.toJS);
  }
}

const _fakePlayback = r'''
(() => {
  const OriginalAudio = window.Audio;
  const originalRevoke = URL.revokeObjectURL;
  const state = window.__recordingPlayback = {elements: [], plays: 0, revokes: 0,
    finish(index) { this.elements[index].dispatchEvent(new Event('ended')); },
    restore() { window.Audio = OriginalAudio; URL.revokeObjectURL = originalRevoke; delete window.__recordingPlayback; }
  };
  function TestAudio(src) {
    const audio = new OriginalAudio();
    Object.defineProperties(audio, {
      readyState: {get: () => 1},
      duration: {get: () => 2},
      currentTime: {value: 0, writable: true},
      play: {value: () => { state.plays++; return Promise.resolve(); }},
      pause: {value: () => {}},
    });
    state.elements.push(audio);
    return audio;
  }
  TestAudio.prototype = OriginalAudio.prototype;
  window.Audio = TestAudio;
  URL.revokeObjectURL = url => { state.revokes++; originalRevoke.call(URL, url); };
})();
''';
