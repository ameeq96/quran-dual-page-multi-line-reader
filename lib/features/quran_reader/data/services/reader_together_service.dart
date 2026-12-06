import 'dart:convert';
import 'package:http/http.dart' as http;

class ReaderTogetherPage {
  const ReaderTogetherPage({required this.edition,required this.page,required this.pageCount,required this.digest});
  final String edition,digest; final int page,pageCount;
  Map<String,dynamic> toJson()=>{'edition':edition,'page':page,'pageCount':pageCount,'digest':digest};
  factory ReaderTogetherPage.fromJson(Object? data) {
    if (data is! Map || data['edition'] is! String || !RegExp(r'^(10|13|14|15|16|17)_lines$|^kanzul_iman$').hasMatch(data['edition']) ||
        data['page'] is! int || data['pageCount'] is! int || data['page']<1 || data['page']>data['pageCount'] || data['pageCount']>10000 ||
        data['digest'] is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(data['digest'])) throw const FormatException('Invalid shared scan page.');
    return ReaderTogetherPage(edition:data['edition'],page:data['page'],pageCount:data['pageCount'],digest:data['digest']);
  }
}
class ReaderTogetherService {
  ReaderTogetherService({required String baseUrl,http.Client? client}) : _client=client??http.Client(),_own=client==null {
    final base=Uri.parse(baseUrl);
    if (base.scheme!='https' || base.host.isEmpty || base.userInfo.isNotEmpty || base.hasQuery || base.hasFragment) {
      throw const FormatException('A secure reading-session server is required.');
    }
    _base=base.replace(path:base.path.replaceFirst(RegExp(r'/$'),'')+'/public/reading-sessions');
  }
  final http.Client _client; final bool _own;
  late final Uri _base;
  String? roomId,_token,inviteToken;
  bool host=false;
  int revision=0;
  DateTime? expires;
  static bool _secret(Object? v)=>v is String && RegExp(r'^[A-Za-z0-9_-]{32}$').hasMatch(v);
  static ({String roomId,String inviteToken}) invitation(String value) {
    if (value.length>1500) throw const FormatException('Invalid private invitation.');
    final uri=Uri.tryParse(value.trim());
    if (uri==null || uri.scheme!='https' || !{'quranreading.online','www.quranreading.online'}.contains(uri.host) || !uri.fragment.startsWith('together=')) {
      throw const FormatException('Use a Quran Reading private invitation.');
    }
    final parts=uri.fragment.substring(9).split('.');
    if (parts.length!=2 || !_secret(parts[0]) || !_secret(parts[1])) throw const FormatException('Invalid private invitation.');
    return (roomId:parts[0],inviteToken:parts[1]);
  }
  String get inviteUrl {
    if (!host || roomId==null || inviteToken==null) throw StateError('No host invitation.');
    return 'https://quranreading.online/#together=$roomId.$inviteToken';
  }
  Future<Map<String,dynamic>> _request(String suffix,{Map<String,dynamic>? body,bool auth=true}) async {
    final uri=Uri.parse('$_base$suffix');
    final headers={'Content-Type':'application/json',if(auth && _token!=null) 'Authorization':'Bearer $_token'};
    final response=await (body==null?_client.get(uri,headers:headers):_client.post(uri,headers:headers,body:jsonEncode(body)))
      .timeout(const Duration(seconds:12));
    if (response.statusCode==204) return {};
    if (response.bodyBytes.length>8192) throw const FormatException('Invalid session response.');
    if (response.statusCode<200 || response.statusCode>=300) throw StateError(
      response.statusCode==404?'Session unavailable or expired.':'Reading session unavailable. Try again later.');
    final result=jsonDecode(response.body);
    if (result is! Map<String,dynamic>) throw const FormatException('Invalid session response.');
    return result;
  }
  Map<String,dynamic> _validate(Map<String,dynamic> value) {
    ReaderTogetherPage.fromJson(value['state']);
    if(value['revision'] is! int || value['revision']<1 || value['hostPresent'] is! bool || value['expires'] is! int ||
        value['expires']<DateTime.now().millisecondsSinceEpoch) throw const FormatException('Expired or invalid reading session.');
    revision=value['revision']; expires=DateTime.fromMillisecondsSinceEpoch(value['expires']); return value;
  }
  Future<Map<String,dynamic>> create(ReaderTogetherPage state) async {
    if(roomId!=null) throw StateError('Leave the current session first.');
    ReaderTogetherPage.fromJson(state.toJson());
    final value=await _request('',body:{'state':state.toJson()},auth:false);
    _validate(value);
    if(!_secret(value['roomId']) || !_secret(value['hostToken']) || !_secret(value['inviteToken'])) throw const FormatException('Invalid host invitation.');
    roomId=value['roomId']; _token=value['hostToken']; inviteToken=value['inviteToken']; host=true; return value;
  }
  Future<Map<String,dynamic>> join(String url) async {
    if(roomId!=null) throw StateError('Leave the current session first.');
    final invite=invitation(url);
    final value=await _request('/${invite.roomId}/join',body:{'inviteToken':invite.inviteToken},auth:false);
    _validate(value);
    if(!_secret(value['guestToken'])) throw const FormatException('Invalid private session.');
    roomId=invite.roomId; _token=value['guestToken']; host=false; return value;
  }
  Future<Map<String,dynamic>> poll() async {
    if(roomId==null) throw StateError('No active session.');
    return _validate(await _request('/$roomId'));
  }
  Future<void> publish(ReaderTogetherPage page) async {
    if(!host || roomId==null) throw StateError('Only the host can change the shared page.');
    ReaderTogetherPage.fromJson(page.toJson());
    _validate(await _request('/$roomId/state',body:{'state':page.toJson()}));
  }
  Future<void> leave() async {
    final id=roomId;
    try { if(id!=null) await _request('/$id/${host?'close':'leave'}',body:{}); }
    finally { roomId=null; _token=null; inviteToken=null; host=false; }
  }
  void dispose() { if(_own) _client.close(); }
}
