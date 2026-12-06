import 'package:flutter/foundation.dart';
import 'package:my_flutter_app/core/services/system_ui_service.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_flutter_app/core/services/reader_update_service.dart';

Map<String, Object?> _nativeState(
        {int version = 9,
        int status = 0,
        bool available = true,
        bool allowed = true,
        int revision = 1}) =>
    {
      'available': available,
      'flexibleAllowed': allowed,
      'versionCode': version,
      'installStatus': status,
      'revision': revision,
    };

class _UpdatePlatform {
  Map<String, Object?> state = _nativeState();
  Object? startResult = {'launched': true, 'accepted': false, 'versionCode': 9};
  bool completeResult = true, fail = false;
  Completer<Object?>? pendingState, pendingStart, pendingComplete;
  final calls = <String>[];
  Map<String, Object?>? startArgs;

  int count(String method) => calls.where((call) => call == method).length;

  Future<Object?> invoke(String method, Map<String, Object?>? args) {
    calls.add(method);
    if (fail) throw PlatformException(code: 'unavailable');
    switch (method) {
      case 'getState':
        return pendingState?.future ?? Future.value(Map.of(state));
      case 'startFlexible':
        startArgs = args;
        return pendingStart?.future ?? Future.value(startResult);
      case 'complete':
        return pendingComplete?.future ?? Future.value(completeResult);
      default:
        throw StateError('Unexpected method $method');
    }
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.opplexify.quranpakdualpagereader/update');
  const codec = StandardMethodCodec();
  const versionKey = 'reader.update.lastPromptVersionCode';
  const promptedAtKey = 'reader.update.lastPromptAt';
  final now = DateTime.utc(2026, 11, 22, 12);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  Future<Object?> fromNative(String method, Object? args) async {
    final reply = Completer<ByteData?>();
    binding.channelBuffers.push(channel.name,
        codec.encodeMethodCall(MethodCall(method, args)), reply.complete);
    return codec.decodeEnvelope((await reply.future)!);
  }

  ReaderUpdateService create(
    _UpdatePlatform platform, {
    bool Function()? canPrompt,
    VoidCallback? onDownloaded,
    DateTime Function()? clock,
    bool supported = true,
  }) =>
      ReaderUpdateService.forTesting(
        canPrompt: canPrompt ?? () => true,
        onDownloaded: onDownloaded ?? () {},
        invoke: platform.invoke,
        supported: supported,
        now: clock ?? () => now,
      );

  test('app health serializes only diagnostic fields', () {
    final report = SystemUiService.healthSummary(app: {'platform': 'android', 'version': '1.2.14', 'build': 22,
      'email': 'private@example.com', 'notes': 'PRIVATE_NOTE'}, scanBytes: 4096, audioFiles: 2, scanCheck: 'ready');
    expect(report, contains('1.2.14 (22)')); expect(report, contains('4096'));
    expect(report, isNot(contains('PRIVATE_NOTE'))); expect(report, isNot(contains('private@example.com')));
  });
  test('screen-on requests from an old reader cannot release a newer reader', () async {
    const channel = MethodChannel('com.opplexify.quranpakdualpagereader/readerTools');
    final calls = <bool>[];
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'keepScreenOn') calls.add(call.arguments as bool);
      if (call.method == 'appInfo') return {'platform': 'android', 'version': '1.2.14', 'build': 22};
      return null;
    });
    try {
      final first = Object(), second = Object();
      await SystemUiService.setReaderAwake(true, owner: first);
      await SystemUiService.setReaderAwake(true, owner: second);
      await SystemUiService.setReaderAwake(false, owner: first);
      expect(calls, [true, true]);
      await SystemUiService.setReaderAwake(false, owner: second);
      expect(calls, [true, true, false]);
      expect((await SystemUiService.appInfo())['build'], 22);
    } finally { binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null); debugDefaultTargetPlatformOverride = null; }
  });

  testWidgets(
      'offers one flexible consent after startup delay and never auto restarts',
      (tester) async {
    final platform = _UpdatePlatform();
    final service = create(platform);
    addTearDown(service.dispose);
    service.start();
    service.start();
    await tester.pump();
    await tester.pump(const Duration(seconds: 14));
    expect(platform.count('startFlexible'), 0);
    await tester.pump(const Duration(seconds: 1));
    expect(platform.count('startFlexible'), 1);
    expect(platform.startArgs?['ownerId'], isA<String>());
    expect(platform.count('complete'), 0);
    await tester.pump(const Duration(minutes: 1));
    expect(platform.count('startFlexible'), 1);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(versionKey), 9);
    expect(prefs.getString(promptedAtKey), now.toIso8601String());
    expect(service.blocksReview, isFalse);
    service.dispose();
  });

  for (final scenario in <String, Map<String, Object?>>{
    'unavailable': _nativeState(available: false),
    'flexible not allowed': _nativeState(allowed: false),
    'already downloading': _nativeState(status: 2),
  }.entries) {
    testWidgets('${scenario.key} never launches consent or completes an update',
        (tester) async {
      final platform = _UpdatePlatform()..state = scenario.value;
      final service = create(platform);
      addTearDown(service.dispose);
      service.start();
      await tester.pump();
      await tester.pump(const Duration(seconds: 15));
      expect(platform.count('startFlexible'), 0);
      expect(await service.completeUpdate(), isFalse);
      expect(platform.count('complete'), 0);
      service.dispose();
    });
  }

  testWidgets('background time cannot launch consent and resume waits again',
      (tester) async {
    final platform = _UpdatePlatform();
    final service = create(platform);
    addTearDown(service.dispose);
    service.start();
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 1));
    expect(platform.count('startFlexible'), 0);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(seconds: 14));
    expect(platform.count('startFlexible'), 0);
    await tester.pump(const Duration(seconds: 1));
    expect(platform.count('startFlexible'), 1);
    service.dispose();
  });

  testWidgets(
      'audio or an unsafe screen defers the offer without consuming cooldown',
      (tester) async {
    var safe = false;
    final platform = _UpdatePlatform();
    final service = create(platform, canPrompt: () => safe);
    addTearDown(service.dispose);
    service.start();
    await tester.pump();
    await tester.pump(const Duration(seconds: 15));
    expect(platform.count('startFlexible'), 0);
    expect((await SharedPreferences.getInstance()).containsKey(promptedAtKey),
        isFalse);
    safe = true;
    await tester.pump(const Duration(seconds: 15));
    expect(platform.count('startFlexible'), 1);
    service.dispose();
  });

  for (final scenario in [
    (
      name: 'same version before one day',
      version: 9,
      elapsed: const Duration(hours: 23),
      expected: 0
    ),
    (
      name: 'same version after one day',
      version: 9,
      elapsed: const Duration(days: 1),
      expected: 1
    ),
    (
      name: 'newer version during cooldown',
      version: 10,
      elapsed: const Duration(hours: 1),
      expected: 1
    ),
    (
      name: 'clock rollback',
      version: 9,
      elapsed: const Duration(hours: -1),
      expected: 0
    ),
  ]) {
    testWidgets('respects per-version decline gap: ${scenario.name}',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        versionKey: 9,
        promptedAtKey: now.toIso8601String(),
      });
      final platform = _UpdatePlatform()
        ..state = _nativeState(version: scenario.version);
      final service = create(platform, clock: () => now.add(scenario.elapsed));
      addTearDown(service.dispose);
      service.start();
      await tester.pump();
      await tester.pump(const Duration(seconds: 15));
      expect(platform.count('startFlexible'), scenario.expected);
      service.dispose();
    });
  }

  testWidgets(
      'download events notify once and ignore stale snapshots without auto install',
      (tester) async {
    var notices = 0;
    final platform = _UpdatePlatform();
    final service = create(platform, onDownloaded: () => notices++);
    addTearDown(service.dispose);
    service.start();
    await tester.pump();
    await fromNative('onState', _nativeState(status: 11, revision: 3));
    await fromNative('onState', _nativeState(status: 11, revision: 3));
    await fromNative('onState', _nativeState(status: 2, revision: 2));
    expect(service.state.downloaded, isTrue);
    expect(service.blocksReview, isTrue);
    expect(notices, 1);
    expect(platform.count('complete'), 0);
    await tester.pump(const Duration(seconds: 15));
    expect(platform.count('startFlexible'), 0);
    service.dispose();
  });

  testWidgets(
      'resume recovers downloaded update and only foreground user action completes it',
      (tester) async {
    var notices = 0;
    final platform = _UpdatePlatform();
    final service = create(platform, onDownloaded: () => notices++);
    addTearDown(service.dispose);
    service.start();
    await tester.pump();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    platform.state = _nativeState(status: 11, revision: 2);
    await fromNative('onState', platform.state);
    expect(notices, 0);
    expect(await service.completeUpdate(), isFalse);
    expect(platform.count('complete'), 0);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(notices, 1);
    expect(platform.count('complete'), 0);
    expect(await service.completeUpdate(), isTrue);
    expect(platform.count('complete'), 1);
    service.dispose();
  });

  testWidgets(
      'confirmed no-launch restores cooldown but does not loop in the session',
      (tester) async {
    final platform = _UpdatePlatform()..startResult = {'launched': false};
    final service = create(platform);
    addTearDown(service.dispose);
    service.start();
    await tester.pump();
    await tester.pump(const Duration(seconds: 15));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey(promptedAtKey), isFalse);
    expect(prefs.containsKey(versionKey), isFalse);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(seconds: 15));
    expect(platform.count('startFlexible'), 1);
    service.dispose();
    final restarted = create(platform);
    addTearDown(restarted.dispose);
    restarted.start();
    await tester.pump();
    await tester.pump(const Duration(seconds: 15));
    expect(platform.count('startFlexible'), 2);
    restarted.dispose();
  });

  testWidgets(
      'pending consent blocks reviews and revalidates owner, screen and disposal',
      (tester) async {
    var safe = true;
    final platform = _UpdatePlatform()..pendingStart = Completer<Object?>();
    final service = create(platform, canPrompt: () => safe);
    addTearDown(service.dispose);
    service.start();
    await tester.pump();
    await tester.pump(const Duration(seconds: 15));
    expect(service.blocksReview, isTrue);
    final ownerId = platform.startArgs?['ownerId'];
    expect(await fromNative('canShowUpdate', {'ownerId': ownerId}), isTrue);
    expect(
        await fromNative('canShowUpdate', {'ownerId': 'old-owner'}), isFalse);
    safe = false;
    expect(await fromNative('canShowUpdate', {'ownerId': ownerId}), isFalse);
    safe = true;
    service.dispose();
    expect(await fromNative('canShowUpdate', {'ownerId': ownerId}), isFalse);
    platform.pendingStart!.complete({'launched': false});
    await tester.pump();
  });

  testWidgets('actual fresh Play version is remembered after consent',
      (tester) async {
    final platform = _UpdatePlatform()
      ..startResult = {'launched': true, 'accepted': true, 'versionCode': 10};
    final service = create(platform);
    addTearDown(service.dispose);
    service.start();
    await tester.pump();
    await tester.pump(const Duration(seconds: 15));
    expect((await SharedPreferences.getInstance()).getInt(versionKey), 10);
    expect(platform.count('complete'), 0);
    service.dispose();
  });

  testWidgets(
      'failed completion stays retryable and duplicate completion is blocked',
      (tester) async {
    var notices = 0;
    final platform = _UpdatePlatform()
      ..state = _nativeState(status: 11)
      ..pendingComplete = Completer<Object?>();
    final service = create(platform, onDownloaded: () => notices++);
    addTearDown(service.dispose);
    service.start();
    await tester.pump();
    final first = service.completeUpdate();
    expect(await service.completeUpdate(), isFalse);
    expect(platform.count('complete'), 1);
    platform.pendingComplete!.complete(false);
    expect(await first, isFalse);
    expect(notices, 2);
    service.dispose();
  });

  testWidgets('late state after disposal cannot show update UI',
      (tester) async {
    var notices = 0;
    final platform = _UpdatePlatform()..pendingState = Completer<Object?>();
    final service = create(platform, onDownloaded: () => notices++);
    service.start();
    await tester.pump();
    service.dispose();
    platform.pendingState!.complete(_nativeState(status: 11));
    await tester.pump();
    await tester.pump(const Duration(minutes: 1));
    expect(notices, 0);
    expect(platform.count('startFlexible'), 0);
  });

  testWidgets(
      'Play Store errors are quiet and never block startup or trigger install',
      (tester) async {
    final platform = _UpdatePlatform()..fail = true;
    final service = create(platform);
    addTearDown(service.dispose);
    service.start();
    await tester.pump();
    await tester.pump(const Duration(seconds: 15));
    expect(tester.takeException(), isNull);
    expect(platform.count('startFlexible'), 0);
    expect(await service.completeUpdate(), isFalse);
    service.dispose();
  });

  testWidgets('web and other unsupported platforms do not call Google Play',
      (tester) async {
    final platform = _UpdatePlatform();
    final service = create(platform, supported: false);
    service.start();
    await tester.pump(const Duration(minutes: 1));
    expect(platform.calls, isEmpty);
    expect(await service.completeUpdate(), isFalse);
    service.dispose();
  });
}
