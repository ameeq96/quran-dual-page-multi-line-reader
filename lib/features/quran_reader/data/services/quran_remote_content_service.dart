import 'package:http/http.dart' as http;

class QuranRemoteContentService {
  QuranRemoteContentService({
    http.Client? client,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  // The reader presents the Kanzul Iman scan and publisher links instead.
  Future<String?> chapterInfo(int chapterId) async => null;

  Future<String?> tafsirExcerptForPage(int standardPageNumber) async => null;

  void dispose() {
    _client.close();
  }
}
