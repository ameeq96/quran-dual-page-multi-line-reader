import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_audio_service.dart';

import 'package:flutter/services.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_juz_audio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<void> play(QuranAudioService service, int juz) => service.playJuz(
      juz: juz,
      reciterId: 7,
      reciterName: 'Qari',
      chapterName: (id) => 'Surah $id');
  http.Response metadata(int chapter, {bool missing = false}) => http.Response(
      jsonEncode({
        'audio_file': {
          'audio_url': 'https://example.com/$chapter.mp3',
          'timestamps': missing
              ? []
              : [
                  for (var verse = 1; verse <= 286; verse++)
                    {
                      'verse_key': '$chapter:$verse',
                      'timestamp_from': verse * 1000,
                      'timestamp_to': verse * 1000 + 900
                    }
                ]
        }
      }),
      200);

  test('bundled mapping covers all 6236 Ayahs and 30 contiguous Siparas',
      () async {
    final mapping = QuranJuzAudio.parse(await rootBundle
        .loadString('assets/quran_pages/quran_page_insights.json'));
    expect(mapping.length, 30);
    expect(
        mapping.values
            .expand((r) => r)
            .fold<int>(0, (sum, r) => sum + r.lastVerse - r.firstVerse + 1),
        6236);
    expect(mapping[1]!.first.chapterId, 1);
    expect(mapping[1]!.last.lastVerse, 141);
    expect(mapping[2]!.single.firstVerse, 142);
    expect(mapping[2]!.single.lastVerse, 252);
    expect(mapping[30]!.first.chapterId, 78);
    expect(mapping[30]!.last.chapterId, 114);
    await expectLater(QuranJuzAudio.ranges(31), throwsArgumentError);
    expect(() => QuranJuzAudio.parse('{"pages":[]}'), throwsFormatException);
  });
  test('partial chapter uses exact clipping and rebased Ayah timing', () async {
    final player = _Player();
    final service = _Service(
        player,
        MockClient((request) async =>
            metadata(int.parse(request.url.pathSegments.last))));
    addTearDown(service.dispose);
    await play(service, 2);
    final children = (player.lastSource! as ConcatenatingAudioSource).children;
    expect(children, hasLength(1));
    final clip = children.single as ClippingAudioSource;
    expect(clip.start, const Duration(seconds: 142));
    expect(clip.end, const Duration(milliseconds: 252900));
    expect(service.verseKeyAtPosition(Duration.zero), '2:142');
    expect(service.practiceRangeForAyah('2:142')!.end,
        const Duration(milliseconds: 900));
    expect(QuranJuzPlayback.forPlayer(service)!.originalOffset,
        const Duration(seconds: 142));
    expect(player.plays, 1);
    await service.pause();
    await service.resume();
    expect(player.plays, 2);
    await service.stop();
    expect(QuranJuzPlayback.forPlayer(service), isNull);
    player.indices.add(0);
    expect(service.loadedChapterId, isNull);
  });
  test(
      'headset track changes keep Juz boundaries and normal Surah clears metadata',
      () async {
    final player = _Player();
    final service = _Service(
        player,
        MockClient((request) async =>
            metadata(int.parse(request.url.pathSegments.last))));
    addTearDown(service.dispose);
    await play(service, 1);
    final children = (player.lastSource! as ConcatenatingAudioSource).children;
    expect(children, hasLength(2));
    expect((children.first as ClippingAudioSource).start, Duration.zero);
    player.indices.add(1);
    expect(service.loadedChapterId, 2);
    expect(QuranJuzPlayback.forPlayer(service)!.juz, 1);
    expect((children.last as ClippingAudioSource).end,
        const Duration(milliseconds: 141900));
    await service.playChapter(
        reciterId: 7, chapterId: 3, chapterName: 'Three', reciterName: 'Qari');
    expect(QuranJuzPlayback.forPlayer(service), isNull);
    player.indices.add(1);
    expect(service.loadedChapterId, 3);
  });
  test(
      'long Sipara prepares every source with at most four concurrent requests',
      () async {
    var active = 0, peak = 0, calls = 0;
    final player = _Player();
    final service = _Service(player, MockClient((request) async {
      active++;
      calls++;
      if (active > peak) peak = active;
      await Future<void>.delayed(const Duration(milliseconds: 1));
      active--;
      return metadata(int.parse(request.url.pathSegments.last));
    }));
    addTearDown(service.dispose);
    await play(service, 30);
    expect(calls, 37);
    expect(peak, lessThanOrEqualTo(4));
    final children = (player.lastSource! as ConcatenatingAudioSource).children;
    expect(children, hasLength(37));
    expect((children.first as ClippingAudioSource).start, Duration.zero);
    expect((children.last as ClippingAudioSource).end, isNull);
    player.indices.add(36);
    expect(service.loadedChapterId, 114);
  });
  test('late source loading and old headset events cannot restart after Stop',
      () async {
    final player = _Player()..sourceGate = Completer<Duration?>();
    final service = _Service(
        player,
        MockClient((request) async =>
            metadata(int.parse(request.url.pathSegments.last))));
    addTearDown(service.dispose);
    final pending = play(service, 2);
    await player.sourceEntered.future;
    player.indices.add(0);
    expect(QuranJuzPlayback.forPlayer(service), isNull);
    await service.stop();
    player.sourceGate!.complete(const Duration(seconds: 110));
    await pending;
    expect(player.plays, 0);
    expect(QuranJuzPlayback.forPlayer(service), isNull);
  });
  test('missing exact timings never start a wrong whole Surah', () async {
    final player = _Player();
    final service =
        _Service(player, MockClient((_) async => metadata(2, missing: true)));
    addTearDown(service.dispose);
    await expectLater(play(service, 2), throwsStateError);
    expect(player.plays, 0);
    expect(player.sourceLoads, 0);
  });
  for (final cancel in ['stop', 'pause', 'reset']) {
    test('$cancel while metadata pending prevents a late Juz start', () async {
      final entered = Completer<void>(), response = Completer<http.Response>();
      final player = _Player();
      final service = _Service(player, MockClient((_) {
        entered.complete();
        return response.future;
      }));
      addTearDown(service.dispose);
      final pending = play(service, 2);
      await entered.future;
      if (cancel == 'stop') {
        await service.stop();
      } else if (cancel == 'pause') {
        await service.pause();
      } else {
        await service.resetPlayback();
      }
      response.complete(metadata(2));
      await pending;
      expect(player.plays, 0);
      expect(player.sourceLoads, 0);
    });
  }
  test('missing, duplicate and overlapping boundary timestamps are rejected',
      () {
    const range = QuranJuzAudioRange(
        chapterId: 2, firstVerse: 142, lastVerse: 143, chapterLastVerse: 286);
    final timing = {
      'verse_key': '2:142',
      'timestamp_from': 1000,
      'timestamp_to': 2000
    };
    expect(() => range.clip([timing]), throwsStateError);
    expect(() => range.clip([timing, timing]), throwsStateError);
    expect(
        () => range.clip([
              timing,
              {
                'verse_key': '2:143',
                'timestamp_from': 1500,
                'timestamp_to': 2500
              }
            ]),
        throwsStateError);
  });
}

class _Service extends QuranAudioService {
  _Service(AudioPlayer player, http.Client client)
      : super(player: player, client: client);
  @override
  Future<String?> localFilePathForChapter(
          {required int reciterId, required int chapterId}) async =>
      null;
}

class _Player implements AudioPlayer {
  final positions = StreamController<Duration>.broadcast(sync: true);
  final sourceEntered = Completer<void>();
  Completer<Duration?>? sourceGate;
  final indices = StreamController<int?>.broadcast(sync: true);
  AudioSource? lastSource;
  double _speed = 1;
  int pitchChanges = 0;
  @override
  Stream<int?> get currentIndexStream => indices.stream;
  @override
  int? get currentIndex => 0;
  @override
  double get speed => _speed;
  @override
  Future<void> setSpeed(double speed) async {
    _speed = speed;
  }

  @override
  Future<void> setPitch(double pitch) async {
    pitchChanges++;
  }

  int plays = 0;
  int pauses = 0;
  int sourceLoads = 0;
  bool _playing = false;
  @override
  bool get playing => _playing;
  @override
  Duration? get duration => const Duration(minutes: 1);
  @override
  ProcessingState get processingState => ProcessingState.ready;
  @override
  Stream<Duration> get positionStream => positions.stream;
  @override
  Future<Duration?> setAudioSource(AudioSource source,
      {bool preload = true,
      int? initialIndex,
      Duration? initialPosition}) async {
    sourceLoads++;
    lastSource = source;
    if (!sourceEntered.isCompleted) sourceEntered.complete();
    return sourceGate == null ? const Duration(minutes: 1) : sourceGate!.future;
  }

  @override
  Future<void> pause() async {
    pauses++;
    _playing = false;
  }

  @override
  Future<void> stop() async {
    _playing = false;
  }

  @override
  Future<void> play() async {
    plays++;
    _playing = true;
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {}
  @override
  Future<void> setLoopMode(LoopMode mode) async {}
  @override
  Future<void> dispose() async {
    await positions.close();
    await indices.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
