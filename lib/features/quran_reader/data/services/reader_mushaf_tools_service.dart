import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/storage/reader_profile_store.dart';
import 'reader_companion_store.dart';

class ReaderMushafToolsService extends ChangeNotifier {
  ReaderMushafToolsService({required this.profileId, SharedPreferences? preferences,
    String Function()? activeProfileId}) : _injected = preferences,
    _active = activeProfileId ?? (() => ReaderProfileStore.instance.activeId) {
    if (!ReaderProfileStore.validId(profileId)) throw ArgumentError('Invalid profile.');
  }
  final String profileId;
  final SharedPreferences? _injected;
  final String Function() _active;
  static final _writes = <String, Future<void>>{};
  Map<String, dynamic> _data = _empty();
  bool _disposed = false;
  String get _key => ReaderProfileStore.keyFor('reader.mushafTools.v1', profileId);
  Future<SharedPreferences> get _prefs async => _injected ?? await SharedPreferences.getInstance();
  static Map<String, dynamic> _empty() => {'version': 1, 'anchors': <dynamic>[],
    'prints': <dynamic>[], 'pairs': <dynamic>[]};
  static bool _edition(Object? v) => v is String && RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$').hasMatch(v);
  static bool _text(Object? v, int length, {bool empty = false}) => v is String &&
    v == v.trim() && (empty || v.isNotEmpty) && v.length <= length;
  static bool _page(Object? v) => v is int && v >= 1 && v <= 10000;
  static bool _digest(Object? v) => v is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(v);
  static bool _ref(Object? v) => v is String && ReaderCompanionStore.validReference(v);
  static void _validate(Object? value) {
    if (value is! Map || value['version'] != 1 || value['anchors'] is! List ||
        value['prints'] is! List || value['pairs'] is! List || value['anchors'].length > 1000 ||
        value['prints'].length > 12 || value['pairs'].length > 200) {
      throw const FormatException('Personal Mushaf data could not be read.');
    }
    final anchors = <String>{}; final anchorPages = <String>{};
    for (final a in value['anchors']) {
      if (a is! Map || !_edition(a['edition']) || !_ref(a['reference']) || !_page(a['page']) ||
          !_page(a['pageCount']) || a['page'] > a['pageCount'] || !_digest(a['sha256']) ||
          !anchors.add('${a['edition']}:${a['reference']}') || !anchorPages.add('${a['edition']}:${a['page']}')) {
        throw const FormatException('Invalid personal page anchor.');
      }
    }
    final printIds = <String>{};
    for (final p in value['prints']) {
      if (p is! Map || p['id'] is! String || !RegExp(r'^[0-9a-f]{24}$').hasMatch(p['id']) ||
          !printIds.add(p['id']) || !_edition(p['edition']) || !_text(p['name'], 60) ||
          !_text(p['publisher'], 100, empty: true) || p['samples'] is! Map ||
          p['samples'].isEmpty || p['samples'].length > 50) {
        throw const FormatException('Invalid printed Mushaf profile.');
      }
      for (final s in (p['samples'] as Map).entries) {
        if (!_page(int.tryParse(s.key.toString())) || !_page(s.value) || s.key != '${int.tryParse(s.key.toString())}') {
          throw const FormatException('Invalid printed page reference.');
        }
      }
    }
    final pairs = <String>{};
    for (final p in value['pairs']) {
      if (p is! Map || !_ref(p['left']) || !_ref(p['right']) || p['left'] == p['right'] ||
          !_text(p['note'], 200, empty: true) || !pairs.add(_pairId(p['left'], p['right']))) {
        throw const FormatException('Invalid personal revision pair.');
      }
    }
  }
  Future<Map<String, dynamic>> _read() async {
    final raw = (await _prefs).getString(_key);
    if (raw == null) return _empty();
    if (raw.length > 600000) throw const FormatException('Personal Mushaf data is too large.');
    final value = jsonDecode(raw); _validate(value); return Map<String, dynamic>.from(value);
  }
  Future<void> load() async {
    await _writes[_key]; final value = await _read();
    if (!_disposed) { _data = value; notifyListeners(); }
  }
  Future<void> _change(void Function(Map<String, dynamic>) action) {
    final operation = (_writes[_key] ?? Future<void>.value()).then((_) async {
      if (_disposed || _active() != profileId) throw StateError('Profile changed. Reopen reading tools.');
      final value = await _read(); action(value); _validate(value);
      final prefs = await _prefs;
      if (_disposed || _active() != profileId) throw StateError('Profile changed. Reopen reading tools.');
      if (!await prefs.setString(_key, jsonEncode(value))) throw StateError('Unable to save personal Mushaf tools.');
      if (!_disposed) { _data = value; notifyListeners(); }
    });
    final settled = operation.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    _writes[_key] = settled;
    settled.then((_) { if (identical(_writes[_key], settled)) _writes.remove(_key); });
    return operation;
  }
  List<Map<String, dynamic>> _list(String key) => List.unmodifiable([
    for (final v in _data[key] as List) Map<String, dynamic>.from(jsonDecode(jsonEncode(v)))]);
  List<Map<String, dynamic>> get anchors => _list('anchors');
  List<Map<String, dynamic>> get printedProfiles => _list('prints');
  List<Map<String, dynamic>> get pairs => _list('pairs');
  List<({String edition, int matches, int missing})> matchPrintedSamples(
      Map<String,int> samples, Map<String,int> editionPageCounts) {
    if (samples.length < 2 || samples.length > 20 || samples.entries.any((e) =>
        !_ref(e.key) || !e.key.endsWith(':1') || !_page(e.value))) {
      throw const FormatException('Enter at least two Surah starting pages.');
    }
    final result = <({String edition,int matches,int missing})>[];
    for (final edition in editionPageCounts.entries) {
      var matches = 0; var missing = 0; var conflict = false;
      for (final sample in samples.entries) {
        final anchor = anchorForReference(edition.key,sample.key,edition.value);
        if (anchor == null) { missing++; }
        else if (anchor['page'] == sample.value) { matches++; }
        else { conflict = true; }
      }
      if (!conflict && matches > 0) result.add((edition:edition.key,matches:matches,missing:missing));
    }
    result.sort((a,b) => b.matches.compareTo(a.matches));
    return List.unmodifiable(result);
  }
  Future<void> saveAnchor({required String edition, required String reference,
    required int page, required int pageCount, required String sha256}) => _change((value) {
      final list = value['anchors'] as List;
      list.removeWhere((a) => a['edition'] == edition && (a['reference'] == reference || a['page'] == page));
      list.add({'edition': edition, 'reference': reference, 'page': page, 'pageCount': pageCount, 'sha256': sha256});
    });
  Future<void> removeAnchor(String edition, String reference) => _change((value) =>
    (value['anchors'] as List).removeWhere((a) => a['edition'] == edition && a['reference'] == reference));
  Map<String, dynamic>? anchorForPage(String edition, int page, int pageCount) {
    for (final a in anchors) {
      if (a['edition'] == edition && a['page'] == page && a['pageCount'] == pageCount) return a;
    }
    return null;
  }
  Map<String, dynamic>? anchorForReference(String edition, String reference, int pageCount) {
    for (final a in anchors) {
      if (a['edition'] == edition && a['reference'] == reference && a['pageCount'] == pageCount) return a;
    }
    return null;
  }
  Future<void> savePrintedProfile({String? id, required String name, required String edition,
    required String publisher, required Map<int, int> samples}) => _change((value) {
      final list = value['prints'] as List;
      if (id != null && !list.any((p) => p['id'] == id)) throw const FormatException('Printed profile was not found.');
      list.removeWhere((p) => p['id'] == id);
      final identifier = id ?? List.generate(12, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      list.add({'id': identifier, 'name': name.trim(), 'edition': edition, 'publisher': publisher.trim(),
        'samples': {for (final e in samples.entries) '${e.key}': e.value}});
    });
  Future<void> removePrintedProfile(String id) => _change((value) => (value['prints'] as List).removeWhere((p) => p['id'] == id));
  static String _pairId(String a, String b) => ([a, b]..sort()).join('|');
  Future<void> savePair(String left, String right, {String note = ''}) => _change((value) {
    final list = value['pairs'] as List;
    list.removeWhere((p) => _pairId(p['left'], p['right']) == _pairId(left, right));
    list.add({'left': left, 'right': right, 'note': note.trim()});
  });
  Future<void> removePair(String left, String right) => _change((value) =>
    (value['pairs'] as List).removeWhere((p) => _pairId(p['left'], p['right']) == _pairId(left, right)));

  static ({Set<int> left, Set<int> right}) differingWords(String left, String right) {
    final a = RegExp(r'\S+').allMatches(left).map((m) => m.group(0)!).toList();
    final b = RegExp(r'\S+').allMatches(right).map((m) => m.group(0)!).toList();
    if (a.length > 512 || b.length > 512) throw const FormatException('Comparison text is too long.');
    final table = List.generate(a.length + 1, (_) => List<int>.filled(b.length + 1, 0));
    for (var i = a.length - 1; i >= 0; i--) {
      for (var j = b.length - 1; j >= 0; j--) {
        table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1]);
      }
    }
    final sameA = <int>{}; final sameB = <int>{}; var i = 0; var j = 0;
    while (i < a.length && j < b.length) {
      if (a[i] == b[j]) { sameA.add(i++); sameB.add(j++); }
      else if (table[i + 1][j] >= table[i][j + 1]) { i++; } else { j++; }
    }
    return (left: {for (var k = 0; k < a.length; k++) if (!sameA.contains(k)) k},
      right: {for (var k = 0; k < b.length; k++) if (!sameB.contains(k)) k});
  }
  @override
  void dispose() { _disposed = true; super.dispose(); }
}
