import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_flutter_app/core/services/reader_review_service.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const lastAttemptKey = 'reader.review.lastAttemptAt';
  final now = DateTime.utc(2026, 11, 22, 12);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('Android requests the real review channel after 45 seconds once',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel =
        MethodChannel('com.opplexify.quranpakdualpagereader/review');
    var requests = 0;
    String? requestedMethod;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      requestedMethod = call.method;
      requests++;
      return true;
    });
    final service = ReaderReviewService(canPrompt: () => true);
    addTearDown(() {
      service.dispose();
      debugDefaultTargetPlatformOverride = null;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });
    final initialPreferences = await SharedPreferences.getInstance();
    expect(initialPreferences.containsKey(lastAttemptKey), isFalse);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(binding.lifecycleState, AppLifecycleState.resumed);
    expect(defaultTargetPlatform, TargetPlatform.android);
    service.start();
    service.start();
    await tester.pump(const Duration(seconds: 44));
    expect(requests, 0);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(initialPreferences.getString(lastAttemptKey), isNotNull,
        reason: 'The eligible Android request must reserve its cooldown.');
    expect(requests, 1);
    expect(requestedMethod, 'requestReview');
    await tester.pump(const Duration(minutes: 3));
    expect(requests, 1);
    service.dispose();
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
      'background time does not count and resume waits a fresh 45 seconds',
      (tester) async {
    var requests = 0;
    final service = ReaderReviewService.forTesting(
      canPrompt: () => true,
      requestReview: () async {
        requests++;
        return true;
      },
      now: () => now,
    );
    addTearDown(service.dispose);
    service.start();
    await tester.pump(const Duration(seconds: 20));
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 2));
    expect(requests, 0);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 44));
    expect(requests, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(requests, 1);
    service.dispose();
  });

  testWidgets('audio or another screen defers the request until it is safe',
      (tester) async {
    var safeToPrompt = false;
    var requests = 0;
    final service = ReaderReviewService.forTesting(
      canPrompt: () => safeToPrompt,
      requestReview: () async {
        requests++;
        return true;
      },
      now: () => now,
    );
    addTearDown(service.dispose);
    service.start();
    await tester.pump(const Duration(seconds: 45));
    await tester.pump(const Duration(seconds: 15));
    expect(requests, 0);
    safeToPrompt = true;
    await tester.pump(const Duration(seconds: 15));
    expect(requests, 1);
    service.dispose();
  });

  testWidgets('90-day cooldown survives restart and expires at its boundary',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {lastAttemptKey: now.toIso8601String()});
    var requests = 0;
    var currentTime =
        now.add(const Duration(days: 90)).subtract(const Duration(seconds: 1));
    ReaderReviewService createService() => ReaderReviewService.forTesting(
          canPrompt: () => true,
          requestReview: () async {
            requests++;
            return true;
          },
          now: () => currentTime,
        );
    final beforeExpiry = createService();
    addTearDown(beforeExpiry.dispose);
    beforeExpiry.start();
    await tester.pump(const Duration(seconds: 45));
    expect(requests, 0);
    beforeExpiry.dispose();
    currentTime = now.add(const Duration(days: 90));
    final afterExpiry = createService();
    addTearDown(afterExpiry.dispose);
    afterExpiry.start();
    await tester.pump(const Duration(seconds: 45));
    expect(requests, 1);
    expect((await SharedPreferences.getInstance()).getString(lastAttemptKey),
        currentTime.toIso8601String());
    afterExpiry.dispose();
  });

  testWidgets('clock rollback does not bypass the cooldown', (tester) async {
    SharedPreferences.setMockInitialValues({
      lastAttemptKey: now.add(const Duration(days: 1)).toIso8601String(),
    });
    var requests = 0;
    final service = ReaderReviewService.forTesting(
      canPrompt: () => true,
      requestReview: () async {
        requests++;
        return true;
      },
      now: () => now,
    );
    addTearDown(service.dispose);
    service.start();
    await tester.pump(const Duration(seconds: 45));
    expect(requests, 0);
    service.dispose();
  });

  testWidgets('profiles cannot launch duplicate concurrent review flows',
      (tester) async {
    final pendingReview = Completer<bool>();
    var requests = 0;
    ReaderReviewService createService() => ReaderReviewService.forTesting(
          canPrompt: () => true,
          requestReview: () {
            requests++;
            return pendingReview.future;
          },
          now: () => now,
        );
    final firstProfile = createService();
    final secondProfile = createService();
    addTearDown(firstProfile.dispose);
    addTearDown(secondProfile.dispose);
    firstProfile.start();
    secondProfile.start();
    await tester.pump(const Duration(seconds: 45));
    expect(requests, 1);
    pendingReview.complete(true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 15));
    expect(requests, 1);
    firstProfile.dispose();
    secondProfile.dispose();
  });

  testWidgets(
      'an unavailable flow is not retried in the session or treated as shown',
      (tester) async {
    var requests = 0;
    var available = false;
    ReaderReviewService createService() => ReaderReviewService.forTesting(
          canPrompt: () => true,
          requestReview: () async {
            requests++;
            return available;
          },
          now: () => now,
        );
    final first = createService();
    addTearDown(first.dispose);
    first.start();
    await tester.pump(const Duration(seconds: 45));
    expect(requests, 1);
    expect((await SharedPreferences.getInstance()).containsKey(lastAttemptKey),
        isFalse);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(minutes: 1));
    expect(requests, 1);
    first.dispose();
    available = true;
    final restarted = createService();
    addTearDown(restarted.dispose);
    restarted.start();
    await tester.pump(const Duration(seconds: 45));
    expect(requests, 2);
    restarted.dispose();
  });

  testWidgets(
      'backgrounding during preferences loading cancels without consuming cooldown',
      (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final pendingPreferences = Completer<SharedPreferences>();
    var requests = 0;
    final service = ReaderReviewService.forTesting(
      canPrompt: () => true,
      requestReview: () async {
        requests++;
        return true;
      },
      loadPreferences: () => pendingPreferences.future,
      now: () => now,
    );
    addTearDown(service.dispose);
    service.start();
    await tester.pump(const Duration(seconds: 45));
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    pendingPreferences.complete(prefs);
    await tester.pump();
    expect(requests, 0);
    expect(prefs.containsKey(lastAttemptKey), isFalse);
    service.dispose();
  });

  testWidgets('disposal cancels delayed and asynchronously pending requests',
      (tester) async {
    var requests = 0;
    final pendingPreferences = Completer<SharedPreferences>();
    final service = ReaderReviewService.forTesting(
      canPrompt: () => true,
      requestReview: () async {
        requests++;
        return true;
      },
      loadPreferences: () => pendingPreferences.future,
      now: () => now,
    );
    service.start();
    await tester.pump(const Duration(seconds: 45));
    service.dispose();
    pendingPreferences.complete(await SharedPreferences.getInstance());
    await tester.pump();
    expect(requests, 0);
    final disposedBeforeDelay = ReaderReviewService.forTesting(
      canPrompt: () => true,
      requestReview: () async {
        requests++;
        return true;
      },
    );
    disposedBeforeDelay.start();
    disposedBeforeDelay.dispose();
    await tester.pump(const Duration(minutes: 1));
    expect(requests, 0);
  });

  testWidgets(
      'unsupported platforms never load preferences or request a review',
      (tester) async {
    var requests = 0;
    var preferenceLoads = 0;
    final service = ReaderReviewService.forTesting(
      canPrompt: () => true,
      supported: false,
      requestReview: () async {
        requests++;
        return true;
      },
      loadPreferences: () {
        preferenceLoads++;
        return SharedPreferences.getInstance();
      },
    );
    service.start();
    await tester.pump(const Duration(minutes: 1));
    expect(requests, 0);
    expect(preferenceLoads, 0);
    service.dispose();
  });

  testWidgets('native launch rechecks the active screen and disposed owner',
      (tester) async {
    const channel =
        MethodChannel('com.opplexify.quranpakdualpagereader/review');
    const codec = StandardMethodCodec();
    final pendingReview = Completer<bool>();
    var safeToPrompt = true;
    final service = ReaderReviewService.forTesting(
      canPrompt: () => safeToPrompt,
      requestReview: () => pendingReview.future,
      now: () => now,
    );
    addTearDown(service.dispose);
    Future<bool> nativeEligibilityCheck() async {
      final reply = Completer<ByteData?>();
      binding.channelBuffers.push(
        channel.name,
        codec.encodeMethodCall(const MethodCall('canShowReview')),
        reply.complete,
      );
      return codec.decodeEnvelope((await reply.future)!) == true;
    }

    service.start();
    await tester.pump(const Duration(seconds: 45));
    expect(await nativeEligibilityCheck(), isTrue);
    safeToPrompt = false;
    expect(await nativeEligibilityCheck(), isFalse);
    safeToPrompt = true;
    service.dispose();
    expect(await nativeEligibilityCheck(), isFalse);
    pendingReview.complete(false);
    await tester.pump();
    expect((await SharedPreferences.getInstance()).containsKey(lastAttemptKey),
        isFalse);
  });

  testWidgets(
      'an uncertain native error stays quiet and cannot duplicate a request',
      (tester) async {
    var requests = 0;
    final service = ReaderReviewService.forTesting(
      canPrompt: () => true,
      requestReview: () async {
        requests++;
        throw PlatformException(code: 'disconnected');
      },
      now: () => now,
    );
    addTearDown(service.dispose);
    service.start();
    await tester.pump(const Duration(seconds: 45));
    await tester.pump(const Duration(minutes: 3));
    expect(requests, 1);
    expect(tester.takeException(), isNull);
    expect((await SharedPreferences.getInstance()).getString(lastAttemptKey),
        now.toIso8601String());
    service.dispose();
  });
}
