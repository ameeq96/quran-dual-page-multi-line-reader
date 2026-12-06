import 'dart:convert';
import 'package:http/http.dart' as http;
import '../storage/reader_preferences.dart';

class ReaderVoiceChoice {
  const ReaderVoiceChoice(this.id, this.label, this.kind);
  final String id, label, kind;
  Map<String, String> toJson() => {'id': id, 'label': label, 'kind': kind};
}

class ReaderVoiceDecision {
  const ReaderVoiceDecision(this.actionId, {this.value});
  final String actionId;
  final String? value;
}

class ReaderVoiceIntentService {
  ReaderVoiceIntentService({http.Client? client, Future<String> Function()? baseUrl})
      : _client = client ?? http.Client(), _baseUrl = baseUrl;
  final http.Client _client;
  final Future<String> Function()? _baseUrl;

  Future<ReaderVoiceDecision?> resolve(String text, String language, List<ReaderVoiceChoice> choices) async {
    if (text.trim().isEmpty || text.length > 400 || choices.isEmpty || choices.length > 96) return null;
    final base = _baseUrl == null
        ? await ReaderPreferences().loadAdminPublicBaseUrl() : await _baseUrl();
    final uri = Uri.parse('${base.trim().replaceFirst(RegExp(r'/+$'), '')}/public/ai/voice-intent');
    if (!['https', 'http'].contains(uri.scheme) || uri.host.isEmpty || uri.userInfo.isNotEmpty ||
        uri.hasQuery || uri.hasFragment ||
        (uri.scheme != 'https' && !['127.0.0.1', 'localhost', '::1'].contains(uri.host))) {
      throw const FormatException('Invalid voice service address.');
    }
    final response = await _client.post(uri, headers: {'Content-Type': 'application/json'}, body: jsonEncode({
      'text': text, 'language': language,
      'actions': choices.map((choice) => choice.toJson()).toList(),
    })).timeout(const Duration(seconds: 90));
    if (response.statusCode != 200 || response.bodyBytes.length > 4096) {
      throw const FormatException('Voice AI is unavailable.');
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map<String, dynamic> || data.keys.toSet().difference({'actionId', 'value'}).isNotEmpty ||
        !data.containsKey('actionId') || !data.containsKey('value')) { throw const FormatException('Invalid voice action.'); }
    if (data['actionId'] == null && data['value'] == null) return null;
    final matches = choices.where((choice) => choice.id == data['actionId']);
    if (matches.length != 1) throw const FormatException('Unknown voice action.');
    final value = data['value'];
    if (matches.single.kind == 'setText' && value == null) throw const FormatException('Missing voice action value.');
    if (value != null && (value is! String || value.length > 160 || matches.single.kind != 'setText')) {
      throw const FormatException('Invalid voice action value.');
    }
    return ReaderVoiceDecision(matches.single.id, value: value as String?);
  }

  void dispose() => _client.close();
}
