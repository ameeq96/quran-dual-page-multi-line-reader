import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/storage/reader_profile_store.dart';

class ReaderAudioBookmark {
  const ReaderAudioBookmark(
      {required this.id,
      required this.name,
      required this.chapterId,
      required this.reciterId,
      required this.positionMillis});
  final String id, name;
  final int chapterId, reciterId, positionMillis;
  Map<String, Object> toJson() => {
        'id': id,
        'name': name,
        'chapterId': chapterId,
        'reciterId': reciterId,
        'positionMillis': positionMillis
      };
  static ReaderAudioBookmark fromJson(Object? value) {
    if (value is! Map ||
        value['id'] is! String ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(value['id'] as String) ||
        value['name'] is! String ||
        (value['name'] as String).trim().isEmpty ||
        (value['name'] as String).length > 80 ||
        value['chapterId'] is! int ||
        value['chapterId'] < 1 ||
        value['chapterId'] > 114 ||
        value['reciterId'] is! int ||
        value['reciterId'] < 1 ||
        value['reciterId'] > 1000000 ||
        value['positionMillis'] is! int ||
        value['positionMillis'] < 0 ||
        value['positionMillis'] > 21600000) {
      throw const FormatException('Invalid audio bookmark.');
    }
    return ReaderAudioBookmark(
        id: value['id'],
        name: value['name'],
        chapterId: value['chapterId'],
        reciterId: value['reciterId'],
        positionMillis: value['positionMillis']);
  }
}

class ReaderListeningStore extends ChangeNotifier {
  ReaderListeningStore(
      {required this.profileId,
      SharedPreferences? preferences,
      String Function()? activeProfileId})
      : _preferences = preferences,
        _activeProfileId =
            activeProfileId ?? (() => ReaderProfileStore.instance.activeId) {
    if (!ReaderProfileStore.validId(profileId)) {
      throw ArgumentError('Invalid local profile.');
    }
  }
  final String profileId;
  final SharedPreferences? _preferences;
  final String Function() _activeProfileId;
  static final _writes = <String, Future<void>>{};
  bool _disposed = false;
  bool? audioFirst;
  bool guideSeen = false;
  List<ReaderAudioBookmark> _bookmarks = [];
  List<ReaderAudioBookmark> get bookmarks => List.unmodifiable(_bookmarks);
  String get storageKey =>
      ReaderProfileStore.keyFor('reader.listening.v1', profileId);
  Future<SharedPreferences> get _prefs async =>
      _preferences ?? await SharedPreferences.getInstance();
  void _read(SharedPreferences prefs) {
    final raw = prefs.getString(storageKey);
    if (raw == null) {
      audioFirst = null;
      guideSeen = false;
      _bookmarks = [];
      return;
    }
    if (raw.length > 100000) {
      throw const FormatException('Invalid listening settings.');
    }
    final data = jsonDecode(raw);
    if (data is! Map ||
        data['version'] != 1 ||
        (data['audioFirst'] != null && data['audioFirst'] is! bool) ||
        data['guideSeen'] is! bool ||
        data['bookmarks'] is! List ||
        data['bookmarks'].length > 100) {
      throw const FormatException('Invalid listening settings.');
    }
    final marks =
        (data['bookmarks'] as List).map(ReaderAudioBookmark.fromJson).toList();
    if (marks.map((m) => m.id).toSet().length != marks.length) {
      throw const FormatException('Duplicate audio bookmarks.');
    }
    audioFirst = data['audioFirst'];
    guideSeen = data['guideSeen'];
    _bookmarks = marks;
  }

  Future<void> load() async {
    final prefs = await _prefs;
    if (_disposed) return;
    _read(prefs);
    notifyListeners();
  }

  Future<void> _change(void Function() change) async {
    final next = (_writes[storageKey] ?? Future<void>.value()).then((_) async {
      final prefs = await _prefs;
      if (_disposed || _activeProfileId() != profileId) {
        throw StateError('Profile changed. Reopen listening tools.');
      }
      _read(prefs);
      change();
      final saved = await prefs.setString(
          storageKey,
          jsonEncode({
            'version': 1,
            'audioFirst': audioFirst,
            'guideSeen': guideSeen,
            'bookmarks': _bookmarks.map((m) => m.toJson()).toList()
          }));
      if (!saved) {
        _read(prefs);
        throw StateError('Unable to save listening settings.');
      }
      if (!_disposed) notifyListeners();
    });
    final tail = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    _writes[storageKey] = tail;
    tail.then((_) {
      if (identical(_writes[storageKey], tail)) _writes.remove(storageKey);
    });
    return next;
  }

  Future<void> setAudioFirst(bool value) => _change(() => audioFirst = value);
  Future<void> markGuideSeen() => _change(() => guideSeen = true);
  Future<void> addBookmark(
      {required String name,
      required int chapterId,
      required int reciterId,
      required int positionMillis}) async {
    final id = List.generate(
            16,
            (_) =>
                Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
    final mark = ReaderAudioBookmark.fromJson({
      'id': id,
      'name': name.trim(),
      'chapterId': chapterId,
      'reciterId': reciterId,
      'positionMillis': positionMillis
    });
    await _change(() {
      if (_bookmarks.length >= 100) {
        throw const FormatException('Keep up to 100 audio bookmarks.');
      }
      _bookmarks = [..._bookmarks, mark];
    });
  }

  Future<void> removeBookmark(String id) =>
      _change(() => _bookmarks.removeWhere((m) => m.id == id));
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
