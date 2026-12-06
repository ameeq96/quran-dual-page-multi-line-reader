import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/storage/reader_profile_store.dart';

class ReaderInterruptionService {
  ReaderInterruptionService({required this.profileId, DateTime Function()? now}) : _now=now ?? DateTime.now;
  final String profileId;
  final DateTime Function() _now;
  String get _key => ReaderProfileStore.keyFor('reader.interruption.v1',profileId);
  Future<void> save({required String edition,required int page, bool active = false}) async {
    if (ReaderProfileStore.instance.activeId!=profileId || page<1 || page>10000 ||
        !RegExp(r'^[a-z0-9_-]{1,64}$').hasMatch(edition)) return;
    final prefs=await SharedPreferences.getInstance();
    if (ReaderProfileStore.instance.activeId!=profileId) return;
    await prefs.setString(_key,jsonEncode({'edition':edition,'page':page,'active':active,'at':_now().toUtc().toIso8601String()}));
  }
  Future<bool> shouldOffer({required String edition,required int page}) async {
    if (ReaderProfileStore.instance.activeId!=profileId) return false;
    final raw=(await SharedPreferences.getInstance()).getString(_key);
    if (raw==null || raw.length>1000) return false;
    try {
      final value=jsonDecode(raw); final at=DateTime.tryParse(value['at'] as String);
      if (at==null || value['edition']!=edition || value['page']!=page) return false;
      final gap=_now().toUtc().difference(at);
      return gap >= Duration.zero && gap < const Duration(days:30) &&
          (value['active'] == true || gap >= const Duration(seconds:30));
    } catch (_) { return false; }
  }
  Future<void> acknowledge() async {
    if (ReaderProfileStore.instance.activeId==profileId) await (await SharedPreferences.getInstance()).remove(_key);
  }
}
