import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

class ReaderHifzHintView extends StatefulWidget {
  const ReaderHifzHintView({super.key,required this.bytes,required this.word,
    required this.line,required this.reveal,this.onMark});
  final Uint8List bytes;
  final Rect word;
  final Rect line;
  final int reveal;
  final ValueChanged<Rect>? onMark;
  @override State<ReaderHifzHintView> createState() => _ReaderHifzHintViewState();
}

class _ReaderHifzHintViewState extends State<ReaderHifzHintView> {
  ui.Image? _image;
  bool _failed=false;
  int _generation=0;
  Offset? _start;
  Rect? _selection;
  @override void initState() { super.initState(); _load(); }
  @override void didUpdateWidget(covariant ReaderHifzHintView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.bytes,widget.bytes)) _load();
  }
  Future<void> _load() async {
    final generation=++_generation;
    try {
      final codec=await ui.instantiateImageCodec(widget.bytes,targetWidth:1400,allowUpscaling:false);
      late final ui.FrameInfo frame;
      try { frame=await codec.getNextFrame(); } finally { codec.dispose(); }
      if (!mounted || generation!=_generation) { frame.image.dispose(); return; }
      setState(() { _image?.dispose(); _image=frame.image; _failed=false; });
    } catch (_) { if(mounted && generation==_generation) setState(()=>_failed=true); }
  }
  Rect _bounds(Size size) {
    final image=_image!;
    final fitted=applyBoxFit(BoxFit.contain,Size(image.width.toDouble(),image.height.toDouble()),size);
    return Alignment.center.inscribe(fitted.destination,Offset.zero & size);
  }
  Offset? _point(Offset point,Size size) {
    final bounds=_bounds(size);
    if (!bounds.contains(point)) return null;
    return Offset((point.dx-bounds.left)/bounds.width,(point.dy-bounds.top)/bounds.height);
  }
  @override void dispose() { _generation++; _image?.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    if(_failed) return const Center(child:Icon(Icons.broken_image_outlined));
    if(_image==null) return const Center(child:CircularProgressIndicator());
    return LayoutBuilder(builder:(context,c) {
      final size=Size(c.maxWidth,c.maxHeight);
      return Semantics(label:'Original Quran scan with personal reveal regions',child:GestureDetector(
        onPanStart:widget.onMark==null?null:(d) { _start=_point(d.localPosition,size); },
        onPanUpdate:widget.onMark==null?null:(d) {
          final end=_point(d.localPosition,size);
          if(_start!=null && end!=null) setState(()=>_selection=Rect.fromPoints(_start!,end));
        },
        onPanEnd:ReaderAnalyticsService.instance.change('reader_hifz_hint_view.on_pan_end', widget.onMark==null?null:(_) {
          final selected=_selection;
          if(selected!=null && selected.width>=.005 && selected.height>=.005) widget.onMark!(selected);
          setState(() { _start=null; _selection=null; });
        }),
        child:CustomPaint(size:size,painter:_HintPainter(_image!,_bounds(size),widget.word,
          widget.line,widget.reveal,widget.onMark!=null,_selection)),
      ));
    });
  }
}

class _HintPainter extends CustomPainter {
  _HintPainter(this.image,this.bounds,this.word,this.line,this.reveal,this.editing,this.selection);
  final ui.Image image;
  final Rect bounds,word,line;
  final int reveal;
  final bool editing;
  final Rect? selection;
  Rect scaled(Rect r) => Rect.fromLTRB(bounds.left+r.left*bounds.width,bounds.top+r.top*bounds.height,
    bounds.left+r.right*bounds.width,bounds.top+r.bottom*bounds.height);
  @override void paint(Canvas canvas,Size size) {
    canvas.drawImageRect(image,Rect.fromLTWH(0,0,image.width.toDouble(),image.height.toDouble()),bounds,Paint());
    if(!editing && reveal<3) {
      final mask=Path()..addRect(bounds);
      final region=reveal==1?word:reveal==2?line:null;
      final path=region==null?mask:Path.combine(PathOperation.difference,mask,Path()..addRect(scaled(region)));
      canvas.drawPath(path,Paint()..color=const Color(0xFF142D25));
    }
    if(editing) {
      final outline=Paint()..style=PaintingStyle.stroke..strokeWidth=2..color=const Color(0xFF07846C);
      canvas.drawRect(scaled(line),outline);
      canvas.drawRect(scaled(word),outline..color=const Color(0xFFB68226));
      if(selection!=null) canvas.drawRect(scaled(selection!),outline..color=Colors.blue);
    }
  }
  @override bool shouldRepaint(covariant _HintPainter old) => old.image!=image || old.bounds!=bounds ||
      old.word!=word || old.line!=line || old.reveal!=reveal || old.editing!=editing || old.selection!=selection;
}
