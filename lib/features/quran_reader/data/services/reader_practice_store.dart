import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/storage/reader_profile_store.dart';
import 'reader_companion_store.dart';

class ReaderPracticeStore {
  ReaderPracticeStore({required this.profileId, String Function()? activeProfileId})
      : _active = activeProfileId ?? (() => ReaderProfileStore.instance.activeId) {
    if (!ReaderProfileStore.validId(profileId)) throw ArgumentError('Invalid profile.');
  }
  final String profileId;
  final String Function() _active;
  static final Map<String, Future<void>> _writes = {};
  String get _key => ReaderProfileStore.keyFor('reader.practice.v1', profileId);
  Future<List<Map<String, dynamic>>> load() async {
    await _writes[_key];
    return _read();
  }
  static List<Map<String, dynamic>> decode(String raw) {
    if (raw.length > 2000000) throw const FormatException('Journal is too large.');
    final data = jsonDecode(raw);
    if (data is! Map || data['version'] != 1 || data['entries'] is! List || data['entries'].length > 1000) {
      throw const FormatException('Invalid private journal.');
    }
    final result = <Map<String, dynamic>>[];
    for (final value in data['entries']) {
      if (value is! Map || value['id'] is! String || !RegExp(r'^[0-9]{1,20}$').hasMatch(value['id']) ||
          value['reference'] is! String || !ReaderCompanionStore.validReference(value['reference']) ||
          value['goal'] is! String || value['goal'].trim().isEmpty || value['goal'].length > 1000 ||
          value['done'] is! bool || value['created'] is! String || DateTime.tryParse(value['created']) == null ||
          result.any((entry) => entry['id'] == value['id'])) {
        throw const FormatException('Invalid private journal entry.');
      }
      result.add({'id':value['id'],'reference':value['reference'],'goal':value['goal'],
        'done':value['done'],'created':value['created']});
    }
    return result;
  }
  Future<List<Map<String, dynamic>>> _read() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    return raw == null ? [] : decode(raw);
  }
  Future<void> _change(void Function(List<Map<String,dynamic>>) change) {
    final operation = (_writes[_key] ?? Future<void>.value()).then((_) async {
      if (_active() != profileId) throw StateError('Profile changed. Reopen your journal.');
      final entries = await _read(); change(entries);
      final raw = jsonEncode({'version':1,'entries':entries}); decode(raw);
      final prefs = await SharedPreferences.getInstance();
      if (_active() != profileId) throw StateError('Profile changed. Reopen your journal.');
      if (!await prefs.setString(_key,raw)) throw StateError('Journal could not be saved.');
    });
    final settled = operation.then<void>((_) {},onError:(Object _,StackTrace __) {});
    _writes[_key] = settled;
    settled.then((_) { if (identical(_writes[_key],settled)) _writes.remove(_key); });
    return operation;
  }
  static String normalizeReference(String value) {
    const arabic='٠١٢٣٤٥٦٧٨٩',urdu='۰۱۲۳۴۵۶۷۸۹';
    return value.split('').map((c)=>arabic.contains(c)?'${arabic.indexOf(c)}':urdu.contains(c)?'${urdu.indexOf(c)}':c).join().trim();
  }
  Future<void> add(String reference,String goal) => _change((entries) {
    var id = DateTime.now().microsecondsSinceEpoch;
    while (entries.any((e)=>e['id']=='$id')) { id++; }
    entries.insert(0,{'id':'$id','reference':normalizeReference(reference),'goal':goal.trim(),
      'done':false,'created':DateTime.now().toUtc().toIso8601String()});
  });
  Future<void> complete(String id,bool done) => _change((entries) {
    final entry=entries.where((e)=>e['id']==id).firstOrNull;
    if (entry != null) entry['done']=done;
  });
  Future<void> remove(String id) => _change((entries)=>entries.removeWhere((e)=>e['id']==id));
  Future<String> export() async => jsonEncode({'version':1,'entries':await load()});
  Future<void> import(String raw) {
    final incoming=decode(raw);
    return _change((entries) {
      for (final entry in incoming) {
        final old=entries.where((e)=>e['id']==entry['id']).firstOrNull;
        if (old == null) entries.add(entry);
        else if (jsonEncode(old)!=jsonEncode(entry)) throw const FormatException('Conflicting journal entry. Existing data is kept.');
      }
    });
  }
}
