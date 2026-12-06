import 'dart:convert';
import 'dart:typed_data';

import 'reader_offline_audit_service.dart';

class ReaderTransferredPack {
  const ReaderTransferredPack({required this.edition, required this.folderName,
    required this.sourceVersion, required this.leading, required this.trailing,
    required this.logicalPages, required this.pages, required this.extensions, required this.sha256});
  final String edition;
  final String folderName;
  final String sourceVersion;
  final int leading;
  final int trailing;
  final int logicalPages;
  final Map<int, Uint8List> pages;
  final Map<int, String> extensions;
  final String sha256;
  String get importedVersion => 'shared_${sha256.substring(0, 20)}';
}

class ReaderPackTransferService {
  static const maxBytes = 192 * 1024 * 1024;
  static const maxHeaderBytes = 1024 * 1024;
  static const _magic = [81, 82, 80, 49];
  static bool _key(Object? value) => value is String && RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$').hasMatch(value);
  static String? imageExtension(Uint8List bytes) {
    if (bytes.length >= 8 && bytes[0] == 137 && String.fromCharCodes(bytes.sublist(1, 4)) == 'PNG') return 'png';
    if (bytes.length >= 3 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255) return 'jpg';
    if (bytes.length >= 12 && String.fromCharCodes(bytes.take(4)) == 'RIFF' && String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') return 'webp';
    return null;
  }
  static void _layout(Map value, List<int> numbers) {
    if (value.keys.toSet().difference({'kind','version','edition','folderName','sourceVersion','leading','trailing','logicalPages','pages'}).isNotEmpty ||
        value['kind'] != 'quran-scan-pack' || value['version'] != 1 || !_key(value['edition']) || !_key(value['folderName']) ||
        value['sourceVersion'] is! String || !RegExp(r'^[a-zA-Z0-9_.-]{1,80}$').hasMatch(value['sourceVersion']) ||
        value['leading'] is! int || value['trailing'] is! int || value['logicalPages'] is! int ||
        value['leading'] < 0 || value['leading'] > 20 || value['trailing'] < 0 || value['trailing'] > 20 ||
        value['logicalPages'] < 1 || value['logicalPages'] > 2500 || numbers.isEmpty || numbers.length > 2540) {
      throw const FormatException('Invalid Quran transfer package.');
    }
    final last = (value['logicalPages'] + value['leading'] + value['trailing']) as int;
    final set = numbers.toSet();
    if (set.length != numbers.length || numbers.any((n) => n < 1 || n > last) || !set.contains(last)) {
      throw const FormatException('Invalid Quran page numbers.');
    }
    for (var p = value['leading'] + 1; p <= last - value['trailing']; p++) {
      if (!set.contains(p)) throw const FormatException('The Quran transfer package has missing reading pages.');
    }
  }
  static Future<Uint8List> encode({required String edition, required String folderName,
    required String sourceVersion, required int leading, required int trailing,
    required int logicalPages, required Map<int, Uint8List> pages,
    bool Function()? cancelled, void Function(int, int)? onProgress}) async {
    final keys = pages.keys.toList()..sort();
    final manifest = <String, dynamic>{'kind':'quran-scan-pack','version':1,'edition':edition,
      'folderName':folderName,'sourceVersion':sourceVersion,'leading':leading,'trailing':trailing,
      'logicalPages':logicalPages,'pages':<Map<String, dynamic>>[]};
    _layout(manifest, keys);
    var total = 0;
    for (var i = 0; i < keys.length; i++) {
      if (cancelled?.call() ?? false) throw StateError('Transfer preparation cancelled.');
      final bytes = pages[keys[i]]!; total += bytes.length;
      if (total > maxBytes - maxHeaderBytes) throw const FormatException('Quran transfer package is too large.');
      final extension = imageExtension(bytes);
      if (extension == null) throw const FormatException('Unsupported scan image.');
      await ReaderOfflineAuditService.verifyImage(bytes);
      (manifest['pages'] as List).add({'number':keys[i],'bytes':bytes.length,'extension':extension,
        'sha256':ReaderOfflineAuditService.digest(bytes)});
      onProgress?.call(i + 1, keys.length); await Future<void>.delayed(Duration.zero);
    }
    final header = utf8.encode(jsonEncode(manifest));
    if (header.length > maxHeaderBytes) throw const FormatException('Quran transfer manifest is too large.');
    final prefix = ByteData(8)..buffer.asUint8List().setRange(0, 4, _magic);
    prefix.setUint32(4, header.length, Endian.little);
    return (BytesBuilder(copy:false)..add(prefix.buffer.asUint8List())..add(header)
      ..addAllForReader(keys.map((key) => pages[key]!))).takeBytes();
  }
  static ReaderTransferredPack decode(Uint8List data) {
    if (data.length < 10 || data.length > maxBytes || List.generate(4, (i) => data[i]).join(',') != _magic.join(',')) {
      throw const FormatException('Choose a valid .quranpack file.');
    }
    final length = ByteData.sublistView(data).getUint32(4, Endian.little);
    if (length < 2 || length > maxHeaderBytes || 8 + length > data.length) throw const FormatException('Invalid Quran transfer manifest.');
    final dynamic value = jsonDecode(utf8.decode(Uint8List.sublistView(data, 8, 8 + length)));
    if (value is! Map || value['pages'] is! List || value['pages'].length > 2540) throw const FormatException('Invalid Quran transfer manifest.');
    final numbers = <int>[]; final pages = <int, Uint8List>{}; final extensions = <int, String>{};
    var offset = 8 + length;
    for (final entry in value['pages']) {
      if (entry is! Map || entry.keys.toSet().difference({'number','bytes','extension','sha256'}).isNotEmpty ||
          entry['number'] is! int || entry['bytes'] is! int || entry['bytes'] < 1 ||
          entry['bytes'] > ReaderOfflineAuditService.maxImageBytes || entry['sha256'] is! String ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(entry['sha256']) || !['jpg','png','webp'].contains(entry['extension'])) {
        throw const FormatException('Invalid Quran page entry.');
      }
      final end = offset + entry['bytes'] as int;
      if (end > data.length) throw const FormatException('Quran transfer file is incomplete.');
      final bytes = Uint8List.sublistView(data, offset, end); offset = end;
      if (ReaderOfflineAuditService.digest(bytes) != entry['sha256'] || imageExtension(bytes) != entry['extension']) {
        throw const FormatException('Quran transfer checksum does not match.');
      }
      final number = entry['number'] as int; numbers.add(number); pages[number] = bytes; extensions[number] = entry['extension'];
    }
    if (offset != data.length) throw const FormatException('Unexpected data in Quran transfer file.');
    _layout(value, numbers);
    return ReaderTransferredPack(edition:value['edition'],folderName:value['folderName'],sourceVersion:value['sourceVersion'],
      leading:value['leading'],trailing:value['trailing'],logicalPages:value['logicalPages'],
      pages:Map.unmodifiable(pages),extensions:Map.unmodifiable(extensions),sha256:ReaderOfflineAuditService.digest(data));
  }
}

extension on BytesBuilder {
  void addAllForReader(Iterable<Uint8List> files) { for (final bytes in files) { add(bytes); } }
}
