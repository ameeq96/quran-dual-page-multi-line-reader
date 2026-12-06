import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import '../widgets/reader_voice_assistant.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../../app/reader_localization.dart';
import '../../../../core/services/reader_file_export.dart';
import '../../../../core/services/quran_study_binary_export.dart';
import '../../../../core/storage/reader_profile_store.dart';
import '../../data/services/reader_practice_store.dart';
import '../../data/services/reader_offline_audit_service.dart';
import '../../data/services/reader_worksheet_service.dart';
import '../controllers/quran_reader_controller.dart';
import '../../domain/models/reader_settings.dart';

class ReaderPracticeScreen extends StatefulWidget {
  const ReaderPracticeScreen({super.key,this.controller,this.initialReference,this.edition,this.initialPage});
  final QuranReaderController? controller; final String? initialReference;
  final MushafEdition? edition; final int? initialPage;
  @override State<ReaderPracticeScreen> createState()=>_ReaderPracticeScreenState();
}
class _ReaderPracticeScreenState extends State<ReaderPracticeScreen> {
  late final _store=ReaderPracticeStore(profileId:ReaderProfileStore.instance.activeId);
  late final _reference=TextEditingController(text:widget.initialReference??'1:1');
  final _goal=TextEditingController();
  final _instructions=TextEditingController();
  late final _first=TextEditingController(text:'${widget.initialPage??widget.controller?.currentPageNumber??1}');
  late final _last=TextEditingController(text:_first.text);
  List<Map<String,dynamic>> _entries=[];
  bool _busy=false,_stop=false;
  String? _message;
  int _messageTab=0;
  String _t(String value)=>tr(context,value);
  bool get _active=>mounted && _store.profileId==ReaderProfileStore.instance.activeId;
  @override void initState() { super.initState(); _run(_load); }
  Future<void> _load() async { final values=await _store.load(); if(_active) setState(()=>_entries=values); }
  Future<void> _run(Future<void> Function() task,{int tab=0}) async {
    if(_busy) return;
    setState(() { _busy=true;_message=null;_messageTab=tab; });
    try { if(!_active) throw const FormatException('Profile changed. Reopen reading tools.'); await task(); }
    catch(error) { if(mounted) setState(()=>_message=error is FormatException?error.message:'Unable to complete this action. Your saved data is kept.'); }
    finally { if(mounted) setState(()=>_busy=false); }
  }
  Future<void> _worksheet() async {
    final controller=widget.controller; if(controller==null) return;
    final first=int.tryParse(ReaderPracticeStore.normalizeReference(_first.text)),last=int.tryParse(ReaderPracticeStore.normalizeReference(_last.text));
    final edition=widget.edition??controller.settings.mushafEdition;
    if(first==null || last==null || first<1 || last<first || last-first>=12 || last>controller.scanPageCountForEdition(edition)) {
      throw const FormatException('Choose 1–12 valid scan pages.');
    }
    _stop=false;
    final scans=<Uint8List>[]; final audit=ReaderOfflineAuditService();
    for(int n=first;n<=last;n++) {
      if(_stop || !_active) return;
      final source=controller.scanPageForEdition(n,edition).assetPath;
      final bytes=source==null?null:await audit.localBytes(source);
      if(bytes==null) throw const FormatException('Download this scan edition before using these tools.');
      if(scans.fold<int>(0,(v,b)=>v+b.length)+bytes.length>48*1024*1024) throw const FormatException('Choose fewer scans for this worksheet.');
      scans.add(bytes);
    }
    final bytes=await ReaderWorksheetService.create(scans:scans,instructions:_instructions.text,
      title:'${_t('Reading worksheet')} · ${_t(edition.label)} · $first–$last',
      correctionLabel:_t('Correction notes'),checklist:'${_t('Read carefully')}\n${_t('Revise the page')}\n${_t('Ask a teacher about corrections')}',cancelled:()=>_stop||!_active);
    if(_stop || !_active) return;
    await exportQuranStudyBytes(fileName:'quran_worksheet.pdf',bytes:bytes,mimeType:'application/pdf');
  }
  Widget _journal()=>ListView(padding:const EdgeInsets.all(20),children:[
    Text(_t('Your own reflections and actions. Stored only in this local profile; this is not a religious ruling.')),
    const SizedBox(height:16),TextField(controller:_reference,maxLength:10,decoration:InputDecoration(labelText:_t('Ayah reference'),hintText:'1:1',border:const OutlineInputBorder())),
    const SizedBox(height:12),TextField(controller:_goal,maxLength:1000,minLines:2,maxLines:5,decoration:InputDecoration(labelText:_t('My personal action'),border:const OutlineInputBorder())),
    const SizedBox(height:12),FilledButton(onPressed:ReaderAnalyticsService.instance.action('reader_practice_screen.run', _busy?null:()=>_run(() async { await _store.add(_reference.text,_goal.text); if(_active) _goal.clear(); await _load(); })),child:Text(_t('Save action'))),
    const SizedBox(height:12),Wrap(spacing:8,runSpacing:8,children:[
      OutlinedButton(onPressed:ReaderAnalyticsService.instance.action('reader_practice_screen.run_2', _busy?null:()=>_run(() async { final raw=await _store.export(); if(_active) await exportReaderFile(fileName:'quran_private_journal.json',contents:raw,mimeType:'application/json'); })),child:Text(_t('Export private journal'))),
      OutlinedButton(onPressed:ReaderAnalyticsService.instance.action('reader_practice_screen.run_3', _busy?null:()=>_run(() async { final raw=await importReaderFile(); if(raw!=null && _active) { await _store.import(raw); await _load(); } })),child:Text(_t('Import journal'))),
    ]),const SizedBox(height:20),
    for(final entry in _entries) Padding(padding:const EdgeInsets.only(bottom:12),child:Card(child:Column(children:[
      CheckboxListTile(value:entry['done'],onChanged:ReaderAnalyticsService.instance.change('reader_practice_screen.run_4', _busy?null:(value)=>_run(() async { await _store.complete(entry['id'],value??false); await _load(); })),
        title:Text(entry['goal']),subtitle:Text(entry['reference'])),
      Align(alignment:AlignmentDirectional.centerEnd,child:TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_practice_screen.run_5', _busy?null:() async {
        final yes=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(title:Text(_t('Remove personal action?')),
          actions:[TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_practice_screen.on_pressed', ()=>Navigator.pop(context,false)),child:Text(_t('Cancel'))),TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_practice_screen.on_pressed_2', ()=>Navigator.pop(context,true)),child:Text(_t('Remove')))]));
        if(yes==true && _active) await _run(() async { await _store.remove(entry['id']); await _load(); });
      }),child:Text(_t('Remove')))),
    ]))),
  ]);
  Widget _worksheets()=>ListView(padding:const EdgeInsets.all(20),children:[
    Text(_t('Original scans stay unchanged. Instructions, a checklist and correction space are on a separate page.')),
    const SizedBox(height:16),if(widget.controller==null) Text(_t('Open Mushaf tools to create a worksheet from your scan edition.')) else ...[
      Text(_t((widget.edition??widget.controller!.settings.mushafEdition).label)),const SizedBox(height:12),
      TextField(controller:_first,keyboardType:TextInputType.number,maxLength:5,decoration:InputDecoration(labelText:_t('First page'),border:const OutlineInputBorder())),
      const SizedBox(height:12),TextField(controller:_last,keyboardType:TextInputType.number,maxLength:5,decoration:InputDecoration(labelText:_t('Last page'),border:const OutlineInputBorder())),
      const SizedBox(height:12),TextField(controller:_instructions,maxLength:1500,minLines:3,maxLines:6,decoration:InputDecoration(labelText:_t('Instructions'),border:const OutlineInputBorder())),
      const SizedBox(height:16),FilledButton.icon(onPressed:ReaderAnalyticsService.instance.action('reader_practice_screen.run_6', _busy?null:()=>_run(_worksheet,tab:1)),icon:const Icon(Icons.picture_as_pdf_outlined),label:Text(_t('Export printable PDF'))),
      if(_busy) TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_practice_screen.on_pressed_3', ()=>setState(()=>_stop=true)),child:Text(_t('Stop'))),
    ],
  ]);
  @override void dispose() { _stop=true; for(final c in [_reference,_goal,_instructions,_first,_last]) { c.dispose(); } super.dispose(); }
  @override Widget build(BuildContext context)=> ReaderAnalyticsScreen(name: 'reader_practice', child: DefaultTabController(length:2,child:Scaffold(
    appBar:AppBar(title:Text(_t('Personal practice')),actions:const[ReaderVoiceControlButton()],bottom:TabBar(tabs:[Tab(text:_t('Action journal')),Tab(text:_t('Worksheets'))])),
    body:Builder(builder:(context) {
      final tabs=DefaultTabController.of(context);
      return AnimatedBuilder(animation:tabs,
        child:Expanded(child:ReaderAnalyticsTabs(source: 'reader_practice_screen', child: TabBarView(children:[_journal(),_worksheets()]))),
        builder:(context,child)=>Column(children:[
          if(_busy) const LinearProgressIndicator(),
          if(_message!=null && tabs.index==_messageTab) Padding(padding:const EdgeInsets.all(12),child:Text(_t(_message!))),
          child!,
        ]));
    }))));
}
