import 'dart:async';
import 'dart:html' as html;
import 'dart:js_interop';
import 'dart:typed_data';

@JS('navigator.storage')
external _BrowserStorage? get _browserStorage;

extension type _BrowserStorage(JSObject _) implements JSObject {
  external JSPromise<_BrowserStorageEstimate> estimate();
}

extension type _BrowserStorageEstimate(JSObject _) implements JSObject {
  external JSNumber? get usage;
  external JSNumber? get quota;
}

@JS('globalThis.caches')
external _ReaderCacheStorage? get _readerCacheStorage;

extension type _ReaderCacheStorage(JSObject _) implements JSObject {
  external JSPromise<_ReaderCacheResponse?> match(JSString request);
  external JSPromise<JSBoolean> has(JSString name);
  external JSPromise<_ScanCache> open(JSString name);
}
extension type _ScanCache(JSObject _) implements JSObject {
  external JSPromise<JSArray<_ScanRequest>> keys();
}
extension type _ScanRequest(JSObject _) implements JSObject {
  external String get url;
}
extension type _ReaderCacheResponse(JSObject _) implements JSObject {
  external int get status;
  external JSPromise<_ReaderCacheBlob> blob();
}
extension type _ReaderCacheBlob(JSObject _) implements JSObject {
  external int get size;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

class BrowserFileStore {
  BrowserFileStore._();
  static final BrowserFileStore instance = BrowserFileStore._();
  final Map<String, String> _urls = {};
  final Map<String, int> _sizes = {};
  final Map<String, Map<String, dynamic>> manifests = {};
  dynamic _database;
  Future<void>? _opening;

  Set<String> get keys => _urls.keys.toSet();
  String? urlFor(String key) => _urls[key];

  Future<bool> hasCachedScans(Iterable<String> paths, {String cacheName = 'quran-reader-scans-v1'}) async {
    final storage = _readerCacheStorage;
    if (storage == null || paths.isEmpty || !(await storage.has(cacheName.toJS).toDart).toDart) return false;
    final cache = await storage.open(cacheName.toJS).toDart;
    final urls = (await cache.keys().toDart).toDart.map((request) => request.url).toSet();
    final base = Uri.parse(html.document.baseUri!);
    return paths.every((path) => path.startsWith('assets/') && urls.contains(base.resolve('assets/$path').toString()));
  }

  Stream<void> get scanCacheChecks {
    final root = html.document.documentElement!;
    final events = StreamController<void>();
    final observer = html.MutationObserver((_, __) {
      if (root.dataset['readerOfflineState'] == 'ready') events.add(null);
    });
    observer.observe(root, attributes: true, attributeFilter: ['data-reader-offline-state']);
    final visible = html.document.onVisibilityChange.listen((_) {
      if (html.document.visibilityState == 'visible') events.add(null);
    });
    events.onCancel = () {
      observer.disconnect();
      return visible.cancel();
    };
    return events.stream;
  }

  Future<Map<String, dynamic>> cacheBundledQuranBatch() async {
    final worker = html.window.navigator.serviceWorker?.controller;
    if (worker == null) throw StateError('Open the website online once before preparing offline scans.');
    final channel = html.MessageChannel();
    try {
      final reply = channel.port1.onMessage.first.timeout(const Duration(seconds: 90));
      worker.postMessage({'type': 'CACHE_FULL_QURAN_BATCH'}, [channel.port2]);
      final event = await reply;
      if (event.data is! Map) throw const FormatException('Invalid offline cache response.');
      final value = Map<String, dynamic>.from(event.data as Map);
      final completed = value['completed']; final total = value['total'];
      if (!['ready', 'downloading', 'paused'].contains(value['state']) ||
          completed is! int || total is! int || completed < 0 || total < 1 || total > 50000 || completed > total ||
          (value['state'] == 'ready' && completed != total)) throw const FormatException('Invalid offline cache response.');
      return value;
    } finally { channel.port1.close(); channel.port2.close(); }
  }

  Future<Uint8List?> readCacheOnlyBytes(String source, {int maxBytes = 33554432}) async {
    if (maxBytes < 1) return null;
    if (source.startsWith('blob:')) {
      await initialize();
      final keys = _urls.entries.where((e) => e.value == source).map((e) => e.key).toList();
      if (keys.length != 1 || (_sizes[keys.single] ?? maxBytes + 1) > maxBytes) return null;
      final bytes = await readBytes(keys);
      return bytes.isEmpty || bytes.length > maxBytes ? null : bytes;
    }
    if (!source.startsWith('assets/')) return null;
    final uri = Uri.parse(html.document.baseUri!).resolve('assets/$source');
    final response = await _readerCacheStorage?.match(uri.toString().toJS).toDart;
    if (response == null || response.status != 200) return null;
    final blob = await response.blob().toDart;
    if (blob.size == 0 || blob.size > maxBytes) return null;
    final bytes = Uint8List.view((await blob.arrayBuffer().toDart).toDart);
    return bytes.length > maxBytes ? null : bytes;
  }

  Future<void> initialize() => _opening ??= _open();

  Future<void> _open() async {
    final factory = html.window.indexedDB;
    if (factory == null) {
      throw StateError('This browser does not support offline storage.');
    }
    try {
      final database = await factory.open(
        'quran_reader_offline',
        version: 1,
        onUpgradeNeeded: (event) {
          final database = (event.target as dynamic).result;
          database.createObjectStore('files');
        },
      );
      _database = database;
      final transaction = database.transaction('files', 'readonly');
      await for (final cursor in transaction.objectStore('files').openCursor(autoAdvance: true)) {
        final key = cursor.key as String;
        final value = cursor.value;
        if (value is html.Blob) {
          _urls[key] = html.Url.createObjectUrlFromBlob(value);
          _sizes[key] = value.size;
        } else if (value is Map) {
          manifests[key] = Map<String, dynamic>.from(value);
        }
      }
      await transaction.completed;
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  Future<void> putBytes(String key, Uint8List bytes, String mimeType) async {
    await initialize();
    final blob = html.Blob([bytes], mimeType);
    final transaction = _database!.transaction('files', 'readwrite');
    await transaction.objectStore('files').put(blob, key);
    await transaction.completed;
    final previous = _urls.remove(key);
    if (previous != null) html.Url.revokeObjectUrl(previous);
    _urls[key] = html.Url.createObjectUrlFromBlob(blob);
    _sizes[key] = bytes.length;
  }

  int bytesForPrefix(String prefix) => _sizes.entries
      .where((entry) => entry.key.startsWith(prefix))
      .fold(0, (total, entry) => total + entry.value);

  Future<Uint8List> readBytes(List<String> keys) async {
    await initialize();
    final transaction = _database!.transaction('files', 'readonly');
    final blobs = <html.Blob>[];
    for (final key in keys) {
      final blob = await transaction.objectStore('files').getObject(key);
      if (blob is! html.Blob) throw StateError('Offline download chunk is missing.');
      blobs.add(blob);
    }
    await transaction.completed;
    final reader = html.FileReader()..readAsArrayBuffer(html.Blob(blobs));
    await reader.onLoadEnd.first;
    if (reader.error != null) throw StateError('Unable to read offline download.');
    return reader.result as Uint8List;
  }

  Future<Map<String, int>> storageEstimate() async {
    try {
      final storage = _browserStorage;
      if (storage == null) return const {};
      final value = await storage.estimate().toDart;
      final usage = value.usage?.toDartInt;
      final quota = value.quota?.toDartInt;
      return {if (usage != null) 'usage': usage, if (quota != null) 'quota': quota};
    } catch (_) {
      return const {};
    }
  }

  Future<void> putManifest(String key, Map<String, dynamic> value) async {
    await initialize();
    final transaction = _database!.transaction('files', 'readwrite');
    await transaction.objectStore('files').put(value, key);
    await transaction.completed;
    manifests[key] = Map<String, dynamic>.from(value);
  }

  Future<void> removePrefix(String prefix) async {
    await initialize();
    final matching = {..._urls.keys, ...manifests.keys}
        .where((key) => key.startsWith(prefix)).toList();
    if (matching.isEmpty) return;
    final transaction = _database!.transaction('files', 'readwrite');
    final store = transaction.objectStore('files');
    await Future.wait(matching.map(store.delete));
    await transaction.completed;
    for (final key in matching) {
      final url = _urls.remove(key);
      if (url != null) html.Url.revokeObjectUrl(url);
      manifests.remove(key);
      _sizes.remove(key);
    }
  }
}
