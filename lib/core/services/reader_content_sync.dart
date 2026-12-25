import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'browser_file_store.dart';

typedef _Resources = Map<String, Map<String, String>>;

// This schema has no destination for Arabic text, word data or page images.
class ReaderContentSync {
  static final instance = ReaderContentSync._();
  ReaderContentSync._();

  final _versions = <String, String>{};
  final _checked = <String, DateTime>{};
  final _data = <String, _Resources>{};
  final _translations = _SyncNotifier();
  Listenable get translationsChanged => _translations;
  final _pending = <String, Future<void>>{};
  Timer? _timer;
  int _users = 0;

  String? get translationVersion => _versions['translations'];
  String? get audioVersion => _versions['audio'];
  String? translation(int id, String key) => _data['translations']?['$id']?[key];
  String? recording(int reciter, int chapter) => _data['audio']?['$reciter']?['$chapter'];
  bool unavailable(int reciter, int chapter) {
    final entries = _data['audio']?['$reciter'];
    return entries != null && !entries.containsKey('$chapter');
  }

  void start() {
    if (++_users != 1) return;
    _timer = Timer.periodic(const Duration(hours: 1), (_) => _refresh());
    _refresh();
  }

  void stop() {
    if (_users > 0 && --_users == 0) {
      _timer?.cancel();
      _timer = null;
    }
  }

  void _refresh() {
    for (final kind in ['audio']) {
      _pending.putIfAbsent(kind, () => _load(kind).whenComplete(() { _pending.remove(kind); }));
    }
  }

  Future<void> _load(String kind) async {
    if (!_data.containsKey(kind)) {
      try {
        final bytes = kIsWeb
            ? await BrowserFileStore.instance.readBytes(['qf-sync-v1:$kind'])
            : await (await _file(kind)).readAsBytes();
        final cached = await compute(_decode, (kind, bytes));
        _apply(kind, cached);
      } catch (_) {
        // Missing or invalid cache: request a complete refresh.
      }
    }
    final last = _checked[kind];
    if (last != null && !last.isAfter(DateTime.now()) &&
        DateTime.now().difference(last) < const Duration(hours: 24)) return;
    final client = http.Client();
    try {
      final response = await client.post(
        Uri.https('quran.opplexify.com', '/public/reader/content-sync'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'readerSchema': 1, 'kind': kind, 'version': _versions[kind]}),
      ).timeout(const Duration(seconds: 35));
      if (response.statusCode == 204 && _data.containsKey(kind)) {
        _checked[kind] = DateTime.now();
        return;
      }
      if (response.statusCode != 200) return;
      final bytes = response.bodyBytes;
      final next = await compute(_decode, (kind, bytes));
      if (kIsWeb) {
        await BrowserFileStore.instance.putBytes('qf-sync-v1:$kind', bytes, 'application/json');
      } else {
        final file = await _file(kind);
        final temp = File('${file.path}.pending');
        await temp.writeAsBytes(bytes, flush: true);
        await temp.rename(file.path);
      }
      _apply(kind, next);
      _checked[kind] = DateTime.now();
    } catch (_) {
      // Keep the last validated data offline and retry on the next check.
    } finally {
      client.close();
    }
  }

  Future<File> _file(String kind) async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/qf-sync-v1-$kind.json');
  }

  void _apply(String kind, (String, _Resources) next) {
    _versions[kind] = next.$1;
    _data[kind] = next.$2;
    if (kind == 'translations') _translations.emit();
  }

  static (String, _Resources) _decode((String, Uint8List) input) {
    final (kind, bytes) = input;
    if (bytes.length > 24 * 1024 * 1024) throw const FormatException();
    final payload = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final data = payload['data'] as Map<String, dynamic>;
    final version = payload['version'] as String;
    if (payload['readerSchema'] != 1 || payload['kind'] != kind || data.isEmpty ||
        sha256.convert(utf8.encode(jsonEncode(data))).toString() != version) {
      throw const FormatException();
    }
    final values = data.map((id, rows) => MapEntry(id, Map<String,String>.from(rows as Map)));
    if (kind == 'translations') {
      final en = values['84']!;
      final ur = values['97']!;
      const lengths = [7,286,200,176,120,165,206,75,129,109,123,111,43,52,99,128,111,110,98,135,112,78,118,64,77,227,93,88,69,60,34,30,73,54,45,83,182,88,75,85,54,53,89,59,37,35,38,29,18,45,60,49,62,55,78,96,29,22,24,13,14,11,11,18,12,12,30,52,52,44,28,28,20,56,40,31,50,40,46,42,29,19,36,25,22,17,19,26,30,20,15,21,11,8,8,19,5,8,8,11,11,8,3,9,5,4,7,3,6,3,5,4,5,6];
      if (values.length != 2 || en.length != 6236 || ur.length != 6236) throw const FormatException();
      for (var i = 0; i < lengths.length; i++) {
        for (var n = 1; n <= lengths[i]; n++) {
          final key = '${i+1}:$n';
          if ((en[key] ?? '').trim().isEmpty || (ur[key] ?? '').trim().isEmpty) {
            throw const FormatException();
          }
        }
      }
    } else if (kind == 'audio') {
      for (final entry in values.entries) {
        final id = int.parse(entry.key);
        if (id < 1 || id == 999999) throw const FormatException();
        for (final row in entry.value.entries) {
          final chapter = int.parse(row.key);
          final url = Uri.parse(row.value);
          if (chapter < 1 || chapter > 114 || url.scheme != 'https' || url.userInfo.isNotEmpty ||
              !const {'quranicaudio.com','download.quranicaudio.com','audio.qurancdn.com',
                'verses.quran.com','verses.quran.foundation'}.contains(url.host)) {
            throw const FormatException();
          }
        }
      }
    } else {
      throw const FormatException();
    }
    return (version, values);
  }
}

class _SyncNotifier extends ChangeNotifier {
  void emit() => notifyListeners();
}
