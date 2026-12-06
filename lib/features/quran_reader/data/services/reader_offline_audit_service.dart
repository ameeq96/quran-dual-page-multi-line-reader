import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../../core/services/browser_file_store.dart';
import '../../domain/models/quran_page.dart';

class ReaderOfflineAuditRow {
  const ReaderOfflineAuditRow(this.label, this.status, {this.sha256});
  final String label;
  final String status;
  final String? sha256;
  bool get ready => status == 'ready';
}
class ReaderOfflineAuditReport {
  const ReaderOfflineAuditReport(this.rows, {required this.expected, required this.cancelled});
  final List<ReaderOfflineAuditRow> rows;
  final int expected;
  final bool cancelled;
  bool get complete => !cancelled && rows.length == expected && rows.every((r) => r.ready);
}

class ReaderOfflineAuditService {
  ReaderOfflineAuditService({Future<Uint8List?> Function(String, int)? readBytes,
    Future<void> Function(Uint8List)? decodeImage})
    : _reader = readBytes ?? _readLocal, _decode = decodeImage ?? verifyImage;
  final Future<Uint8List?> Function(String, int) _reader;
  final Future<void> Function(Uint8List) _decode;
  static const maxImageBytes = 32 * 1024 * 1024;
  static const maxAudioBytes = 256 * 1024 * 1024;
  static String digest(Uint8List bytes) => sha256.convert(bytes).toString();
  static Future<Uint8List?> _readLocal(String source, int maxBytes) async {
    if (kIsWeb) return BrowserFileStore.instance.readCacheOnlyBytes(source, maxBytes: maxBytes);
    if (source.startsWith('assets/')) {
      final data = await rootBundle.load(source);
      if (data.lengthInBytes > maxBytes || data.lengthInBytes == 0) return null;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }
    if (source.startsWith('http:') || source.startsWith('https:') || source.startsWith('blob:')) return null;
    final file = File(source);
    if (!file.isAbsolute || !await file.exists()) return null;
    final length = await file.length();
    if (length == 0 || length > maxBytes) return null;
    return file.readAsBytes();
  }
  Future<Uint8List?> localBytes(String source, {int maxBytes = maxImageBytes}) => _reader(source, maxBytes);
  static ({int width,int height}) _checkedImageSize(int width,int height) {
    if(width<1 || height<1 || width*height>64000000) throw const FormatException('Invalid scan dimensions.');
    return (width:width,height:height);
  }
  static Future<({int width,int height})> imageSize(Uint8List bytes) async {
    if(bytes.isEmpty || bytes.length>maxImageBytes) throw const FormatException('Invalid scan size.');
    if(kIsWeb) return _webImageSize(bytes);
    final buffer=await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    try {
      descriptor=await ui.ImageDescriptor.encoded(buffer);
      return _checkedImageSize(descriptor.width,descriptor.height);
    } finally { descriptor?.dispose();buffer.dispose(); }
  }
  static ({int width,int height}) _webImageSize(Uint8List bytes) {
    final data=ByteData.sublistView(bytes);
    const png=[137,80,78,71,13,10,26,10];
    if(bytes.length>=33 && List.generate(8,(i)=>bytes[i]==png[i]).every((v)=>v) &&
        data.getUint32(8)==13 && String.fromCharCodes(bytes.sublist(12,16))=='IHDR') {
      return _checkedImageSize(data.getUint32(16),data.getUint32(20));
    }
    if(bytes.length>=4 && bytes[0]==255 && bytes[1]==216) {
      var p=2;
      while(p<bytes.length) {
        if(bytes[p++]!=255) break;
        while(p<bytes.length && bytes[p]==255) {p++;}
        if(p>=bytes.length) break;
        final marker=bytes[p++];
        if(marker==217 || marker==218) break;
        if(marker==1 || marker>=208 && marker<=215) continue;
        if(p+2>bytes.length) break;
        final length=data.getUint16(p);
        if(length<2 || p+length>bytes.length) break;
        if(const {192,193,194,195,197,198,199,201,202,203,205,206,207}.contains(marker)) {
          if(length<8) break;
          return _checkedImageSize(data.getUint16(p+5),data.getUint16(p+3));
        }
        p+=length;
      }
    }
    if(bytes.length>=20 && String.fromCharCodes(bytes.sublist(0,4))=='RIFF' &&
        String.fromCharCodes(bytes.sublist(8,12))=='WEBP') {
      var p=12;
      while(p+8<=bytes.length) {
        final kind=String.fromCharCodes(bytes.sublist(p,p+4));
        final length=data.getUint32(p+4,Endian.little);final start=p+8, end=start+length;
        if(end>bytes.length) break;
        if(kind=='VP8X' && length>=10) {
          int u24(int at)=>bytes[at]|bytes[at+1]<<8|bytes[at+2]<<16;
          return _checkedImageSize(u24(start+4)+1,u24(start+7)+1);
        }
        if(kind=='VP8 ' && length>=10 && bytes[start+3]==157 && bytes[start+4]==1 && bytes[start+5]==42) {
          return _checkedImageSize(data.getUint16(start+6,Endian.little)&16383,data.getUint16(start+8,Endian.little)&16383);
        }
        if(kind=='VP8L' && length>=5 && bytes[start]==47) {
          final bits=data.getUint32(start+1,Endian.little);
          return _checkedImageSize((bits&16383)+1,((bits>>14)&16383)+1);
        }
        p=end+(length.isOdd?1:0);
      }
    }
    throw const FormatException('Use a PNG, JPEG or WebP image.');
  }
  static Future<void> verifyImage(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > maxImageBytes) throw const FormatException('Invalid scan size.');
    if(kIsWeb) {
      _webImageSize(bytes);
      final codec=await ui.instantiateImageCodec(bytes,targetWidth:32,targetHeight:32);
      try { final frame=await codec.getNextFrame();frame.image.dispose(); }
      finally { codec.dispose(); }
      return;
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor; ui.Codec? codec;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width < 1 || descriptor.height < 1 || descriptor.width * descriptor.height > 64000000) {
        throw const FormatException('Invalid scan dimensions.');
      }
      codec = await descriptor.instantiateCodec(targetWidth: 32, targetHeight: 32);
      final frame = await codec.getNextFrame(); frame.image.dispose();
    } finally { codec?.dispose(); descriptor?.dispose(); buffer.dispose(); }
  }
  Future<ReaderOfflineAuditReport> check({required List<QuranPage> pages,
    List<({String label, String? source})> audio = const [], bool Function()? cancelled,
    void Function(int, int)? onProgress}) async {
    final rows = <ReaderOfflineAuditRow>[]; final total = pages.length + audio.length;
    for (final page in pages) {
      if (cancelled?.call() ?? false) break;
      final source = page.assetPath;
      if (!page.usesImage || source == null) { rows.add(ReaderOfflineAuditRow('${page.number}', 'missing')); }
      else {
        try {
          final bytes = await _reader(source, maxImageBytes);
          if (bytes == null || bytes.isEmpty) rows.add(ReaderOfflineAuditRow('${page.number}', 'missing'));
          else {
            await _decode(bytes); rows.add(ReaderOfflineAuditRow('${page.number}', 'ready', sha256: digest(bytes)));
          }
        } catch (_) { rows.add(ReaderOfflineAuditRow('${page.number}', 'unreadable')); }
      }
      onProgress?.call(rows.length, total);
      await Future<void>.delayed(Duration.zero);
    }
    if (!(cancelled?.call() ?? false)) {
      for (final track in audio) {
        if (cancelled?.call() ?? false) break;
        try {
          final bytes = track.source == null ? null : await _reader(track.source!, maxAudioBytes);
          rows.add(bytes == null || bytes.isEmpty ? ReaderOfflineAuditRow(track.label, 'missing')
            : ReaderOfflineAuditRow(track.label, mp3IsComplete(bytes) ? 'ready' : 'needs-playback-check', sha256: digest(bytes)));
        } catch (_) { rows.add(ReaderOfflineAuditRow(track.label, 'unreadable')); }
        onProgress?.call(rows.length, total);
        await Future<void>.delayed(Duration.zero);
      }
    }
    return ReaderOfflineAuditReport(List.unmodifiable(rows), expected: total,
      cancelled: (cancelled?.call() ?? false) || rows.length != total);
  }

  Future<List<ReaderOfflineAuditRow>> checkTranslations(Map<int, int> chapterVerseCounts) async {
    if (chapterVerseCounts.isEmpty || chapterVerseCounts.length > 114 || chapterVerseCounts.entries.any((entry) => entry.key < 1 || entry.key > 114 || entry.value < 1 || entry.value > 286)) {
      throw ArgumentError('Choose valid Surahs for the offline translation check.');
    }
    try {
      final bytes = await _reader('assets/quran_pages/quran_page_insights.json', maxImageBytes);
      if (bytes == null || bytes.isEmpty) throw const FormatException('Missing local translations.');
      return await compute(_translationRows, (utf8.decode(bytes), chapterVerseCounts));
    } catch (_) {
      return [for (final chapter in chapterVerseCounts.keys) for (final language in ['en', 'ur'])
        ReaderOfflineAuditRow('translation-$language:$chapter', 'missing')];
    }
  }

  static bool mp3IsComplete(Uint8List data) {
    var offset = 0; var end = data.length; var frames = 0;
    if (end >= 10 && String.fromCharCodes(data.take(3)) == 'ID3') {
      if (data.sublist(6, 10).any((b) => b > 127)) return false;
      offset = 10 + (data[6] << 21 | data[7] << 14 | data[8] << 7 | data[9]);
      if (data[3] == 4 && data[5] & 16 != 0) offset += 10;
    }
    if (end >= 128 && String.fromCharCodes(data.sublist(end - 128, end - 125)) == 'TAG') end -= 128;
    while (offset + 4 <= end) {
      if (data[offset] != 255 || data[offset + 1] & 224 != 224) return false;
      final version = data[offset + 1] >> 3 & 3; final layer = data[offset + 1] >> 1 & 3;
      final rateIndex = data[offset + 2] >> 2 & 3; final bitrateIndex = data[offset + 2] >> 4;
      if (version == 1 || layer != 1 || rateIndex == 3 || bitrateIndex == 0 || bitrateIndex == 15) return false;
      const v1 = [0,32,40,48,56,64,80,96,112,128,160,192,224,256,320];
      const v2 = [0,8,16,24,32,40,48,56,64,80,96,112,128,144,160];
      final rate = [44100,48000,32000][rateIndex] ~/ (version == 3 ? 1 : version == 2 ? 2 : 4);
      final size = ((version == 3 ? 144000 : 72000) * (version == 3 ? v1 : v2)[bitrateIndex] ~/ rate) + (data[offset + 2] >> 1 & 1);
      if (size < 4 || offset + size > end) return false;
      frames++; offset += size;
    }
    return frames > 0 && offset == end;
  }
}

List<ReaderOfflineAuditRow> _translationRows((String, Map<int, int>) input) {
  final payload = jsonDecode(input.$1) as Map<String, dynamic>;
  final verses = <String, Map>{};
  for (final page in payload['pages'] as List) {
    for (final verse in page['verses'] as List) {
      if (verse is Map && input.$2.containsKey(verse['chapterId'])) verses['${verse['verseKey']}'] = verse;
    }
  }
  return [for (final chapter in input.$2.entries) for (final language in ['en', 'ur'])
    ReaderOfflineAuditRow('translation-$language:${chapter.key}',
      List.generate(chapter.value, (index) => verses['${chapter.key}:${index + 1}']?['translation${language == 'en' ? 'En' : 'Ur'}'])
        .every((value) => value is String && value.trim().isNotEmpty) ? 'ready' : 'missing')];
}
