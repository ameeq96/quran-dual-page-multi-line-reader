import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../../../core/services/quran_study_export.dart';
import 'reader_offline_audit_service.dart';

class ReaderWorksheetService {
  static Future<Uint8List> create({required List<Uint8List> scans,required String instructions,
      String title='Reading worksheet',String checklist='Read carefully\nRevise the page\nAsk a teacher about corrections',
      String correctionLabel='Correction notes',bool Function()? cancelled}) async {
    if (scans.isEmpty || scans.length>12 || instructions.length>1500 || checklist.length>800 || title.length>100 || correctionLabel.length>100) {
      throw const FormatException('Choose 1–12 scans and shorter instructions.');
    }
    final cards=<QuranStudyCard>[];
    void check() { if (cancelled?.call()==true) throw StateError('Cancelled.'); }
    check();
    final recorder=ui.PictureRecorder(); final canvas=Canvas(recorder);
    canvas.drawRect(const Rect.fromLTWH(0,0,1080,1528),Paint()..color=Colors.white);
    double y=64;
    void text(String value,double size) {
      final p=TextPainter(text:TextSpan(text:value,style:TextStyle(color:Colors.black,fontSize:size,height:1.6)),
        textDirection:RegExp(r'[\u0600-\u06ff]').hasMatch(value)?TextDirection.rtl:TextDirection.ltr)..layout(maxWidth:952);
      if (y+p.height>1180) throw const FormatException('Shorten the worksheet instructions.');
      p.paint(canvas,Offset(64,y)); y+=p.height+30;
    }
    text(title,38); text(instructions,26);
    text(checklist.split('\n').where((v)=>v.trim().isNotEmpty).map((v)=>'□  $v').join('\n'),26);
    final label=TextPainter(text:TextSpan(text:correctionLabel,style:const TextStyle(fontSize:24,color:Colors.black)),
      textDirection:RegExp(r'[\u0600-\u06ff]').hasMatch(correctionLabel)?TextDirection.rtl:TextDirection.ltr)..layout(maxWidth:952);
    label.paint(canvas,const Offset(64,1190));
    for (double line=1250;line<1480;line+=62) {
      canvas.drawLine(Offset(64,line),Offset(1016,line),Paint()..color=Colors.grey);
    }
    final picture=recorder.endRecording();
    final instructionImage=await picture.toImage(1080,1528); picture.dispose();
    try { cards.add(await _card(instructionImage)); } finally { instructionImage.dispose(); }
    int totalPixels=0;
    for (final scan in scans) {
      check(); await ReaderOfflineAuditService.verifyImage(scan);
      final size=await ReaderOfflineAuditService.imageSize(scan);
      totalPixels+=size.width*size.height;
      if(size.width>4096 || size.height>8192 || totalPixels>16000000) {
        throw const FormatException('Choose fewer or smaller original scans for this worksheet.');
      }
      final codec=await ui.instantiateImageCodec(scan);
      try {
        final frame=await codec.getNextFrame();
        try { cards.add(await _card(frame.image,original:scan)); } finally { frame.image.dispose(); }
      } finally { codec.dispose(); }
    }
    check(); return QuranStudyExport.pdf(cards);
  }
  static Future<QuranStudyCard> _card(ui.Image image,{Uint8List? original}) async {
    final rgba=(await image.toByteData(format:ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
    final rgb=Uint8List(image.width*image.height*3);
    for (int i=0,j=0;i<rgba.length;i+=4) {
      final a=rgba[i+3]/255;
      for (int c=0;c<3;c++) { rgb[j++]=(rgba[i+c]*a+255*(1-a)).round(); }
    }
    final png=original ?? (await image.toByteData(format:ui.ImageByteFormat.png))!.buffer.asUint8List();
    return QuranStudyCard(png:png,rgb:rgb,width:image.width,height:image.height);
  }
}
