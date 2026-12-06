import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Analytics extends ReaderAnalyticsAdapter {
  final calls = <String>[];
  final events = <({String name, Map<String, Object> parameters})>[];
  bool failEvent = false;
  bool failEnable = false;
  bool failDisable = false;
  Completer<void>? gate;
  @override
  Future<void> initialize() async { calls.add('initialize'); }
  @override
  Future<void> setCollectionEnabled(bool enabled) async {
    calls.add('collection:$enabled');
    if (enabled && failEnable) throw StateError('SDK unavailable');
    if (!enabled && failDisable) throw StateError('SDK unavailable');
  }
  @override
  Future<void> setConsent({required bool analyticsStorage, required bool adStorage,
      required bool adUserData, required bool adPersonalization}) async {
    calls.add('consent:$analyticsStorage:$adStorage:$adUserData:$adPersonalization');
    await gate?.future;
  }
  @override
  Future<void> resetData() async { calls.add('reset'); }
  @override
  Future<void> logEvent(String name, Map<String, Object> parameters) async {
    if (failEvent) throw StateError('measurement unavailable');
    events.add((name: name, parameters: Map.of(parameters)));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Analytics adapter;
  late ReaderAnalyticsService service;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    adapter = _Analytics();
    service = ReaderAnalyticsService.forTesting(adapter: adapter,
        loadPreferences: SharedPreferences.getInstance);
  });
  tearDown(() => service.dispose());
  test('fresh install stays off and denies all storage', () async {
    await service.initialize();
    expect(service.enabled, isFalse);
    expect(adapter.calls, ['initialize', 'collection:false',
      'consent:false:false:false:false', 'reset']);
  });
  test('opt in persists while all advertising consent remains denied', () async {
    await service.initialize();
    adapter.calls.clear();
    expect(await service.setEnabled(true), isTrue);
    expect(service.enabled, isTrue);
    expect((await SharedPreferences.getInstance()).getBool(ReaderAnalyticsService.consentKey), isTrue);
    expect(adapter.calls, ['collection:false', 'consent:true:false:false:false', 'collection:true']);
  });
  test('withdrawal stops collection and resets the local identity', () async {
    await service.setEnabled(true);
    adapter.calls.clear();
    await service.setEnabled(false);
    expect(service.enabled, isFalse);
    expect(adapter.calls, ['collection:false', 'consent:false:false:false:false', 'reset']);
    expect((await SharedPreferences.getInstance()).getBool(ReaderAnalyticsService.consentKey), isFalse);
  });
  test('saved explicit consent is restored', () async {
    SharedPreferences.setMockInitialValues({ReaderAnalyticsService.consentKey: true});
    await service.initialize();
    expect(service.enabled, isTrue);
    expect(adapter.calls, contains('consent:true:false:false:false'));
  });
  test('web and non Android never touch SDK or preferences', () async {
    final other = ReaderAnalyticsService.forTesting(adapter: adapter,
      supported: false, loadPreferences: () => throw StateError('must not run'));
    await other.initialize();
    expect(await other.setEnabled(true), isFalse);
    expect(adapter.calls, isEmpty);
    other.dispose();
  });
  test('SDK failure fails closed and can be retried', () async {
    adapter.failEnable = true;
    expect(await service.setEnabled(true), isFalse);
    expect(service.enabled, isFalse);
    expect(service.failed, isTrue);
    expect(adapter.calls.last, 'collection:false');
    adapter.failEnable = false;
    expect(await service.setEnabled(true), isTrue);
    expect(service.failed, isFalse);
  });
  test('withdrawal during pending opt in never enables collection', () async {
    await service.initialize();
    adapter.calls.clear();
    adapter.gate = Completer<void>();
    final enable = service.setEnabled(true);
    await Future<void>.delayed(Duration.zero);
    final disable = service.setEnabled(false);
    adapter.gate!.complete();
    await Future.wait([enable, disable]);
    expect(adapter.calls, isNot(contains('collection:true')));
    expect(service.enabled, isFalse);
    expect(adapter.calls.last, 'reset');
  });
  test('failed withdrawal keeps retry available and clears saved consent', () async {
    await service.setEnabled(true);
    adapter.failDisable = true;
    expect(await service.setEnabled(false), isFalse);
    expect(service.failed, isTrue);
    expect(service.enabled, isTrue);
    expect((await SharedPreferences.getInstance()).getBool(ReaderAnalyticsService.consentKey), isFalse);
    adapter.failDisable = false;
    expect(await service.setEnabled(false), isTrue);
    expect(service.enabled, isFalse);
  });
  test('storage failure does not interrupt reading or enable collection', () async {
    final broken = ReaderAnalyticsService.forTesting(adapter: adapter,
      loadPreferences: () async => throw StateError('storage unavailable'));
    await broken.initialize();
    expect(await broken.setEnabled(true), isFalse);
    expect(broken.enabled, isFalse);
    expect(adapter.calls, isNot(contains('collection:true')));
    broken.dispose();
  });
  test('older general-session opt-in does not grant expanded tracking', () async {
    SharedPreferences.setMockInitialValues({'reader_optional_analytics_consent_v1': true});
    await service.initialize();
    expect(service.enabled, isFalse);
    expect(service.hasChoice, isFalse);
    expect(adapter.events, isEmpty);
  });

  test('actions remain callable and nullable controls remain disabled before consent', () async {
    await service.initialize();
    var calls = 0;
    expect(service.action<void>('invalid', null), isNull);
    expect(service.change<int, void>('invalid', null), isNull);
    service.action<int>(ReaderAnalyticsService.actionIds.first, () => ++calls)!();
    expect(calls, 1);
    expect(adapter.events, isEmpty);
  });

  test('fixed actions carry no input values and return the original result', () async {
    await service.setEnabled(true);
    String? received;
    final callback = service.change<String, int>(
        ReaderAnalyticsService.actionIds.first, (text) { received = text; return 7; })!;
    expect(callback('private search / ayah / email@example.com'), 7);
    await Future<void>.delayed(Duration.zero);
    expect(received, contains('private search'));
    expect(adapter.events.map((e) => e.parameters['result']), ['tap', 'returned']);
    expect(adapter.events.toString(), isNot(contains('private search')));
    expect(adapter.events.toString(), isNot(contains('email@example.com')));
  });

  test('unknown identifiers and free text preferences cannot be sent', () async {
    await service.setEnabled(true);
    service.actionEvent('email@example.com');
    service.preference('language', 'en / private');
    service.preference('profile', 'private');
    service.technicalResult('private error', 'failed');
    expect(adapter.events, isEmpty);
    service.preference('language', 'ur');
    service.preference('edition', '16_lines');
    expect(adapter.events.map((e) => e.name), ['preference_changed', 'preference_changed']);
  });

  test('rapid controls are bounded without swallowing any callbacks', () async {
    await service.setEnabled(true);
    var calls = 0;
    final callback = service.change<double, void>(
        ReaderAnalyticsService.actionIds.first, (_) { calls++; })!;
    for (var i = 0; i < 100; i++) { callback(i.toDouble()); }
    expect(calls, 100);
    expect(adapter.events.length, 2);
  });

  test('async results preserve value and do not cross consent generations', () async {
    await service.setEnabled(true);
    final pending = Completer<int>();
    final future = service.action<Future<int>>(
        ReaderAnalyticsService.actionIds.first, () => pending.future)!();
    expect(identical(future, pending.future), isTrue);
    final disabling = service.setEnabled(false);
    service.actionEvent(ReaderAnalyticsService.actionIds.last);
    await disabling;
    await service.setEnabled(true);
    pending.complete(9);
    expect(await future, 9);
    await Future<void>.delayed(Duration.zero);
    expect(adapter.events.where((e) => e.name == 'ui_action').length, 1);
  });

  test('event transport failures never interrupt actions', () async {
    await service.setEnabled(true);
    adapter.failEvent = true;
    expect(service.action<int>(ReaderAnalyticsService.actionIds.first, () => 5)!(), 5);
    await Future<void>.delayed(Duration.zero);
    expect(service.enabled, isTrue);
    expect(service.failed, isFalse);
  });

  test('callback errors are preserved without sending exception contents', () async {
    await service.setEnabled(true);
    expect(() => service.action<void>(ReaderAnalyticsService.actionIds.first,
        () { throw StateError('private account error'); })!(), throwsStateError);
    final future = service.action<Future<void>>(ReaderAnalyticsService.actionIds.last,
        () => Future<void>.error(StateError('private recording path')))!();
    await expectLater(future, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    expect(adapter.events.where((e) => e.parameters['result'] == 'threw').length, 2);
    expect(adapter.events.toString(), isNot(contains('private')));
  });

  test('foreground reading time excludes background and pre-consent time', () async {
    var now = DateTime(2026, 11, 30);
    final measured = ReaderAnalyticsService.forTesting(adapter: adapter,
      loadPreferences: SharedPreferences.getInstance, now: () => now);
    final route = PageRouteBuilder<void>(pageBuilder: (_, __, ___) => const SizedBox());
    // showRoute uses metadata; registerScreen need not rely on a mounted navigator.
    measured.registerScreen(route, 'quran_reader');
    measured.showRoute(route);
    now = now.add(const Duration(minutes: 3));
    await measured.setEnabled(true);
    now = now.add(const Duration(seconds: 40));
    measured.didChangeAppLifecycleState(AppLifecycleState.paused);
    now = now.add(const Duration(minutes: 5));
    measured.didChangeAppLifecycleState(AppLifecycleState.resumed);
    now = now.add(const Duration(seconds: 20));
    measured.showRoute(null);
    final durations = adapter.events.where((e) => e.name == 'reading_session')
        .map((e) => e.parameters['duration_seconds']);
    expect(durations, [40, 20]);
    measured.dispose();
  });

  test('withdrawal immediately blocks events even if SDK disable fails', () async {
    await service.setEnabled(true);
    adapter.failDisable = true;
    final disabling = service.setEnabled(false);
    service.actionEvent(ReaderAnalyticsService.actionIds.first);
    expect(await disabling, isFalse);
    service.actionEvent(ReaderAnalyticsService.actionIds.first);
    expect(adapter.events, isEmpty);
  });

  test('tab IDs and indices are bounded and never include reader page values', () async {
    await service.setEnabled(true);
    service.tabEvent('reader_companion_screen', 2);
    service.tabEvent('private profile', 2);
    service.tabEvent('reader_companion_screen', 438);
    service.tabEvent('reader_companion_screen', -1);
    expect(adapter.events.length, 1);
    expect(adapter.events.single.parameters, {'feature': 'reader_companion_screen', 'tab_index': 2});
  });

}
