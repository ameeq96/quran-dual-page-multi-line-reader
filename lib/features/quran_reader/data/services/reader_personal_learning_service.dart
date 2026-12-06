import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/services/reader_recording_store.dart';
import '../../../../core/storage/reader_profile_store.dart';
import 'reader_companion_store.dart';

class ReaderPersonalLearningService extends ChangeNotifier {
  ReaderPersonalLearningService({required this.profileId, String Function()? activeProfileId})
      : _active = activeProfileId ?? (() => ReaderProfileStore.instance.activeId) {
    if (!ReaderProfileStore.validId(profileId)) throw ArgumentError('Invalid profile.');
  }
  final String profileId;
  final String Function() _active;
  static final _writes = <String, Future<void>>{};
  Map<String, dynamic> _data = _empty();
  bool _disposed = false;
  String get _key => ReaderProfileStore.keyFor('reader.personalLearning.v1', profileId);
  static Map<String, dynamic> _empty() => {'version': 1, 'hints': [], 'reviews': [], 'speeds': [], 'notes': []};
  static bool _edition(Object? v) => v is String && RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$').hasMatch(v);
  static bool validRegion(Object? v) => v is List && v.length == 4 &&
      v.every((x) => x is num && x.isFinite && x >= 0 && x <= 1) &&
      v[2] - v[0] >= .005 && v[3] - v[1] >= .005;
  static bool containsRegion(List outer, List inner) => outer[0] <= inner[0] && outer[1] <= inner[1] && outer[2] >= inner[2] && outer[3] >= inner[3];
  static void _validate(Object? v) {
    bool text(Object? x, int max) => x is String && x.trim().isNotEmpty && x.length <= max;
    bool integer(Object? x, int min, int max) => x is int && x >= min && x <= max;
    if (v is! Map || v['version'] != 1 || ['hints','reviews','speeds','notes'].any((k) => v[k] is! List || v[k].length > 1000)) {
      throw const FormatException('Personal learning data could not be read.');
    }
    final keys = <String>{};
    for (final h in v['hints']) {
      if (h is! Map || !_edition(h['edition']) || !integer(h['page'],1,10000) ||
          !integer(h['pageCount'],1,10000) || h['page'] > h['pageCount'] ||
          h['sha256'] is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(h['sha256']) ||
          !validRegion(h['word']) || !validRegion(h['line']) || !containsRegion(h['line'],h['word']) ||
          !keys.add('h:${h['edition']}:${h['page']}')) throw const FormatException('Invalid personal hint.');
    }
    for (final r in v['reviews']) {
      if (r is! Map || !ReaderCompanionStore.validReference('${r['left']}') ||
          !ReaderCompanionStore.validReference('${r['right']}') || r['left'] == r['right'] ||
          !integer(r['streak'],0,30) || !integer(r['attempts'],1,100000) || r['due'] is! String ||
          DateTime.tryParse(r['due']) == null || !keys.add('r:${pairKey(r['left'],r['right'])}')) {
        throw const FormatException('Invalid personal revision.');
      }
    }
    for (final s in v['speeds']) {
      if (s is! Map || !_edition(s['edition']) || !integer(s['pages'],1,500) ||
          !integer(s['seconds'],10,86400) || !keys.add('s:${s['edition']}')) throw const FormatException('Invalid reading pace.');
    }
    for (final n in v['notes']) {
      if (n is! Map || n['id'] is! String || !ReaderLocalRecording.validId(n['id']) ||
          !integer(n['duration'],1,60000) || !integer(n['at'],0,n['duration']-1) ||
          !text(n['text'],500) || !keys.add('n:${n['id']}:${n['at']}')) throw const FormatException('Invalid recording note.');
    }
  }
  Future<Map<String,dynamic>> _read() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return _empty();
    if (raw.length > 2000000) throw const FormatException('Personal learning data is too large.');
    final value = jsonDecode(raw); _validate(value); return Map<String,dynamic>.from(value);
  }
  Future<void> load() async { await _writes[_key]; final value = await _read(); if (!_disposed) { _data = value; notifyListeners(); } }
  Future<void> _change(void Function(Map<String,dynamic>) change) {
    final next = (_writes[_key] ?? Future<void>.value()).then((_) async {
      if (_disposed || _active() != profileId) throw StateError('Profile changed. Reopen reading tools.');
      final value = await _read(); change(value); _validate(value);
      final prefs = await SharedPreferences.getInstance();
      if (_disposed || _active() != profileId) throw StateError('Profile changed. Reopen reading tools.');
      if (!await prefs.setString(_key,jsonEncode(value))) throw StateError('Unable to save personal learning.');
      if (!_disposed) { _data = value; notifyListeners(); }
    });
    final settled = next.then<void>((_) {},onError:(Object _,StackTrace __) {});
    _writes[_key] = settled;
    settled.then((_) { if (identical(_writes[_key],settled)) _writes.remove(_key); });
    return next;
  }
  List<Map<String,dynamic>> _list(String key) => [for (final x in _data[key]) Map<String,dynamic>.from(jsonDecode(jsonEncode(x)))];
  List<Map<String,dynamic>> get hints => _list('hints');
  List<Map<String,dynamic>> get reviews => _list('reviews');
  List<Map<String,dynamic>> get notes => _list('notes');
  Map<String,dynamic>? hintFor(String edition,int page,int count,String digest) => hints.where((h) =>
      h['edition']==edition && h['page']==page && h['pageCount']==count && h['sha256']==digest).firstOrNull;
  Future<void> saveHint({required String edition,required int page,required int pageCount,
      required String sha256,required List<double> word,required List<double> line}) {
    final snapshot = {'edition':edition,'page':page,'pageCount':pageCount,'sha256':sha256,
      'word':List<double>.of(word),'line':List<double>.of(line)};
    return _change((v) { (v['hints'] as List).removeWhere((h) => h['edition']==edition && h['page']==page); v['hints'].add(snapshot); });
  }
  static String pairKey(String a,String b) => ([a,b]..sort()).join('|');
  Future<void> ratePair(String left,String right,{required bool remembered, DateTime? now}) => _change((v) {
    final rows = v['reviews'] as List;
    final old = rows.where((r) => pairKey(r['left'],r['right'])==pairKey(left,right)).firstOrNull;
    final streak = remembered ? min(30,((old?['streak'] as int?) ?? 0)+1) : 0;
    final days = !remembered ? 1 : streak == 1 ? 1 : streak == 2 ? 3 : streak == 3 ? 7 : min(30,7+(streak-3)*3);
    rows.removeWhere((r) => pairKey(r['left'],r['right'])==pairKey(left,right));
    rows.add({'left':left,'right':right,'streak':streak,'attempts':min(100000,((old?['attempts'] as int?) ?? 0)+1),
      'due':(now ?? DateTime.now()).toUtc().add(Duration(days:days)).toIso8601String()});
  });
  Future<void> savePace(String edition,{required int pages,required int seconds}) => _change((v) {
    (v['speeds'] as List).removeWhere((s) => s['edition']==edition);
    v['speeds'].add({'edition':edition,'pages':pages,'seconds':seconds});
  });
  int? pagesForMinutes(String edition,int minutes,{required int remaining}) {
    if (minutes < 1 || minutes > 180 || remaining < 1) return null;
    final pace = _list('speeds').where((s) => s['edition']==edition).firstOrNull;
    if (pace == null) return null;
    return min(remaining,(minutes*60*pace['pages']/pace['seconds']).floor());
  }
  Future<void> saveNote(ReaderLocalRecording recording,{required int atMillis,required String text}) => _change((v) {
    if (recording.profileId != profileId) throw const FormatException('Recording belongs to another profile.');
    (v['notes'] as List).removeWhere((n) => n['id']==recording.id && n['at']==atMillis);
    v['notes'].add({'id':recording.id,'duration':recording.durationMillis,'at':atMillis,'text':text.trim()});
  });
  static bool comparable(ReaderLocalRecording a,ReaderLocalRecording b) => a.id != b.id &&
      a.profileId == b.profileId && a.reference.trim().isNotEmpty && a.reference.trim() == b.reference.trim();
  @override void dispose() { _disposed=true; super.dispose(); }
}
