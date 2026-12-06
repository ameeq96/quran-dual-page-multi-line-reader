import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import '../widgets/reader_voice_assistant.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../../app/reader_localization.dart';
import '../../../../core/storage/reader_profile_store.dart';
import '../../data/services/reader_offline_audit_service.dart';
import '../../data/services/reader_together_service.dart';
import '../controllers/quran_reader_controller.dart';
import 'quran_reader_screen.dart';

class ReaderTogetherScreen extends StatefulWidget {
  const ReaderTogetherScreen({super.key,required this.controller,this.invitation});
  final QuranReaderController controller; final String? invitation;
  @override State<ReaderTogetherScreen> createState()=>_ReaderTogetherScreenState();
}
class _ReaderTogetherScreenState extends State<ReaderTogetherScreen> with WidgetsBindingObserver {
  ReaderTogetherService? _service;
  late final _invitation=TextEditingController(text:widget.invitation??'');
  final _profile=ReaderProfileStore.instance.activeId;
  final _audit=ReaderOfflineAuditService();
  Timer? _timer;
  bool _busy=false,_syncing=false,_active=false,_paused=false,_consent=false,_foreground=true;
  String? _status;
  int _generation=0;
  String _t(String text)=>tr(context,text);
  bool get _valid=>mounted && ReaderProfileStore.instance.activeId==_profile;
  @override void initState() {
    super.initState();
    try { _service=ReaderTogetherService(baseUrl:widget.controller.adminSyncBaseUrl); }
    catch(_) { _status='A secure reading-session server is required.'; }
    WidgetsBinding.instance.addObserver(this); ReaderProfileStore.instance.addListener(_profileChanged);
  }
  void _profileChanged() { if(!_valid) { _paused=true; _timer?.cancel(); if(_service!=null) unawaited(_service!.leave().catchError((Object _) {})); if(mounted) setState(()=>_status='Profile changed. Leave this session.'); } }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground=state==AppLifecycleState.resumed;
    if(!_foreground && _active) { _generation++; setState(()=>_paused=true); }
  }
  Future<ReaderTogetherPage> _page() async {
    final controller=widget.controller; final edition=controller.settings.mushafEdition;
    final page=controller.currentPageNumber;
    final source=controller.scanPageForEdition(page,edition).assetPath;
    final bytes=source==null?null:await _audit.localBytes(source);
    if(bytes==null) throw const FormatException('Download this scan edition before using these tools.');
    final digest=ReaderOfflineAuditService.digest(bytes);
    return ReaderTogetherPage(edition:edition.key,page:page,pageCount:controller.scanPageCountForEdition(edition),digest:digest);
  }
  Future<void> _apply(Map<String,dynamic> data,int generation) async {
    if(!_valid || _paused || generation!=_generation) return;
    if(data['hostPresent']!=true) throw const FormatException('Host is away. Following is paused.');
    final page=ReaderTogetherPage.fromJson(data['state']);
    final controller=widget.controller;
    final edition=controller.availableImageEditions.where((e)=>e.key==page.edition).firstOrNull;
    if(edition==null || controller.scanPageCountForEdition(edition)!=page.pageCount) throw const FormatException('The host uses a different scan edition. Download that edition first.');
    final source=controller.scanPageForEdition(page.page,edition).assetPath;
    final bytes=source==null?null:await _audit.localBytes(source);
    if(bytes==null || ReaderOfflineAuditService.digest(bytes)!=page.digest) throw const FormatException('The shared scan is missing or different. Following is paused.');
    if(!_valid || _paused || generation!=_generation || !_foreground) return;
    if(controller.settings.mushafEdition!=edition) await controller.selectMushafEdition(edition);
    if(!_valid || _paused || generation!=_generation) return;
    if(controller.currentPageNumber!=page.page) await controller.jumpToPage(page.page);
  }
  Future<void> _start(bool host) async {
    if(_busy || !_valid || _service==null || (!host && !_consent)) return;
    setState(()=>_busy=true);
    try {
      _paused=false; final generation=++_generation;
      final data=host?await _service!.create(await _page()):await _service!.join(_invitation.text);
      if(!_valid) { await _service!.leave(); return; }
      if(!host) await _apply(data,generation);
      if(!_valid) return;
      setState(()=>_active=true);
      _timer=Timer.periodic(const Duration(seconds:4),(_)=>unawaited(_tick()));
    } catch(error) {
      // If joining succeeded but the scan differs, retain the session with following paused.
      if(_service!.roomId!=null && _valid) { _active=true; _paused=true; _timer=Timer.periodic(const Duration(seconds:4),(_)=>unawaited(_tick())); }
      if(mounted) setState(()=>_status=error is FormatException?error.message:'Reading session unavailable. Try again later.');
    } finally { if(mounted) setState(()=>_busy=false); }
  }
  Future<void> _tick() async {
    if(_busy || _syncing || !_active || !_valid || !_foreground || _paused || _service==null) return;
    _syncing=true; final generation=_generation;
    try {
      if(_service!.host) {
        final page=await _page();
        if(!_valid || generation!=_generation || _paused) return;
        await _service!.publish(page);
      } else { await _apply(await _service!.poll(),generation); }
      if(_valid && generation==_generation && _active) setState(()=>_status=null);
    } catch(error) { if(_valid && generation==_generation && _active) setState(() { _paused=true; _status=error is FormatException?error.message:'Connection lost. Following is paused.'; }); }
    finally { _syncing=false; }
  }
  Future<void> _leave() async {
    _timer?.cancel(); _generation++;
    setState(() { _active=false; _busy=true; });
    try { await _service?.leave(); } catch(_) { if(mounted) setState(()=>_status='Session disconnected. It will expire automatically.'); }
    finally { if(mounted) setState(()=>_busy=false); }
  }
  Future<void> _qr() async {
    final url=_service!.inviteUrl;
    await showDialog<void>(context:context,builder:(context)=>AlertDialog(title:Text(_t('Private invitation')),
      content:SizedBox(width:280,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        ColoredBox(color:Colors.white,child:QrImageView(data:url,size:240)),
        Text(_t('Anyone with this invitation can join. It expires after 30 minutes.')),
        SelectableText(url),
      ]))),actions:[TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_together_screen.on_pressed', ()=>Clipboard.setData(ClipboardData(text:url))),child:Text(_t('Copy link'))),
        TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_together_screen.on_pressed_2', ()=>Navigator.pop(context)),child:Text(_t('Close')))]));
  }
  @override void dispose() {
    _timer?.cancel(); _generation++; WidgetsBinding.instance.removeObserver(this);
    ReaderProfileStore.instance.removeListener(_profileChanged); _invitation.dispose();
    final service=_service;
    if(service!=null) unawaited(service.leave().catchError((Object _) {}).whenComplete(service.dispose));
    super.dispose();
  }
  @override Widget build(BuildContext context) {
    if(_active) return ReaderAnalyticsScreen(name: 'reader_together', child: PopScope(canPop:false,onPopInvokedWithResult:(didPop,_) async { if(!didPop) await _leave(); },
      child:Scaffold(body:SafeArea(child:Column(children:[
        Material(child:Padding(padding:const EdgeInsets.symmetric(horizontal:8),child:Wrap(crossAxisAlignment:WrapCrossAlignment.center,spacing:4,children:[
          Text(_t(_service!.host?'Hosting reading session':'Following host')),
          if(_service!.host) IconButton(tooltip:_t('Private invitation'),onPressed:ReaderAnalyticsService.instance.action('reader_together_screen.on_pressed_3', _qr),icon:const Icon(Icons.qr_code)),
          TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_together_screen.on_pressed_4', !_valid?null:()=>setState(() { _paused=!_paused; _generation++; if(!_paused) unawaited(_tick()); })),child:Text(_t(_paused?'Resume':'Pause'))),
          TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_together_screen.on_pressed_5', _leave),child:Text(_t('Leave session'))),
        ]))),
        if(_paused || _status!=null) Padding(padding:const EdgeInsets.all(8),child:Text(_t(_status??'Following is paused.'))),
        Expanded(child:QuranReaderScreen(controller:widget.controller)),
      ])))));
    return Scaffold(appBar:AppBar(title:Text(_t('Read together')),actions:const[ReaderVoiceControlButton()]),body:ListView(padding:const EdgeInsets.all(20),children:[
      Text(_t('Private, account-free page following. Only the edition and scan page are shared; your notes and audio stay private.')),
      const SizedBox(height:16),FilledButton.icon(onPressed:ReaderAnalyticsService.instance.action('reader_together_screen.start', _busy||_service==null?null:()=>_start(true)),icon:const Icon(Icons.group_add_outlined),label:Text(_t('Host a reading session'))),
      const Divider(height:40),TextField(controller:_invitation,maxLength:1500,decoration:InputDecoration(labelText:_t('Private invitation'),border:const OutlineInputBorder())),
      CheckboxListTile(contentPadding:EdgeInsets.zero,value:_consent,onChanged:ReaderAnalyticsService.instance.change('reader_together_screen.on_changed', _busy?null:(v)=>setState(()=>_consent=v??false)),title:Text(_t('Allow this host to change my reader page. I can pause or leave anytime.'))),
      FilledButton(onPressed:ReaderAnalyticsService.instance.action('reader_together_screen.start_2', _busy||!_consent||_service==null?null:()=>_start(false)),child:Text(_t('Join session'))),
      if(_busy) const LinearProgressIndicator(),if(_status!=null) Padding(padding:const EdgeInsets.only(top:16),child:Text(_t(_status!))),
    ]));
  }
}
