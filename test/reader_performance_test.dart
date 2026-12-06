import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_flutter_app/app/app_theme.dart';
import 'package:my_flutter_app/app/quran_app.dart';
import 'package:my_flutter_app/app/reader_localization.dart';
import 'package:my_flutter_app/core/storage/reader_preferences.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_admin_config_service.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_admin_config.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_scan_magnifier.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_zoom_viewport.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('Android limits decoded image caching without raising a smaller budget', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final cache = PaintingBinding.instance.imageCache;
    final originalBytes = cache.maximumSizeBytes;
    final originalCount = cache.maximumSize;
    addTearDown(() {
      cache.maximumSizeBytes = originalBytes;
      cache.maximumSize = originalCount;
    });
    for (final budget in [100, 24]) {
      cache.maximumSizeBytes = budget * 1024 * 1024;
      cache.maximumSize = budget == 100 ? 1000 : 12;
      await tester.pumpWidget(const QuranApp());
      expect(cache.maximumSizeBytes, (budget == 100 ? 48 : 24) * 1024 * 1024);
      expect(cache.maximumSize, budget == 100 ? 48 : 12);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  test('repeated themes reuse immutable variants without mixing languages or accessibility', () async {
    await ReaderLocalization.instance.setLanguage(ReaderLanguage.english);
    final first = AppTheme.light();
    final watch = Stopwatch()..start();
    final variants = HashSet<ThemeData>.identity();
    for (var i = 0; i < 200; i++) { variants.add(AppTheme.light()); }
    watch.stop();
    debugPrint('PERFORMANCE theme200Ms=${watch.elapsedMicroseconds / 1000} variants=${variants.length}');
    expect(AppTheme.light(), same(first));
    expect(AppTheme.dark(), isNot(same(first)));
    expect(AppTheme.light(highContrast: true), isNot(same(first)));
    expect(AppTheme.light(largerText: true), isNot(same(first)));
    await ReaderLocalization.instance.setLanguage(ReaderLanguage.urdu);
    final urdu = AppTheme.light();
    expect(urdu, isNot(same(first))); expect(AppTheme.light(), same(urdu));
    await ReaderLocalization.instance.setLanguage(ReaderLanguage.arabic);
    expect(AppTheme.light(), isNot(same(urdu)));
    await ReaderLocalization.instance.setLanguage(ReaderLanguage.english);
    expect(AppTheme.light(), same(first));
  });

  testWidgets('twenty pan updates do not rebuild the page viewport or reset its lens', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReaderZoomViewport(
      rememberZoomKey: 'performance-pan', onZoomChanged: (_) {},
      child: const SizedBox.expand(child: ColoredBox(color: Colors.white)),
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Zoom in')); await tester.pumpAndSettle();
    final viewer = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
    final viewport = tester.widget<ReaderScanMagnifier>(find.byType(ReaderScanMagnifier));
    final rebuilt = <ReaderScanMagnifier>{viewport};
    for (var i = 0; i < 20; i++) {
      viewer.transformationController!.value = viewer.transformationController!.value.clone()
        ..setTranslationRaw(-10.0 - i, -20.0, 0);
      await tester.pump();
      rebuilt.add(tester.widget<ReaderScanMagnifier>(find.byType(ReaderScanMagnifier)));
    }
    debugPrint('PERFORMANCE pan20ViewportInstances=${rebuilt.length}');
    expect(rebuilt.length, 1);
    await tester.tap(find.byTooltip('Zoom in')); await tester.pumpAndSettle();
    expect(find.text('150%'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('saved Android configuration opens without waiting for a delayed network refresh', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final preferences = ReaderPreferences();
    final payload = jsonEncode({'settings': [{'key':'title','value':'Saved configuration'}]});
    await preferences.saveAdminPublicConfigJson(payload);
    final response = Completer<http.Response>();
    final client = MockClient((_) => response.future);
    final service = QuranAdminConfigService(preferences: preferences, client: client);
    final loading = service.loadConfig();
    try {
      final cached = await loading.timeout(const Duration(milliseconds: 100));
      expect(cached.source, ReaderAdminConfigSource.cached);
      expect(response.isCompleted, isFalse);
    } finally {
      response.complete(http.Response(payload, 200));
      await loading; await Future<void>.delayed(const Duration(milliseconds: 10));
      client.close();
    }
  });

  test('fresh Android startup uses local config while slow server refresh finishes', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final preferences = ReaderPreferences();
    final response = Completer<http.Response>();
    final client = MockClient((_) => response.future);
    final service = QuranAdminConfigService(preferences: preferences, client: client);
    try {
      final config = await service.loadConfig().timeout(const Duration(seconds: 1));
      expect(config.isEmpty, isTrue);
      expect(response.isCompleted, isFalse);
      final payload = jsonEncode({'settings': [{'key': 'title', 'value': 'Fresh config'}]});
      response.complete(http.Response(payload, 200));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(service.currentConfig.source, ReaderAdminConfigSource.live);
      expect(await preferences.loadAdminPublicConfigJson(), payload);
      expect((await service.loadConfig()).source, ReaderAdminConfigSource.cached);
    } finally {
      if (!response.isCompleted) response.complete(http.Response('{}', 200));
      client.close();
    }
  });

  test('fresh startup remains available when all config hosts are offline', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final client = MockClient((_) async => throw http.ClientException('offline'));
    final service = QuranAdminConfigService(preferences: ReaderPreferences(), client: client);
    expect((await service.loadConfig()).isEmpty, isTrue);
    client.close();
  });

  test('explicit configuration refresh still waits for current server data', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final preferences = ReaderPreferences();
    await preferences.saveAdminPublicConfigJson('{}');
    final response = Completer<http.Response>();
    final client = MockClient((_) => response.future);
    final service = QuranAdminConfigService(preferences: preferences, client: client);
    var complete = false;
    final loading = service.loadConfig(forceRefresh: true).then((value) { complete = true; return value; });
    await Future<void>.delayed(const Duration(milliseconds: 10)); expect(complete, isFalse);
    response.complete(http.Response('{}', 200));
    expect((await loading).source, ReaderAdminConfigSource.live); client.close();
  });
}
