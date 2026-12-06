@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_flutter_app/core/services/browser_file_store.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_offline_audit_service.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_scan_match_service.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_worksheet_service.dart';
import 'reader_scan_match_test.dart' as fixtures;

@JS('globalThis.caches')
external _Caches get _caches;
@JS('globalThis.Response')
external JSFunction get _response;
extension type _Caches(JSObject _) implements JSObject {
  external JSPromise<_Cache> open(JSString name);
  external JSPromise<JSBoolean> delete(JSString name);
}
extension type _Cache(JSObject _) implements JSObject {
  external JSPromise<JSAny?> put(JSString request,JSObject response);
}
final _cacheName='reader-assist-test-${DateTime.now().microsecondsSinceEpoch}';
final _source='assets/quran_assist_test_${DateTime.now().microsecondsSinceEpoch}.png';
void _check(bool condition,String message) { if(!condition) throw StateError(message); }
Future<void> _put(Uint8List bytes,{int status=200}) async {
  final cache=await _caches.open(_cacheName.toJS).toDart;
  final url=Uri.parse(html.document.baseUri!).resolve('assets/$_source').toString();
  await cache.put(url.toJS,_response.callAsConstructor<JSObject>(bytes.toJS,{'status':status}.jsify())).toDart;
}
bool _same(Uint8List? actual,Uint8List expected)=>actual!=null && actual.length==expected.length &&
  List.generate(expected.length,(i)=>actual[i]==expected[i]).every((v)=>v);
Map<String,Future<void> Function()> _cases()=>{
  'Cached bytes and size guards':() async {
    final store=BrowserFileStore.instance;
    _check(await store.readCacheOnlyBytes(_source)==null,'Uncached data must not be fetched.');
    final bytes=Uint8List.fromList([0,1,255,3,4]);await _put(bytes);
    _check(_same(await store.readCacheOnlyBytes(_source),bytes),'Cached bytes changed.');
    _check(await store.readCacheOnlyBytes(_source,maxBytes:2)==null,'Oversize cache entry was accepted.');
    _check(await store.readCacheOnlyBytes(_source,maxBytes:0)==null,'Invalid bound was accepted.');
    _check(await store.readCacheOnlyBytes('https://other.test/scan.png')==null,'Remote source was accepted.');
    await _put(Uint8List(0));_check(await store.readCacheOnlyBytes(_source)==null,'Empty bytes were accepted.');
    await _put(bytes,status:404);_check(await store.readCacheOnlyBytes(_source)==null,'Failed response was accepted.');
  },
  'Cached scan identity, matching and PDF':() async {
    final original=await fixtures.image();await _put(original);
    final bytes=await BrowserFileStore.instance.readCacheOnlyBytes(_source);
    _check(_same(bytes,original),'Original scan bytes changed.');
    _check(ReaderOfflineAuditService.digest(bytes!)==ReaderOfflineAuditService.digest(original),'Scan identity mismatch.');
    final matches=await ReaderScanMatchService().find(photo:original,pageCount:1,readPage:(_)async=>bytes);
    _check(matches.length==1 && matches.single.page==1 && matches.single.distance<.000001,'Exact scan did not match.');
    final pdf=await ReaderWorksheetService.create(scans:[bytes],instructions:'Read and revise.');
    _check(latin1.decode(pdf.take(8).toList()).startsWith('%PDF-1.4'),'PDF was not produced.');
    _check(latin1.decode(pdf).contains('/Count 2'),'Instructions and scan were not separate pages.');
  },
  'Encoded image sizes and decoder bounds':() async {
    for(final encoded in <String>[
      '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAAgABgDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD0Pxr8WdB8B6zDpeqWmpTTy263CtaxoyhSzLg7nU5yh7elc3/w0d4P/wCgbrn/AH4h/wDjtcB+0d/yUPT/APsFR/8Ao2WvH6APs/wL8R9H+IH2/wDsm2vofsPl+Z9rRFzv3YxtZv7h647UV5f+zL/zNP8A26f+1qKAMD9o7/koen/9gqP/ANGy14/X3XqXhrQdZuFuNU0TTb6dUCLJdWqSsFyTgFgTjJJx7mqf/CCeD/8AoVND/wDBdD/8TQB4/wDsy/8AM0/9un/taivcNM0LR9E83+ydKsbDzseZ9kt0i34zjO0DOMnr6migD//Z',
      'UklGRi4AAABXRUJQVlA4TCIAAAAvF8AHAA8w//M///MfeCALBunL3zSDASQQ0f8AADQ7AgAA',
      'UklGRmIAAABXRUJQVlA4IFYAAABQBACdASoYACAAPm0yk0WkI6GYBABABsS0gAAt+L+Q8zMVDEejZynEnKIAAP7+L63UZ+HI/+Gv/Lw9NyR4N2KDXWiFBI9DNbKXMFHpHSXoBmSIOQAAAA==',
      'UklGRmgAAABXRUJQVlA4WAoAAAAQAAAAFwAAHwAAQUxQSBsAAAABDzDIERGCLBhkBvmb9gWQQET/AwDQ5QgAAAAAVlA4ICYAAADQAgCdASoYACAAPm00lkekIyIhKAgAgA2JaQAAPaOgAP77nMAAAA==',
    ]) {
      final bytes=base64Decode(encoded);final size=await ReaderOfflineAuditService.imageSize(bytes);
      _check(size.width==24 && size.height==32,'Incorrect JPEG/WebP dimensions.');
      await ReaderOfflineAuditService.verifyImage(bytes);
    }
    final oversized=await fixtures.image();
    ByteData.sublistView(oversized).setUint32(16,100000);
    ByteData.sublistView(oversized).setUint32(20,100000);
    var rejected=false;try { await ReaderOfflineAuditService.imageSize(oversized); } on FormatException { rejected=true; }
    _check(rejected,'Oversized encoded image was accepted.');
  },
  'Photo FileReader byte type':() async {
    final original=Uint8List.fromList([1,2,3,255]);
    final reader=html.FileReader();final done=reader.onLoadEnd.first;
    reader.readAsArrayBuffer(html.Blob([original]));await done;
    _check(reader.result is Uint8List,'Photo result is not Uint8List.');
    _check(_same(reader.result as Uint8List,original),'Photo bytes changed.');
  },
};
Future<void> _cleanup() async { await _caches.delete(_cacheName.toJS).toDart; }
void main() {
  if(const bool.fromEnvironment('ASSIST_BROWSER_PROBE')) {
    WidgetsFlutterBinding.ensureInitialized();runApp(const MaterialApp(home:_BrowserProbe()));return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDownAll(_cleanup);
  for(final entry in _cases().entries) { test(entry.key,entry.value); }
}
class _BrowserProbe extends StatefulWidget {
  const _BrowserProbe();
  @override State<_BrowserProbe> createState()=>_BrowserProbeState();
}
class _BrowserProbeState extends State<_BrowserProbe> {
  final _results=<String>[];
  bool _done=false;
  @override void initState() { super.initState(); unawaited(_run()); }
  Future<void> _run() async {
    try {
      for(final entry in _cases().entries) {
        try { await entry.value().timeout(const Duration(seconds:30));if(mounted) setState(()=>_results.add('PASS: ${entry.key}')); }
        catch(error) { if(mounted) setState(()=>_results.add('FAIL: ${entry.key}: $error')); }
      }
    } finally { await _cleanup();if(mounted) setState(()=>_done=true); }
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Local browser regression checks')),
    body:ListView(padding:const EdgeInsets.all(24),children:[
      for(final result in _results) Padding(padding:const EdgeInsets.only(bottom:20),child:SelectableText(result)),
      Text(_done?'CHECKS FINISHED':'CHECKS RUNNING'),
    ]));
}
