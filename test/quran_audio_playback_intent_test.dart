import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_audio_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final metadata = jsonEncode({
    'audio_file': {
      'audio_url': 'https://audio.example.com/one.mp3',
      'timestamps': <Object>[],
    }
  });
  late _Player player;
  late QuranAudioService service;
  setUp(() => player = _Player());
  tearDown(() => service.dispose());
  Future<void> load() => service.playChapter(
      reciterId: 7,
      chapterId: 1,
      chapterName: 'Al-Fatihah',
      reciterName: 'Test reciter');

  test('interruption pauses and never resumes without an explicit Play', () async {
    final interruptions = StreamController<void>.broadcast(sync: true);
    addTearDown(interruptions.close);
    service = _Service(player, MockClient((_) async => http.Response(metadata, 200)), interruptions: interruptions.stream);
    await load();
    expect(player.playing, isTrue);
    interruptions.add(null);
    await Future<void>.delayed(Duration.zero);
    expect(player.playing, isFalse);
    final plays = player.plays;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(player.plays, plays);
    await service.resume();
    expect(player.playing, isTrue);
    expect(player.plays, plays + 1);
  });

  test('interruption cancels late metadata and repeat practice starts', () async {
    final interruptions = StreamController<void>.broadcast(sync: true);
    addTearDown(interruptions.close);
    final requested = Completer<void>(), response = Completer<http.Response>();
    service = _Service(player, MockClient((_) { requested.complete(); return response.future; }), interruptions: interruptions.stream);
    final pending = load();
    await requested.future;
    interruptions.add(null);
    response.complete(http.Response(metadata, 200));
    await pending;
    expect(player.plays, 0);
    expect(player.sourceLoads, 0);
  });

  test('speed changes preserve pitch and reject unsupported values', () async {
    service = _Service(player, MockClient((_) async => http.Response(metadata, 200)));
    await service.setPlaybackSpeed(.75); expect(player.speed, .75); expect(player.pitchChanges, 0);
    await service.setPlaybackSpeed(1.25); expect(player.speed, 1.25); expect(player.pitchChanges, 0);
    await expectLater(service.setPlaybackSpeed(double.nan), throwsArgumentError);
    await expectLater(service.setPlaybackSpeed(9), throwsArgumentError);
    expect(player.speed, 1.25);
  });

  test('offline queue exposes real tagged tracks and follows headset index changes', () async {
    var networkCalls = 0;
    service = _OfflineService(player, MockClient((_) async { networkCalls++; throw StateError('No network'); }),
      path: (id) async => 'C:/test/quran-$id.mp3');
    final selected = <int>[];
    await service.playOfflineQueue(reciterId: 7, reciterName: 'Test reciter',
      chapters: [(chapterId: 1, chapterName: 'One'), (chapterId: 2, chapterName: 'Two')], onChapterChanged: selected.add);
    expect(networkCalls, 0); expect(player.lastSource, isA<ConcatenatingAudioSource>());
    final children = (player.lastSource! as ConcatenatingAudioSource).children;
    expect(children.length, 2); expect((children.first as UriAudioSource).tag.id, 'quran-7-1');
    expect(service.loadedChapterId, 1);
    player.indices.add(1); expect(service.loadedChapterId, 2); expect(selected.last, 2);
    await service.pause(); await service.resume(); player.indices.add(0);
    expect(service.loadedChapterId, 1); expect(selected.last, 1);
    await service.playChapter(reciterId: 7, chapterId: 3, chapterName: 'Three', reciterName: 'Test reciter');
    player.indices.add(1); expect(service.loadedChapterId, 3);
  });

  test('missing offline track and duplicate selection never load a partial queue', () async {
    service = _OfflineService(player, MockClient((_) async => throw StateError('No network')),
      path: (id) async => id == 1 ? 'C:/test/one.mp3' : null);
    await expectLater(service.playOfflineQueue(reciterId: 7, reciterName: 'Qari',
      chapters: [(chapterId: 1, chapterName: 'One'), (chapterId: 2, chapterName: 'Two')]), throwsStateError);
    expect(player.sourceLoads, 0); expect(player.plays, 0);
    await expectLater(service.playOfflineQueue(reciterId: 7, reciterName: 'Qari',
      chapters: [(chapterId: 1, chapterName: 'One'), (chapterId: 1, chapterName: 'One')]), throwsArgumentError);
    expect(player.sourceLoads, 0);
  });

  test('failed queue load removes its headset index listener', () async {
    service = _OfflineService(player, MockClient((_) async => throw StateError('No network')),
      path: (_) async => 'C:/test/one.mp3');
    player.sourceGate = Completer<Duration?>();
    final loading = service.playOfflineQueue(reciterId: 7, reciterName: 'Qari',
      chapters: [(chapterId: 1, chapterName: 'One')]);
    final failure = expectLater(loading, throwsStateError);
    await player.sourceEntered.future; player.sourceGate!.completeError(StateError('Cannot load audio'));
    await failure; player.indices.add(0);
    expect(service.loadedChapterId, isNull); expect(player.plays, 0);
  });

  test('pause during offline queue preparation cancels a late automatic start', () async {
    final requested = Completer<void>(); final path = Completer<String?>();
    service = _OfflineService(player, MockClient((_) async => throw StateError('No network')),
      path: (_) { requested.complete(); return path.future; });
    final loading = service.playOfflineQueue(reciterId: 7, reciterName: 'Qari', chapters: [(chapterId: 1, chapterName: 'One')]);
    await requested.future; await service.pause(); path.complete('C:/test/one.mp3'); await loading;
    expect(player.sourceLoads, 0); expect(player.plays, 0);
  });

  for (final action in ['pause', 'stop', 'reset']) {
    test('a late metadata response cannot auto-play after $action', () async {
      final requested = Completer<void>();
      final response = Completer<http.Response>();
      service = _Service(player, MockClient((_) {
        requested.complete();
        return response.future;
      }));
      final loading = load();
      await requested.future;
      if (action == 'pause') {
        await service.pause();
      } else if (action == 'stop') {
        await service.stop();
      } else {
        await service.resetPlayback();
      }
      response.complete(http.Response(metadata, 200));
      await loading;
      expect(player.plays, 0);
      expect(player.sourceLoads, 0);
      expect(service.loadedChapterId, isNull);
    });
  }

  test('a source already loading cannot auto-play after stop', () async {
    service =
        _Service(player, MockClient((_) async => http.Response(metadata, 200)));
    player.sourceGate = Completer<Duration?>();
    final loading = load();
    await player.sourceEntered.future;
    await service.stop();
    player.sourceGate!.complete(const Duration(minutes: 1));
    await loading;
    expect(player.sourceLoads, 1);
    expect(player.plays, 0);
    expect(service.loadedChapterId, isNull);
  });

  testWidgets('sleep expiry invalidates a pending metadata request',
      (tester) async {
    late Completer<http.Response> response;
    late Future<void> loading;
    await tester.runAsync(() async {
      final requested = Completer<void>();
      response = Completer<http.Response>();
      service = _Service(player, MockClient((_) {
        requested.complete();
        return response.future;
      }));
      loading = load();
      await requested.future;
    });
    service.practice.setSleepTimer(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      response.complete(http.Response(metadata, 200));
      await loading;
    });
    expect(player.plays, 0);
    expect(player.sourceLoads, 0);
    expect(player.pauses, greaterThan(0));
  });

  testWidgets(
      'manual resume cancels a repeat gap without cancelling valid practice starts',
      (tester) async {
    service =
        _Service(player, MockClient((_) async => http.Response(metadata, 200)));
    await tester.runAsync(load);
    await service.practice.begin(
        start: Duration.zero,
        end: const Duration(seconds: 4),
        repetitions: 3,
        gap: const Duration(seconds: 5));
    expect(service.practice.active, isTrue);
    expect(player.plays, 2);
    player.positions.add(const Duration(seconds: 4));
    await tester.pump();
    expect(service.practice.waiting, isTrue);
    await service.resume();
    final plays = player.plays;
    await tester.pump(const Duration(seconds: 10));
    expect(player.plays, plays);
    expect(service.practice.active, isFalse);
  });
}

class _Service extends QuranAudioService {
  _Service(AudioPlayer player, http.Client client, {Stream<void>? interruptions})
      : super(player: player, client: client, interruptionEvents: interruptions);
  @override
  Future<String?> localFilePathForChapter(
          {required int reciterId, required int chapterId}) async =>
      null;
}

class _OfflineService extends QuranAudioService {
  _OfflineService(AudioPlayer player, http.Client client, {required this.path}) : super(player: player, client: client);
  final Future<String?> Function(int) path;
  @override Future<String?> localFilePathForChapter({required int reciterId, required int chapterId}) => path(chapterId);
}

class _Player implements AudioPlayer {
  final positions = StreamController<Duration>.broadcast(sync: true);
  final sourceEntered = Completer<void>();
  Completer<Duration?>? sourceGate;
  final indices = StreamController<int?>.broadcast(sync: true);
  AudioSource? lastSource;
  double _speed = 1;
  int pitchChanges = 0;
  @override Stream<int?> get currentIndexStream => indices.stream;
  @override int? get currentIndex => 0;
  @override double get speed => _speed;
  @override Future<void> setSpeed(double speed) async { _speed = speed; }
  @override Future<void> setPitch(double pitch) async { pitchChanges++; }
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
