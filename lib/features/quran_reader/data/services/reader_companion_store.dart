import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/storage/reader_profile_store.dart';

class ReaderCompanionStore extends ChangeNotifier {
  ReaderCompanionStore({required this.profileId, SharedPreferences? preferences,
    String Function()? activeProfileId}) : _injected = preferences,
    _activeProfileId = activeProfileId ?? (() => ReaderProfileStore.instance.activeId) {
    if (!ReaderProfileStore.validId(profileId)) throw ArgumentError('Invalid profile.');
  }
  final String profileId;
  final SharedPreferences? _injected;
  final String Function() _activeProfileId;
  static final Map<String, Future<void>> _writes = {};
  Map<String, dynamic> _data = {};
  bool _disposed = false;
  String get _key => ReaderProfileStore.keyFor('reader.companion.v1', profileId);
  static const chapterVerseCounts = [7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128, 111, 110, 98, 135, 112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73, 54, 45, 83, 182, 88, 75, 85, 54, 53, 89, 59, 37, 35, 38, 29, 18, 45, 60, 49, 62, 55, 78, 96, 29, 22, 24, 13, 14, 11, 11, 18, 12, 12, 30, 52, 52, 44, 28, 28, 20, 56, 40, 31, 50, 40, 46, 42, 29, 19, 36, 25, 22, 17, 19, 26, 30, 20, 15, 21, 11, 8, 8, 19, 5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3, 6, 3, 5, 4, 5, 6];
  static bool validReference(String value) {
    final match = RegExp(r'^([1-9]\d{0,2}):([1-9]\d{0,2})$').firstMatch(value);
    if (match == null) return false;
    final chapter = int.parse(match[1]!);
    return chapter <= 114 && int.parse(match[2]!) <= chapterVerseCounts[chapter - 1];
  }
  static String _id() => List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  static bool _validId(Object? value) => value is String && RegExp(r'^[a-f0-9]{32}$').hasMatch(value);
  static bool _name(Object? value, int limit) => value is String && value.trim().isNotEmpty && value == value.trim() && value.length <= limit;
  static bool _date(Object? value) {
    if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
    final date = DateTime.tryParse(value);
    return date != null && date.toIso8601String().substring(0, 10) == value;
  }
  static Map<String, dynamic> _empty() => {'version': 1, 'participant': _id(),
    'collections': <String, dynamic>{}, 'hifz': <String, dynamic>{},
    'travel': [1, 112, 113, 114], 'challenges': <dynamic>[]};
  static void _challenge(Object? value) {
    if (value is! Map || value.keys.toSet().difference({'id', 'name', 'target', 'deadline', 'members'}).isNotEmpty || !_validId(value['id']) || !_name(value['name'], 80) ||
        value['target'] is! int || value['target'] < 1 || value['target'] > 10000 ||
        !_date(value['deadline']) || value['members'] is! Map || value['members'].length > 32) {
      throw const FormatException('Invalid reading challenge.');
    }
    for (final entry in (value['members'] as Map).entries) {
      final member = entry.value;
      if (!_validId(entry.key) || member is! Map || member.keys.toSet().difference({'name', 'pages', 'revision'}).isNotEmpty || !_name(member['name'], 40) ||
          member['pages'] is! int || member['pages'] < 0 || member['pages'] > value['target'] ||
          member['revision'] is! int || member['revision'] < 0 || member['revision'] > 1000000) {
        throw const FormatException('Invalid shared progress.');
      }
    }
  }
  static Map<String, dynamic> _validate(Object? value) {
    if (value is! Map<String, dynamic> || value['version'] != 1 || !_validId(value['participant']) ||
        value['collections'] is! Map || value['collections'].length > 32 ||
        value['hifz'] is! Map || value['hifz'].length > 114 ||
        value['travel'] is! List || value['travel'].length > 114 ||
        value['challenges'] is! List || value['challenges'].length > 20) {
      throw const FormatException('Reading tools data could not be read.');
    }
    final reviews = value['replays'];
    if (reviews != null && (reviews is! Map || reviews.length > 6236 ||
        reviews.entries.any((e) => e.key is! String || !validReference(e.key) ||
            e.value is! int || e.value < 1 || e.value > 9999))) {
      throw const FormatException('Invalid practice record.');
    }
    final family = value['familyJuz'];
    if (family != null && (family is! Map || family.length > 30 ||
        family.entries.any((e) => !RegExp(r'^([1-9]|[12][0-9]|30)$').hasMatch(e.key) ||
            e.value is! Map || !_name(e.value['name'], 40) || e.value['done'] is! bool))) {
      throw const FormatException('Invalid Juz assignment.');
    }
    final names = <String>{};
    for (final entry in (value['collections'] as Map).entries) {
      if (!_name(entry.key, 40) || !names.add((entry.key as String).toLowerCase()) || entry.value is! List ||
          entry.value.length > 500 || entry.value.any((v) => v is! String || !validReference(v)) ||
          entry.value.toSet().length != entry.value.length) throw const FormatException('Invalid Ayah collection.');
    }
    for (final entry in (value['hifz'] as Map).entries) {
      final chapter = int.tryParse(entry.key.toString());
      if (chapter == null || chapter < 1 || chapter > 114 || entry.key != '$chapter' ||
          entry.value is! int || entry.value < 1 || entry.value > 3) throw const FormatException('Invalid Hifz record.');
    }
    final travel = value['travel'] as List;
    if (travel.any((v) => v is! int || v < 1 || v > 114) || travel.toSet().length != travel.length) throw const FormatException('Invalid travel selection.');
    final ids = <String>{};
    for (final challenge in value['challenges'] as List) {
      _challenge(challenge);
      if (!ids.add(challenge['id'])) throw const FormatException('Duplicate challenge.');
    }
    return value;
  }
  Map<String, int> get replays => Map<String, int>.from(_data['replays'] ?? {});
  Future<void> recordReplay(String reference) => _change((data) {
    final values = data['replays'] ??= <String, dynamic>{};
    values[reference] = min<int>(9999, (values[reference] as int? ?? 0) + 1);
  });
  Future<void> clearReplay(String reference) => _change((data) => data['replays']?.remove(reference));

  Map<String, dynamic> get familyJuz => Map<String, dynamic>.from(_data['familyJuz'] ?? {});
  Future<void> assignJuz(int number, String name, {bool done = false}) => _change((data) {
    final assignments = data['familyJuz'] ??= <String, dynamic>{};
    if (name.trim().isEmpty) {
      assignments.remove('$number');
    } else {
      assignments['$number'] = {'name': name.trim(), 'done': done};
    }
  });

  Future<SharedPreferences> get _prefs async => _injected ?? await SharedPreferences.getInstance();
  Future<Map<String, dynamic>> _read() async {
    final raw = (await _prefs).getString(_key);
    if (raw == null) return _empty();
    if (raw.length > 1000000) throw const FormatException('Reading tools data is too large.');
    return _validate(jsonDecode(raw));
  }
  Future<void> load() async {
    await _writes[_key];
    final next = await _read();
    if (!_disposed) { _data = next; notifyListeners(); }
  }
  Future<void> _change(void Function(Map<String, dynamic>) action) {
    final operation = (_writes[_key] ?? Future<void>.value()).then((_) async {
      if (_disposed || _activeProfileId() != profileId) throw StateError('Profile changed. Reopen reading tools.');
      final next = await _read();
      action(next); _validate(next);
      final prefs = await _prefs;
      if (_disposed || _activeProfileId() != profileId) throw StateError('Profile changed. Reopen reading tools.');
      if (!await prefs.setString(_key, jsonEncode(next))) throw StateError('Unable to save reading tools.');
      if (!_disposed) { _data = next; notifyListeners(); }
    });
    final settled = operation.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    _writes[_key] = settled;
    settled.then((_) { if (identical(_writes[_key], settled)) _writes.remove(_key); });
    return operation;
  }
  Map<String, List<String>> get collections => Map.unmodifiable({
    for (final entry in ((_data['collections'] as Map?) ?? {}).entries)
      entry.key as String: List<String>.unmodifiable(entry.value as List)});
  Map<int, int> get hifz => Map.unmodifiable({for (final entry in ((_data['hifz'] as Map?) ?? {}).entries) int.parse(entry.key): entry.value as int});
  List<int> get travelChapters => List<int>.unmodifiable((_data['travel'] as List?) ?? [1, 112, 113, 114]);
  List<Map<String, dynamic>> get challenges => List.unmodifiable([
    for (final item in (_data['challenges'] as List?) ?? []) Map<String, dynamic>.from(jsonDecode(jsonEncode(item)))]);
  String? get participantId => _data['participant'] as String?;
  Future<void> createCollection(String name) => _change((data) {
    final clean = name.trim(); final collections = data['collections'] as Map;
    if (!_name(clean, 40) || collections.length >= 32 || collections.keys.any((v) => v.toString().toLowerCase() == clean.toLowerCase())) throw const FormatException('Use a unique collection name of 1–40 characters.');
    collections[clean] = <String>[];
  });
  Future<void> addVerse(String name, String reference) => _change((data) {
    final refs = (data['collections'] as Map)[name];
    if (refs is! List || !validReference(reference)) throw const FormatException('Select a valid Ayah and collection.');
    if (!refs.contains(reference)) {
      if (refs.length >= 500) throw const FormatException('This collection has reached its limit.');
      refs.add(reference);
    }
  });
  Future<void> removeVerse(String name, String reference) => _change((data) { ((data['collections'] as Map)[name] as List?)?.remove(reference); });
  Future<void> removeCollection(String name) => _change((data) { (data['collections'] as Map).remove(name); });
  Future<void> setHifz(int chapter, int status) => _change((data) {
    if (chapter < 1 || chapter > 114 || status < 0 || status > 3) throw ArgumentError('Invalid Hifz status.');
    if (status == 0) { (data['hifz'] as Map).remove('$chapter'); }
    else { data['hifz']['$chapter'] = status; }
  });
  Future<void> setTravelChapters(Iterable<int> chapters) => _change((data) { data['travel'] = chapters.toSet().toList()..sort(); });
  Future<void> createChallenge({required String name, required int target, required String deadline, required String memberName}) => _change((data) {
    if ((data['challenges'] as List).length >= 20) throw const FormatException('Up to 20 challenges are supported.');
    final challenge = {'id': _id(), 'name': name.trim(), 'target': target, 'deadline': deadline,
      'members': {data['participant']: {'name': memberName.trim(), 'pages': 0, 'revision': 0}}};
    _challenge(challenge); (data['challenges'] as List).add(challenge);
  });
  Future<void> setChallengeProgress(String id, int pages, String name) => _change((data) {
    final challenge = (data['challenges'] as List).firstWhere((c) => c['id'] == id);
    final previous = (challenge['members'] as Map)[data['participant']];
    challenge['members'][data['participant']] = {'name': name.trim(), 'pages': pages, 'revision': (previous?['revision'] as int? ?? -1) + 1};
    _challenge(challenge);
  });
  String exportChallenge(String id) {
    final challenge = challenges.firstWhere((c) => c['id'] == id);
    final member = (challenge['members'] as Map)[participantId];
    if (member == null) throw const FormatException('Save your own progress before sharing.');
    return jsonEncode({'kind': 'quran-reading-challenge', 'version': 1,
      'challenge': {...challenge, 'members': {participantId!: member}}});
  }
  static Map<String, dynamic> readSharedChallenge(String source) {
    if (source.length > 12000) throw const FormatException('Shared progress is too large.');
    final decoded = jsonDecode(source);
    if (decoded is! Map || decoded['kind'] != 'quran-reading-challenge' || decoded['version'] != 1) throw const FormatException('Invalid challenge file.');
    final incoming = decoded['challenge']; _challenge(incoming);
    if ((incoming['members'] as Map).length != 1) throw const FormatException('Share only your own progress.');
    return Map<String, dynamic>.from(incoming);
  }
  Future<void> importChallenge(String source) async {
    final incoming = readSharedChallenge(source);
    await _change((data) {
      final list = data['challenges'] as List;
      final matching = list.where((c) => c['id'] == incoming['id']);
      if (matching.isEmpty) {
        if (list.length >= 20) throw const FormatException('Up to 20 challenges are supported.');
        list.add(incoming); return;
      }
      final current = matching.single;
      if (current['name'] != incoming['name'] || current['target'] != incoming['target'] || current['deadline'] != incoming['deadline']) throw const FormatException('Challenge details do not match.');
      final members = current['members'] as Map;
      for (final entry in (incoming['members'] as Map).entries) {
        if (entry.key == data['participant']) continue;
        final previous = members[entry.key];
        if (previous != null && previous['revision'] > entry.value['revision']) continue;
        if (previous != null && previous['revision'] == entry.value['revision'] && jsonEncode(previous) != jsonEncode(entry.value)) throw const FormatException('Conflicting shared progress.');
        members[entry.key] = entry.value;
      }
      _challenge(current);
    });
  }
  Future<void> removeChallenge(String id) => _change((data) { (data['challenges'] as List).removeWhere((c) => c['id'] == id); });
  @override
  void dispose() { _disposed = true; super.dispose(); }
}
