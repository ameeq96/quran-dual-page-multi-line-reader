import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import '../widgets/reader_voice_assistant.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../../../app/reader_localization.dart';
import '../../../../core/services/reader_file_export.dart';
import '../../../../core/storage/reader_profile_store.dart';
import '../../data/services/reader_scan_match_service.dart';
import '../../data/services/reader_offline_audit_service.dart';
import '../controllers/quran_reader_controller.dart';
import '../../domain/models/reader_settings.dart';
import 'quran_reader_screen.dart';

class ReaderScanMatchScreen extends StatefulWidget {
  const ReaderScanMatchScreen({super.key,required this.controller,this.edition});
  final QuranReaderController controller;
  final MushafEdition? edition;
  @override State<ReaderScanMatchScreen> createState()=>_ReaderScanMatchScreenState();
}
class _ReaderScanMatchScreenState extends State<ReaderScanMatchScreen> {
  final _profile=ReaderProfileStore.instance.activeId;
  late final _edition=widget.edition??widget.controller.settings.mushafEdition;
  final _audit=ReaderOfflineAuditService();
  Uint8List? _photo;
  double _aspect=.75;
  RangeValues _horizontal=const RangeValues(0,1),_vertical=const RangeValues(0,1);
  bool _busy=false,_stop=false;
  int _progress=0;
  String? _message;
  List<ReaderScanCandidate> _matches=[];
  String _t(String value)=>tr(context,value);
  bool get _active=>mounted && _profile==ReaderProfileStore.instance.activeId;
  ui.Rect get _crop=>ui.Rect.fromLTRB(_horizontal.start,_vertical.start,_horizontal.end,_vertical.end);
  Future<Uint8List?> _page(int page) async {
    final source=widget.controller.scanPageForEdition(page,_edition).assetPath;
    return source==null?null:_audit.localBytes(source);
  }
  Future<void> _pick(bool camera) async {
    if(_busy) return;
    setState(()=>_busy=true);
    try {
      final bytes=await importReaderScanPhoto(camera:camera);
      if(bytes==null || !_active) return;
      await ReaderOfflineAuditService.verifyImage(bytes);
      final size=await ReaderOfflineAuditService.imageSize(bytes);
      if(size.width/size.height<.2 || size.width/size.height>3) throw const FormatException('Choose a photo of one complete page.');
      final codec=await ui.instantiateImageCodec(bytes,targetWidth:480);
      final frame=await codec.getNextFrame();codec.dispose();
      final aspect=frame.image.width/frame.image.height;frame.image.dispose();
      if(_active) setState(() { _photo=bytes; _aspect=aspect; _matches=[]; _message=null; _horizontal=const RangeValues(0,1); _vertical=const RangeValues(0,1); });
    } catch(_) { if(mounted) setState(()=>_message='Photo could not be read. Choose a clear image under 12 MB.'); }
    finally { if(mounted) setState(()=>_busy=false); }
  }
  Future<void> _find() async {
    if(_busy || _photo==null) return;
    setState(() { _busy=true; _stop=false; _progress=0; _matches=[]; _message=null; });
    try {
      final matches=await ReaderScanMatchService().find(photo:_photo!,crop:_crop,
        pageCount:widget.controller.scanPageCountForEdition(_edition),readPage:_page,cancelled:()=>_stop||!_active,
        progress:(done,_) { if(mounted && (done%4==0)) setState(()=>_progress=done); });
      if(_active && !_stop) setState(() { _matches=matches; if(matches.isEmpty) _message='No confident visual match. Try a straight, well-lit photo of the complete page.'; });
    } catch(error) { if(mounted && !_stop) setState(()=>_message=error is FormatException?error.message:'Scan search could not finish. Your photo stays on this device.'); }
    finally { if(mounted) setState(()=>_busy=false); }
  }
  Future<void> _confirm(ReaderScanCandidate candidate) async {
    if(_busy || !_active) return;
    final bytes=await _page(candidate.page);
    if(!mounted || !_active) return;
    if(bytes==null || ReaderOfflineAuditService.digest(bytes)!=candidate.digest) {
      setState(()=>_message='The scan changed. Search again before opening.'); return;
    }
    final yes=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(title:Text('${_t('Possible match')} · ${candidate.page}'),
      content:SizedBox(width:650,child:SingleChildScrollView(child:Column(children:[
        Text(_t('Compare the Arabic and page details yourself. This is a visual suggestion, not a verified Ayah match.')),
        const SizedBox(height:12),Wrap(spacing:12,runSpacing:12,children:[
          SizedBox(width:240,height:340,child:Image.memory(_photo!,cacheWidth:960,fit:BoxFit.contain)),
          SizedBox(width:240,height:340,child:Image.memory(bytes,cacheWidth:960,fit:BoxFit.contain)),
        ]),
      ]))),actions:[TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_scan_match_screen.on_pressed', ()=>Navigator.pop(context,false)),child:Text(_t('Cancel'))),
        FilledButton(onPressed:ReaderAnalyticsService.instance.action('reader_scan_match_screen.on_pressed_2', ()=>Navigator.pop(context,true)),child:Text(_t('This is my page')))]));
    if(yes!=true || !_active) return;
    final latest=await _page(candidate.page);
    if(!_active || latest==null || ReaderOfflineAuditService.digest(latest)!=candidate.digest) return;
    await widget.controller.selectMushafEdition(_edition);
    if(!_active) return;
    await widget.controller.jumpToPage(candidate.page);
    if(mounted) await Navigator.pushReplacement<void,void>(context,MaterialPageRoute(builder:(_)=>QuranReaderScreen(controller:widget.controller)));
  }
  @override void dispose() { _stop=true; _photo=null; super.dispose(); }
  @override Widget build(BuildContext context)=> ReaderAnalyticsScreen(name: 'reader_scan_match', child: Scaffold(appBar:AppBar(title:Text(_t('Find my printed page')),actions:const[ReaderVoiceControlButton()]),body:ListView(padding:const EdgeInsets.all(20),children:[
    Text(_t(_edition.label)),const SizedBox(height:16),Wrap(spacing:8,runSpacing:8,children:[
      OutlinedButton.icon(onPressed:ReaderAnalyticsService.instance.action('reader_scan_match_screen.on_pressed_3', _busy?null:()=>_pick(true)),icon:const Icon(Icons.camera_alt_outlined),label:Text(_t('Camera'))),
      OutlinedButton.icon(onPressed:ReaderAnalyticsService.instance.action('reader_scan_match_screen.on_pressed_4', _busy?null:()=>_pick(false)),icon:const Icon(Icons.photo_library_outlined),label:Text(_t('Gallery'))),
    ]),
    const SizedBox(height:16),
    Text(_t('Take a sharp, straight photo of one complete page. Search uses downloaded scans only; photos are not uploaded. Different printing, perspective or blur may prevent a match.')),
    if(_photo!=null) ...[
      const SizedBox(height:16),ConstrainedBox(constraints:const BoxConstraints(maxHeight:400),child:FittedBox(fit:BoxFit.contain,child:SizedBox(width:300,height:300/_aspect,
        child:Stack(fit:StackFit.expand,children:[Image.memory(_photo!,cacheWidth:960,fit:BoxFit.fill),CustomPaint(painter:_CropPainter(_crop,Theme.of(context).colorScheme.primary))])))),
      Text(_t('Trim photo margins to the page')),
      RangeSlider(values:_horizontal,min:0,max:1,onChanged:ReaderAnalyticsService.instance.change('reader_scan_match_screen.on_changed', _busy?null:(v) { if(v.end-v.start>=.2) setState(()=>_horizontal=v); })),
      Text(_t('Top and bottom')),
      RangeSlider(values:_vertical,min:0,max:1,onChanged:ReaderAnalyticsService.instance.change('reader_scan_match_screen.on_changed_2', _busy?null:(v) { if(v.end-v.start>=.2) setState(()=>_vertical=v); })),
      FilledButton(onPressed:ReaderAnalyticsService.instance.action('reader_scan_match_screen.on_pressed_5', _busy?null:_find),child:Text(_t('Search downloaded scans'))),
    ],
    if(_busy) ...[const SizedBox(height:16),const LinearProgressIndicator(),Text('$_progress / ${widget.controller.scanPageCountForEdition(_edition)}'),TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_scan_match_screen.on_pressed_6', ()=>setState(()=>_stop=true)),child:Text(_t('Stop')))],
    if(_message!=null) Padding(padding:const EdgeInsets.symmetric(vertical:16),child:Text(_t(_message!))),
    for(final candidate in _matches) Padding(padding:const EdgeInsets.only(top:12),child:Card(child:ListTile(
      title:Text('${_t('Possible match')} · ${candidate.page}'),subtitle:Text(_t('Check the original scan before opening.')),
      trailing:const Icon(Icons.chevron_right),onTap:ReaderAnalyticsService.instance.action('reader_scan_match_screen.on_tap', _busy?null:()=>_confirm(candidate))))),
  ])));
}
class _CropPainter extends CustomPainter {
  _CropPainter(this.crop,this.color); final Rect crop; final Color color;
  @override void paint(Canvas canvas,Size size) { canvas.drawRect(Rect.fromLTRB(crop.left*size.width,crop.top*size.height,crop.right*size.width,crop.bottom*size.height),Paint()..color=color..style=PaintingStyle.stroke..strokeWidth=3); }
  @override bool shouldRepaint(_CropPainter old)=>old.crop!=crop||old.color!=color;
}
