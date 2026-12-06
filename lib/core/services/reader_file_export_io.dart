import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';

Future<String?> importReaderFile() async {
  if (!Platform.isAndroid) return null;
  return const MethodChannel('com.opplexify.quranpakdualpagereader/readerTools')
      .invokeMethod<String>('pickBackup');
}

Future<void> exportReaderFile({
  required String fileName,
  required String contents,
  required String mimeType,
  String? subject,
  String? text,
}) async {
  final directory = await getTemporaryDirectory();
  final file = File('${directory.path}${Platform.pathSeparator}$fileName');
  await file.writeAsString(contents, flush: true);
  await Share.shareXFiles([XFile(file.path, mimeType: mimeType)], subject: subject, text: text);
}

Future<Uint8List?> importReaderPackFile() async {
  if (!Platform.isAndroid) return null;
  final path = await const MethodChannel('com.opplexify.quranpakdualpagereader/readerTools')
      .invokeMethod<String>('pickQuranPack');
  if (path == null) return null;
  final directory = await getTemporaryDirectory();
  final file = File(path);
  if (file.absolute.parent.path != directory.absolute.path ||
      !file.uri.pathSegments.last.startsWith('reader-pack-') || !path.endsWith('.quranpack')) {
    throw const FormatException('Invalid Quran package selection.');
  }
  try {
    final length = await file.length();
    if (length < 10 || length > 192 * 1024 * 1024) throw const FormatException('Quran package must be at most 192 MB.');
    return await file.readAsBytes();
  } finally { if (await file.exists()) await file.delete(); }
}

Future<void> exportReaderPackFile({required String fileName, required Uint8List bytes}) async {
  if (!RegExp(r'^[a-zA-Z0-9_.-]{1,100}\.quranpack$').hasMatch(fileName) || bytes.length > 192 * 1024 * 1024) {
    throw const FormatException('Invalid Quran transfer file.');
  }
  final directory = await getTemporaryDirectory();
  final file = File('${directory.path}${Platform.pathSeparator}$fileName');
  await file.writeAsBytes(bytes, flush: true);
  await Share.shareXFiles([XFile(file.path, mimeType: 'application/octet-stream')],
    subject: 'Quran scan pack', text: 'Import this .quranpack file in Quran Pak 16 Line: Dual Page.');
}

Future<Uint8List?> importReaderScanPhoto({bool camera=false}) async {
  if (!Platform.isAndroid) throw UnsupportedError('Photo import is available on Android and web.');
  return const MethodChannel('com.opplexify.quranpakdualpagereader/readerAssist')
      .invokeMethod<Uint8List>('pickScanPhoto',{'camera':camera});
}
String? consumeReaderTogetherInvite() => null;
