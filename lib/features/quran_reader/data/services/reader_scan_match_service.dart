import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'reader_offline_audit_service.dart';

class ReaderScanCandidate {
  const ReaderScanCandidate({required this.page,required this.distance,required this.digest});
  final int page; final double distance; final String digest;
}
class ReaderScanMatchService {
  static const width=48,height=64;
  static Future<List<double>> signature(Uint8List bytes,{ui.Rect crop=const ui.Rect.fromLTWH(0,0,1,1)}) async {
    if (!crop.left.isFinite || !crop.top.isFinite || !crop.right.isFinite || !crop.bottom.isFinite ||
        crop.left<0 || crop.top<0 || crop.right>1 || crop.bottom>1 || crop.width<.2 || crop.height<.2) {
      throw const FormatException('Choose the complete page inside the photo.');
    }
    await ReaderOfflineAuditService.verifyImage(bytes);
    final codec=await ui.instantiateImageCodec(bytes,targetWidth:384,targetHeight:512);
    final frame=await codec.getNextFrame(); codec.dispose();
    try {
      final data=(await frame.image.toByteData(format:ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
      final output=<double>[];
      for (int y=0;y<height;y++) {
        for (int x=0;x<width;x++) {
          final sx=((crop.left+crop.width*(x+.5)/width)*frame.image.width).floor().clamp(0,frame.image.width-1);
          final sy=((crop.top+crop.height*(y+.5)/height)*frame.image.height).floor().clamp(0,frame.image.height-1);
          final i=(sy*frame.image.width+sx)*4;
          output.add((data[i]*.299+data[i+1]*.587+data[i+2]*.114)/255);
        }
      }
      final mean=output.reduce((a,b)=>a+b)/output.length;
      final variance=output.fold<double>(0,(sum,v)=>sum+math.pow(v-mean,2))/output.length;
      if (variance<.0002) throw const FormatException('No clear printed page found. Try a sharp, straight photo.');
      final std=math.sqrt(variance);
      return output.map((v)=>((v-mean)/std).clamp(-3.0,3.0)).toList(growable:false);
    } finally { frame.image.dispose(); }
  }
  static double distance(List<double> a,List<double> b) {
    if (a.length!=width*height || b.length!=a.length || a.any((v)=>!v.isFinite) || b.any((v)=>!v.isFinite)) {
      throw const FormatException('Invalid photo signature.');
    }
    double sum=0;
    for (int i=0;i<a.length;i++) { sum+=(a[i]-b[i]).abs(); }
    return sum/a.length;
  }
  Future<List<ReaderScanCandidate>> find({required Uint8List photo,required int pageCount,
      required Future<Uint8List?> Function(int) readPage,
      ui.Rect crop=const ui.Rect.fromLTWH(0,0,1,1),bool Function()? cancelled,
      void Function(int,int)? progress}) async {
    if (pageCount<1 || pageCount>10000) throw const FormatException('Invalid scan edition.');
    final target=await signature(photo,crop:crop); final matches=<ReaderScanCandidate>[];
    for (int page=1;page<=pageCount;page++) {
      if (cancelled?.call()==true) throw StateError('Cancelled.');
      final bytes=await readPage(page);
      if (bytes!=null) {
        try {
          final score=distance(target,await signature(bytes));
          if (score<.85) {
            matches.add(ReaderScanCandidate(page:page,distance:score,digest:ReaderOfflineAuditService.digest(bytes)));
            matches.sort((a,b)=>a.distance.compareTo(b.distance));
            if (matches.length>3) matches.removeLast();
          }
        } on FormatException { /* Invalid or blank pages are not candidates. */ }
      }
      progress?.call(page,pageCount);
      await Future<void>.delayed(Duration.zero);
    }
    if (cancelled?.call()==true) throw StateError('Cancelled.');
    return matches;
  }
}
