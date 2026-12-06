import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:my_flutter_app/features/quran_reader/data/services/reader_scan_match_service.dart';
Future<Uint8List> image({bool blank=false,bool other=false}) async {
  final recorder=ui.PictureRecorder(); final canvas=ui.Canvas(recorder);
  canvas.drawRect(const ui.Rect.fromLTWH(0,0,192,256),ui.Paint()..color=const ui.Color(0xffffffff));
  if(!blank) for(int n=0;n<12;n++) {
    canvas.drawRect(ui.Rect.fromLTWH(other?20:10,(n*18+12).toDouble(),other?40:140,(other?n%4+2:5).toDouble()),ui.Paint()..color=const ui.Color(0xff000000));
  }
  final picture=recorder.endRecording(); final image=await picture.toImage(192,256); picture.dispose();
  try { return (await image.toByteData(format:ui.ImageByteFormat.png))!.buffer.asUint8List(); } finally { image.dispose(); }
}
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('identical original scan ranks first and carries source digest',() async {
    final a=await image(),b=await image(other:true);
    final matches=await ReaderScanMatchService().find(photo:a,pageCount:2,readPage:(n)async=>n==1?b:a);
    expect(matches.first.page,2); expect(matches.first.distance,closeTo(0,.000001)); expect(matches.first.digest.length,64);
  });
  test('blank input, invalid crop and invalid feature data are refused',() async {
    await expectLater(ReaderScanMatchService.signature(await image(blank:true)),throwsFormatException);
    await expectLater(ReaderScanMatchService.signature(await image(),crop:const ui.Rect.fromLTWH(-.1,0,1,1)),throwsFormatException);
    expect(()=>ReaderScanMatchService.distance([double.nan],[]),throwsFormatException);
  });
  test('cancel prevents scanning the full pack and missing pages are skipped',() async {
    final a=await image();var count=0;
    await expectLater(ReaderScanMatchService().find(photo:a,pageCount:5,readPage:(n)async{count++;return a;},cancelled:()=>count>=1),throwsStateError);
    expect(count,1);
    expect(await ReaderScanMatchService().find(photo:a,pageCount:2,readPage:(_)async=>null),isEmpty);
  });
}
