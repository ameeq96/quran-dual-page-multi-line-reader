import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_page_insights_data_source.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/quran_text_data_source.dart';
import 'package:my_flutter_app/features/quran_reader/domain/models/reader_admin_config.dart';

ReaderAdminConfig _config(String key) => ReaderAdminConfig(
  source: ReaderAdminConfigSource.live,
  publicBaseUrl: 'https://example.com',
  assetsBaseUrl: '',
  assetPacks: const {},
  contentDatasets: {
    key: ReaderRemoteContentDataset(
      key: key, version: 'test', url: 'https://example.com/$key.json'),
  },
  editions: const {},
  settings: const {},
  featureFlags: const {},
  announcements: const [],
  serverTimeIso: '',
);

Map<String, dynamic> _textPayload(int page) => {
  'pages': [{'pageNumber': page, 'lines': []}],
};

Map<String, dynamic> _insightsPayload(int page) => {
  'pages': [{
    'pageNumber': page, 'chapterIds': [], 'juzNumbers': [],
    'hizbNumbers': [], 'rubElHizbNumbers': [], 'rukuNumbers': [],
    'manzilNumbers': [], 'sajdahVerseKeys': [],
    'translationEn': 'legacy en', 'translationUr': 'legacy ur', 'verses': [],
  }],
  'chapters': [],
};

Future<int> _loadText(http.Client client, ReaderAdminConfig config) async {
  final source = QuranTextDataSource(client: client);
  await source.initialize(adminConfig: config);
  return source.pages.single.pageNumber;
}

Future<int> _loadInsights(http.Client client, ReaderAdminConfig config) async {
  final source = QuranPageInsightsDataSource(client: client);
  await source.initialize(adminConfig: config);
  expect(source.pages.single.translationEn, isEmpty);
  expect(source.pages.single.translationUr, isEmpty);
  return source.pages.single.pageNumber;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final dataset in [
    (key: 'text_pages', asset: 'assets/quran_pages/quran_text_by_page.json',
      payload: _textPayload, load: _loadText,
      error: 'Unable to load text pages from API or local assets.'),
    (key: 'page_insights', asset: 'assets/quran_pages/quran_page_insights.json',
      payload: _insightsPayload, load: _loadInsights,
      error: 'Unable to load page insights from API or local assets.'),
  ]) {
    group(dataset.key, () {
      late String localBody;
      late int assetReads;

      setUp(() async {
        localBody = jsonEncode(dataset.payload(7));
        assetReads = 0;
        rootBundle.evict(dataset.asset);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler('flutter/assets', (message) async {
            final key = utf8.decode(message!.buffer.asUint8List(
              message.offsetInBytes, message.lengthInBytes));
            if (key != dataset.asset) return null;
            assetReads++;
            return ByteData.sublistView(Uint8List.fromList(utf8.encode(localBody)));
          });
      });

      tearDown(() async {
        rootBundle.evict(dataset.asset);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler('flutter/assets', null);
      });

      for (final body in ['{broken-json', '[]']) {
        test('invalid remote payload $body uses bundled content', () async {
          final client = MockClient((_) async => http.Response(body, 200));
          addTearDown(client.close);
          expect(await dataset.load(client, _config(dataset.key)), 7);
          expect(assetReads, 1);
        });
      }

      test('invalid remote and bundled payloads report the controlled error', () async {
        localBody = '{broken-local-json';
        final client = MockClient((_) async => http.Response('{broken-json', 200));
        addTearDown(client.close);
        await expectLater(dataset.load(client, _config(dataset.key)),
          throwsA(isA<StateError>().having((error) => error.message,
            'message', dataset.error)));
        expect(assetReads, 1);
      });

      test('valid remote content remains preferred', () async {
        final client = MockClient((_) async =>
          http.Response(jsonEncode(dataset.payload(9)), 200));
        addTearDown(client.close);
        expect(await dataset.load(client, _config(dataset.key)), 9);
        expect(assetReads, 0);
      });

      test('HTTP failure still uses bundled content', () async {
        final client = MockClient((_) async => http.Response('', 503));
        addTearDown(client.close);
        expect(await dataset.load(client, _config(dataset.key)), 7);
        expect(assetReads, 1);
      });
    });
  }
}
