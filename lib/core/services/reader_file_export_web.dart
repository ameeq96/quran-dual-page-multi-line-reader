import 'dart:async';
import 'dart:html' as html;
import 'dart:typed_data';

Future<String?> importReaderFile() async {
  final input = html.FileUploadInputElement()..accept = '.json,application/json,text/plain';
  final completed = Completer<String?>();
  input.onChange.first.then((_) async {
    final files = input.files;
    if (files == null || files.isEmpty) {
      if (!completed.isCompleted) completed.complete(null);
      return;
    }
    if (files.single.size > 4 * 1024 * 1024) {
      completed.completeError(const FormatException('Backup must be at most 4 MB.'));
      return;
    }
    final reader = html.FileReader();
    reader.onLoad.first.then((_) {
      if (!completed.isCompleted) completed.complete(reader.result as String?);
    });
    reader.onError.first.then((_) {
      if (!completed.isCompleted) completed.completeError(StateError('Unable to read backup.'));
    });
    reader.readAsText(files.single);
  });
  input.addEventListener('cancel', (_) {
    if (!completed.isCompleted) completed.complete(null);
  });
  input.click();
  return completed.future;
}

Future<void> exportReaderFile({
  required String fileName,
  required String contents,
  required String mimeType,
  String? subject,
  String? text,
}) async {
  final url = html.Url.createObjectUrlFromBlob(html.Blob([contents], mimeType));
  final anchor = html.AnchorElement(href: url)
    ..download = fileName
    ..style.display = 'none';
  html.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  Timer(const Duration(seconds: 30), () => html.Url.revokeObjectUrl(url));
}

Future<Uint8List?> importReaderPackFile() {
  final input = html.FileUploadInputElement()..accept = '.quranpack,application/octet-stream';
  final completed = Completer<Uint8List?>();
  input.onChange.first.then((_) {
    final files = input.files;
    if (files == null || files.isEmpty) { if (!completed.isCompleted) completed.complete(null); return; }
    if (files.single.size < 10 || files.single.size > 192 * 1024 * 1024) {
      if (!completed.isCompleted) completed.completeError(const FormatException('Quran package must be at most 192 MB.'));
      return;
    }
    final reader = html.FileReader();
    reader.onLoad.first.then((_) { if (!completed.isCompleted) completed.complete(reader.result as Uint8List); });
    reader.onError.first.then((_) { if (!completed.isCompleted) completed.completeError(StateError('Unable to read Quran package.')); });
    reader.readAsArrayBuffer(files.single);
  });
  input.addEventListener('cancel', (_) { if (!completed.isCompleted) completed.complete(null); });
  input.click();
  return completed.future;
}

Future<void> exportReaderPackFile({required String fileName, required Uint8List bytes}) async {
  if (!RegExp(r'^[a-zA-Z0-9_.-]{1,100}\.quranpack$').hasMatch(fileName) || bytes.length > 192 * 1024 * 1024) {
    throw const FormatException('Invalid Quran transfer file.');
  }
  final url = html.Url.createObjectUrlFromBlob(html.Blob([bytes], 'application/octet-stream'));
  final anchor = html.AnchorElement(href:url)..download=fileName..style.display='none';
  html.document.body?.append(anchor); anchor.click(); anchor.remove();
  Timer(const Duration(seconds:30), () => html.Url.revokeObjectUrl(url));
}

Future<Uint8List?> importReaderScanPhoto({bool camera=false}) async {
  final input=html.FileUploadInputElement()..accept='image/*';
  if (camera) input.setAttribute('capture','environment');
  final done=Completer<Uint8List?>();
  input.onChange.first.then((_) async {
    try {
      if (input.files==null || input.files!.isEmpty) { if (!done.isCompleted) done.complete(null); return; }
      final file=input.files!.single;
      if (file.size>12*1024*1024) throw const FormatException('Choose a photo under 12 MB.');
      final reader=html.FileReader();
      reader.onLoad.first.then((_) { if (!done.isCompleted) done.complete(reader.result as Uint8List); });
      reader.onError.first.then((_) { if (!done.isCompleted) done.completeError(const FormatException('Photo could not be read.')); });
      reader.readAsArrayBuffer(file);
    } catch (error) { if (!done.isCompleted) done.completeError(error); }
  });
  input.on['cancel'].first.then((_) { if (!done.isCompleted) done.complete(null); });
  input.click();
  return done.future;
}
String? consumeReaderTogetherInvite() {
  final fragment=Uri.base.fragment;
  if (!fragment.startsWith('together=')) return null;
  html.window.history.replaceState(null,'','${html.window.location.pathname}${html.window.location.search}');
  return Uri.base.replace(fragment:fragment).toString();
}
