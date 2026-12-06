import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../../../app/reader_localization.dart';
import '../../data/services/reader_page_pin_store.dart';
import '../../data/services/reader_offline_audit_service.dart';
import 'reader_page_pin_overlay.dart';

class ReaderInterruptionSheet extends StatelessWidget {
  const ReaderInterruptionSheet({super.key,required this.page,this.crop});
  final int page; final Uint8List? crop;
  static Future<Uint8List?> savedMarkerCrop(Uint8List bytes,List<ReaderPagePin> pins) async {
    if(!pins.any((p)=>p.kind==ReaderPagePinKind.readingPosition)) return null;
    if(bytes.length>32*1024*1024) return null;
    final size=await ReaderOfflineAuditService.imageSize(bytes);
    if(size.width*size.height>16000000) return null;
    final codec=await ui.instantiateImageCodec(bytes);
    final frame=await codec.getNextFrame(); codec.dispose(); final image=frame.image;
    try {
      final identity=await fingerprintReaderScan(image);
      final pin=pins.where((p)=>p.kind==ReaderPagePinKind.readingPosition && p.imageIdentity==identity).firstOrNull;
      if(pin==null) return null;
      final bottom=(pin.y+.035).clamp(.12,1.0);
      final top=(bottom-.20).clamp(0.0,1.0);
      final source=Rect.fromLTWH(0,top*image.height,image.width.toDouble(),(bottom-top)*image.height);
      final recorder=ui.PictureRecorder(); final canvas=Canvas(recorder);
      final width=image.width.clamp(1,1200); final height=(width*source.height/source.width).round().clamp(1,1200);
      canvas.drawImageRect(image,source,Rect.fromLTWH(0,0,width.toDouble(),height.toDouble()),Paint());
      final picture=recorder.endRecording(); final snippet=await picture.toImage(width,height); picture.dispose();
      try { return (await snippet.toByteData(format:ui.ImageByteFormat.png))?.buffer.asUint8List(); }
      finally { snippet.dispose(); }
    } finally { image.dispose(); }
  }
  @override Widget build(BuildContext context)=>SafeArea(child:SingleChildScrollView(child:Padding(padding:const EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text(tr(context,'Welcome back'),style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:12),
    Text('${tr(context,'Scan page')} $page'),const SizedBox(height:12),
    if(crop!=null) ...[Text(tr(context,'Around your manually saved reading marker')),const SizedBox(height:8),Image.memory(crop!,fit:BoxFit.contain),const SizedBox(height:12)],
    Text(tr(context,crop==null?'Your last page is ready. Save a reading-position pin to see a scan recap next time.':'This crop is from your original scan. The app does not track which line you actually read.')),
    const SizedBox(height:16),FilledButton(onPressed:ReaderAnalyticsService.instance.action('reader_interruption_sheet.on_pressed', ()=>Navigator.pop(context,true)),child:Text(tr(context,'Continue reading'))),
    TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_interruption_sheet.on_pressed_2', ()=>Navigator.pop(context,false)),child:Text(tr(context,'Close'))),
  ]))));
}
