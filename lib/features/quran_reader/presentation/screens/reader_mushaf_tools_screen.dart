import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import '../widgets/reader_voice_assistant.dart';
import 'dart:typed_data';
import 'reader_together_screen.dart';
import 'reader_scan_match_screen.dart';
import 'reader_practice_screen.dart';
import 'reader_personal_learning_screen.dart';

import 'package:flutter/material.dart';

import '../../../../app/app_theme.dart';
import '../../../../app/reader_localization.dart';
import '../../../../core/services/reader_file_export.dart';
import '../../../../core/storage/reader_profile_store.dart';
import '../../data/services/reader_companion_store.dart';
import '../../data/services/reader_mushaf_tools_service.dart';
import '../../data/services/reader_offline_audit_service.dart';
import '../../data/services/reader_pack_transfer_service.dart';
import '../../data/services/quran_study_data_source.dart';
import '../../domain/models/reader_settings.dart';
import '../controllers/quran_reader_controller.dart';
import '../widgets/reader_searchable_dropdown.dart';

class ReaderMushafToolsScreen extends StatefulWidget {
  const ReaderMushafToolsScreen({super.key, required this.controller});
  final QuranReaderController controller;
  @override
  State<ReaderMushafToolsScreen> createState() => _ReaderMushafToolsScreenState();
}

class _ReaderMushafToolsScreenState extends State<ReaderMushafToolsScreen> {
  late final _tools = ReaderMushafToolsService(profileId: ReaderProfileStore.instance.activeId);
  late final _travel = ReaderCompanionStore(profileId: _tools.profileId);
  late final Future<void> _loading = _initialize();
  final _audit = ReaderOfflineAuditService();
  final _study = QuranStudyDataSource();
  late final _page = TextEditingController(text: '${widget.controller.currentPageNumber}');
  late MushafEdition _edition = widget.controller.settings.mushafEdition;
  int? _reciter;
  bool _audio = false;
  bool _busy = false;
  bool _stop = false;
  String? _status;
  ReaderOfflineAuditReport? _report;
  Uint8List? _prepared;
  String? _preparedName;
  String _t(String value) => tr(context, value);
  bool get _active => mounted && _tools.profileId == ReaderProfileStore.instance.activeId;
  bool get _cancelled => !_active || _stop;
  int get _number => int.tryParse(_digits(_page.text)) ?? 0;
  int get _count => widget.controller.scanPageCountForEdition(_edition);
  static String _digits(String value) {
    const arabic = '٠١٢٣٤٥٦٧٨٩'; const urdu = '۰۱۲۳۴۵۶۷۸۹';
    return value.split('').map((c) => arabic.contains(c) ? '${arabic.indexOf(c)}'
      : urdu.contains(c) ? '${urdu.indexOf(c)}' : c).join().trim();
  }
  Future<void> _initialize() async {
    await _tools.load(); await _travel.load();
    _reciter = widget.controller.audioState.selectedReciter?.id ??
      (widget.controller.reciters.isEmpty ? null : widget.controller.reciters.first.id);
  }
  void _message(String value) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_t(value)))); }
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    if (!_active) { _message('Profile changed. Reopen reading tools.'); return; }
    setState(() { _busy = true; _stop = false; });
    try { await action(); }
    catch (error) { _message(error is FormatException ? error.message : 'Unable to complete this action. Your saved data is kept.'); }
    finally { if (mounted) setState(() { _busy = false; _status = null; }); }
  }
  void _progress(int done, int total) { if (mounted) setState(() => _status = '$done / $total'); }
  Future<Map<String, String>?> _fields(String title, Map<String, String> initial, {Set<String> numeric = const {}}) async {
    final inputs = {for (final e in initial.entries) e.key: TextEditingController(text:e.value)};
    try {
      return await showDialog<Map<String,String>>(context:context,builder:(context) => AlertDialog(
        title:Text(_t(title)),content:SizedBox(width:340,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,
          children:[for (final e in inputs.entries) Padding(padding:const EdgeInsets.only(bottom:12),child:TextField(
            controller:e.value,keyboardType:numeric.contains(e.key) ? TextInputType.number : TextInputType.text,
            maxLength:e.key == 'Note' ? 200 : e.key == 'Publisher (optional)' ? 100 : 60,
            decoration:InputDecoration(labelText:_t(e.key),border:const OutlineInputBorder())))]))),
        actions:[TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.on_pressed', ()=>Navigator.pop(context)),child:Text(_t('Cancel'))),
          FilledButton(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.on_pressed_2', ()=>Navigator.pop(context,{for (final e in inputs.entries) e.key:e.value.text.trim()})),child:Text(_t('Save')))]));
    } finally { WidgetsBinding.instance.addPostFrameCallback((_) { for (final c in inputs.values) { c.dispose(); } }); }
  }
  Future<bool> _confirm(String title, String body) async => await showDialog<bool>(context:context,builder:(context) => AlertDialog(
    title:Text(_t(title)),content:Text(body),actions:[TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.on_pressed_3', ()=>Navigator.pop(context,false)),child:Text(_t('Cancel'))),
      FilledButton(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.on_pressed_4', ()=>Navigator.pop(context,true)),child:Text(_t('Continue')))])) ?? false;
  Future<Uint8List> _scanBytes(int number, MushafEdition edition) async {
    if (!widget.controller.availableImageEditions.contains(edition) || number < 1 || number > widget.controller.scanPageCountForEdition(edition)) throw const FormatException('Choose an available scan edition and page.');
    final page = widget.controller.scanPageForEdition(number,edition);
    final data = page.assetPath == null ? null : await _audit.localBytes(page.assetPath!);
    if (data == null) throw const FormatException('Download this scan edition before using these tools.');
    await ReaderOfflineAuditService.verifyImage(data); return data;
  }
  Future<void> _preview() => _run(() async {
    final data = await _scanBytes(_number,_edition);
    if (!mounted || !_active) return;
    await showDialog<void>(context:context,builder:(context) => AlertDialog(title:Text('${_t('Scan page')} $_number'),
      content:SizedBox(width:480,height:MediaQuery.sizeOf(context).height*.6,child:Image.memory(data,cacheWidth:960,fit:BoxFit.contain)),
      actions:[TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.on_pressed_5', ()=>Navigator.pop(context)),child:Text(_t('Close')))]));
  });
  Future<void> _saveAnchor() async {
    final edition = _edition; final number = _number; final count = _count;
    final values = await _fields('Save personal Ayah anchor',{'Ayah reference':'1:1'});
    if (values == null || !_active) return;
    final reference = _digits(values['Ayah reference']!);
    if (!ReaderCompanionStore.validReference(reference)) { _message('Enter a valid Surah:Ayah reference.'); return; }
    await _run(() async {
      final data = await _scanBytes(number,edition);
      await _tools.saveAnchor(edition:edition.storageValue,reference:reference,page:number,pageCount:count,
        sha256:ReaderOfflineAuditService.digest(data));
      _message('Personal page anchor saved.');
    });
  }
  Future<void> _openAnchor(Map<String,dynamic> anchor) => _run(() async {
    MushafEdition? edition;
    for (final value in widget.controller.availableImageEditions) { if (value.storageValue == anchor['edition']) edition = value; }
    if (edition == null || widget.controller.scanPageCountForEdition(edition) != anchor['pageCount']) {
      throw const FormatException('This personal scan anchor is no longer valid.');
    }
    final data = await _scanBytes(anchor['page'],edition);
    if (ReaderOfflineAuditService.digest(data) != anchor['sha256']) throw const FormatException('The scan changed. Confirm and save a new anchor.');
    if (_cancelled) return;
    await widget.controller.selectMushafEdition(edition); await widget.controller.jumpToPage(anchor['page']);
    if (mounted) Navigator.pop(context);
  });
  Future<void> _savePrint({Map<String,dynamic>? existing}) async {
    final edition = _edition; final number = _number;
    final values = await _fields('Match my printed Mushaf',{'Profile name':existing?['name'] ?? '',
      'Publisher (optional)':existing?['publisher'] ?? '', 'Printed page':'$number'},numeric:{'Printed page'});
    if (values == null || !_active) return;
    await _run(() async {
      await _scanBytes(number,edition);
      final printed = int.tryParse(_digits(values['Printed page']!));
      if (printed == null || printed < 1 || printed > 10000) throw const FormatException('Enter a valid page number.');
      final samples = <int,int>{if (existing != null) for (final e in (existing['samples'] as Map).entries) int.parse(e.key):e.value,number:printed};
      await _tools.savePrintedProfile(id:existing?['id'],name:values['Profile name']!,edition:edition.storageValue,
        publisher:values['Publisher (optional)']!,samples:samples);
      _message('Printed page reference saved.');
    });
  }
  Widget _mushaf() => _pageView([
    for (final entry in <(String,IconData,Widget)>[
      ('Personal learning',Icons.school_outlined,ReaderPersonalLearningScreen(controller:widget.controller)),
      ('Read together',Icons.groups_outlined,ReaderTogetherScreen(controller:widget.controller)),
      ('Find my printed page',Icons.document_scanner_outlined,ReaderScanMatchScreen(controller:widget.controller,edition:_edition)),
      ('Personal practice',Icons.assignment_outlined,ReaderPracticeScreen(controller:widget.controller,edition:_edition,initialPage:_number)),
    ]) Padding(padding:const EdgeInsets.only(bottom:12),child:Card(child:ListTile(
      leading:Icon(entry.$2),title:Text(_t(entry.$1)),trailing:const Icon(Icons.chevron_right),
      onTap:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.on_tap', _busy?null:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>entry.$3)))))),
    const Divider(height:28),
    Text(_t('Personal scan anchors'),style:Theme.of(context).textTheme.titleLarge),
    Text(_t('Save an Ayah only after checking it on this scan. Edition switching stays on that Ayah only when both personal anchors and scan checksums match.')),
    const SizedBox(height:12),TextField(controller:_page,keyboardType:TextInputType.number,maxLength:5,
      decoration:InputDecoration(labelText:_t('Scan page'),helperText:'1 - $_count',border:const OutlineInputBorder()),
      onChanged:ReaderAnalyticsService.instance.change('reader_mushaf_tools_screen.on_changed', (_)=>setState((){}))),
    Wrap(spacing:8,runSpacing:8,children:[
      OutlinedButton.icon(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.on_pressed_6', _busy || _number < 1 || _number > _count ? null : _preview),icon:const Icon(Icons.preview_outlined),label:Text(_t('Preview scan'))),
      FilledButton(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.save_anchor', _busy || _number < 1 || _number > _count ? null : _saveAnchor),child:Text(_t('Save personal Ayah anchor'))),
    ]),
    const SizedBox(height:12),
    for (final a in _tools.anchors.where((a)=>a['edition']==_edition.storageValue)) Card(child:ListTile(
      title:Text('${a['reference']}'),subtitle:Text('${_t('Scan page')} ${a['page']}'),
      onTap:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.open_anchor', _busy ? null : ()=>_openAnchor(a)),trailing:IconButton(tooltip:_t('Remove'),icon:const Icon(Icons.delete_outline),
        onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.run', _busy ? null : () async { if (await _confirm('Remove personal anchor?',a['reference']) && mounted) await _run(()=>_tools.removeAnchor(a['edition'],a['reference'])); })))),
    const Divider(height:32),
    Text(_t('My printed Mushaf'),style:Theme.of(context).textTheme.titleLarge),
    Text(_t('Names and publisher details are entered by you. Only the page references you save are matched; no page offset or publisher verification is inferred.')),
    const SizedBox(height:12),FilledButton.tonal(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.save_print', _busy || _number < 1 || _number > _count ? null : ()=>_savePrint()),child:Text(_t('Match my printed Mushaf'))),
    for (final p in _tools.printedProfiles.where((p)=>p['edition']==_edition.storageValue)) Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[Text(p['name'],style:Theme.of(context).textTheme.titleMedium),
        if ((p['publisher'] as String).isNotEmpty) Text(p['publisher']),
        for (final e in (p['samples'] as Map).entries) Text('${_t('Scan page')} ${e.key}  /  ${_t('Printed page')} ${e.value}'),
        Wrap(spacing:8,runSpacing:8,children:[TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.save_print_2', _busy ? null : ()=>_savePrint(existing:p)),child:Text(_t('Add current page reference'))),
          TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.run_2', _busy ? null : () async { if (await _confirm('Remove printed profile?',p['name']) && mounted) await _run(()=>_tools.removePrintedProfile(p['id'])); }),child:Text(_t('Remove')))]),
      ]))),
  ]);
  Future<void> _addPair() async {
    final values = await _fields('My revision pair',{'First Ayah':'1:1','Second Ayah':'1:2','Note':''});
    if (values == null || !_active) return;
    final a = _digits(values['First Ayah']!); final b = _digits(values['Second Ayah']!);
    await _run(() async { await _study.initialize(); _study.verse(a); _study.verse(b); await _tools.savePair(a,b,note:values['Note']!); });
  }
  Widget _markedArabic(String text, Set<int> marked) {
    final spans = <InlineSpan>[]; var cursor = 0; var word = 0;
    for (final match in RegExp(r'\S+').allMatches(text)) {
      spans.add(TextSpan(text:text.substring(cursor,match.start)));
      spans.add(TextSpan(text:match.group(0),style:marked.contains(word) ? TextStyle(backgroundColor:Theme.of(context).colorScheme.secondaryContainer) : null));
      word++; cursor=match.end;
    }
    spans.add(TextSpan(text:text.substring(cursor)));
    return SelectableText.rich(TextSpan(children:spans),textDirection:TextDirection.rtl,textAlign:TextAlign.right,
      style:Theme.of(context).textTheme.headlineSmall?.copyWith(height:1.9,fontFamilyFallback:AppTheme.sourceArabicFontFallback));
  }
  Future<void> _comparePair(Map<String,dynamic> pair) => _run(() async {
    await _study.initialize(); final a=_study.verse(pair['left']); final b=_study.verse(pair['right']);
    final differences=ReaderMushafToolsService.differingWords(a.arabic,b.arabic);
    if (!mounted || !_active) return;
    await showDialog<void>(context:context,builder:(context)=>AlertDialog(title:Text(_t('My revision pair')),
      content:SizedBox(width:760,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(_t('Highlights show literal word differences in the bundled study text. These are your selected pairs, not an Ustad-reviewed list.')),
        for (final item in [(verse:a,marks:differences.left),(verse:b,marks:differences.right)]) ...[
          const Divider(height:28),Text('${item.verse.chapterName} ${item.verse.reference}',style:Theme.of(context).textTheme.titleMedium),
          _markedArabic(item.verse.arabic,item.marks),const SizedBox(height:12),
          SelectableText(item.verse.english,textDirection:TextDirection.ltr),const SizedBox(height:12),
          SelectableText(item.verse.urdu,textDirection:TextDirection.rtl),
        ],
        const SizedBox(height:12),Text(QuranStudyDataSource.translationNotice,style:Theme.of(context).textTheme.bodySmall),
      ]))),actions:[TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.on_pressed_7', ()=>Navigator.pop(context)),child:Text(_t('Close')))]));
  });
  Widget _pairs() => _pageView([
    Text(_t('My revision pairs'),style:Theme.of(context).textTheme.titleLarge),
    Text(_t('Choose the two Ayahs you want to revise together. The original Arabic and bundled translations stay unchanged.')),
    const SizedBox(height:12),FilledButton.icon(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.add_pair', _busy ? null : _addPair),icon:const Icon(Icons.add),label:Text(_t('Add revision pair'))),
    for (final p in _tools.pairs) Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('${p['left']}  /  ${p['right']}',style:Theme.of(context).textTheme.titleMedium),
      if ((p['note'] as String).isNotEmpty) Text(p['note']),
      Wrap(spacing:8,runSpacing:8,children:[TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.on_pressed_8', _busy ? null : ()=>_comparePair(p)),child:Text(_t('Compare word differences'))),
        for (final reference in [p['left'],p['right']]) Builder(builder:(context) {
          final anchor=_tools.anchorForReference(_edition.storageValue,reference,_count);
          return TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.open_anchor_2', _busy || anchor==null ? null : ()=>_openAnchor(anchor)),child:Text('${_t('Open my scan')} $reference'));
        }),
        IconButton(tooltip:_t('Remove'),onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.run_3', _busy ? null : () async {
          if (await _confirm('Remove revision pair?','${p['left']} / ${p['right']}') && mounted) await _run(()=>_tools.removePair(p['left'],p['right']));
        }),icon:const Icon(Icons.delete_outline)),
      ]),
    ]))),
    Text(_t('Open my scan is available only where you saved a matching personal anchor.')),
  ]);
  Future<void> _checkOffline() => _run(() async {
    final edition=_edition; final count=_count; final reciter=_reciter;
    setState(()=>_report=null);
    final tracks=<({String label,String? source})>[];
    if (_audio && reciter!=null) {
      for (final chapter in _travel.travelChapters) {
        if (_cancelled) return;
        tracks.add((label:'${_t('Audio')} $chapter',source:await widget.controller.audioPracticeService.localFilePathForChapter(reciterId:reciter,chapterId:chapter)));
      }
    }
    final result=await _audit.check(pages:[for(var p=1;p<=count;p++) widget.controller.scanPageForEdition(p,edition)],
      audio:tracks,cancelled:()=>_cancelled,onProgress:_progress);
    if (mounted) setState(()=>_report=result);
  });
  Future<void> _prepareTransfer() => _run(() async {
    setState(() { _prepared=null; _preparedName=null; }); final edition=_edition;
    final data=await widget.controller.prepareScanTransfer(edition,cancelled:()=>_cancelled,onProgress:_progress);
    if (!_cancelled) setState(() { _prepared=data; _preparedName='quran-${edition.storageValue}-${ReaderOfflineAuditService.digest(data).substring(0,10)}.quranpack'; });
  });
  Future<void> _importTransfer() => _run(() async {
    final data=await importReaderPackFile();
    if (data==null || !mounted || _cancelled) return;
    final pack=ReaderPackTransferService.decode(data);
    final body='${_t('Quran edition')}: ${pack.edition}\n${_t('Pages')}: ${pack.logicalPages}\n${_t('Source version')}: ${pack.sourceVersion}\n\n${_t('Importing makes these scans available to the reader. Personal reading data is not included. Check that you trust the sender.')}';
    if (!await _confirm('Import Quran scan pack?',body) || _cancelled) return;
    await widget.controller.importScanTransfer(pack,cancelled:()=>_cancelled,onProgress:_progress);
    if (!_cancelled) { setState(()=>_report=null); _message('Quran scan pack imported.'); }
  });
  Widget _offline() {
    const labels={'ready':'Ready','missing':'Missing','unreadable':'Cannot read file','needs-playback-check':'Manual playback check needed'};
    return _pageView([
      Text(_t('Offline file test'),style:Theme.of(context).textTheme.titleLarge),
      Text(_t('Reads and checks saved scan and audio bytes only. No downloads are started. This checks files, not browser startup or background playback.')),
      SwitchListTile(contentPadding:EdgeInsets.zero,title:Text(_t('Include my Safar audio selection')),value:_audio,onChanged:ReaderAnalyticsService.instance.change('reader_mushaf_tools_screen.on_changed_2', _busy ? null : (v)=>setState(()=>_audio=v))),
      if (_audio) ReaderSearchableDropdown<int>(initialValue:_reciter,isExpanded:true,decoration:InputDecoration(labelText:_t('Qari')),
        items:[for(final q in widget.controller.reciters) DropdownMenuItem(value:q.id,child:Text(q.displayName))],
        onChanged:ReaderAnalyticsService.instance.change('reader_mushaf_tools_screen.on_changed_3', _busy ? null : (v)=>setState(()=>_reciter=v))),
      const SizedBox(height:12),FilledButton.icon(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.on_pressed_9', _busy ? null : _checkOffline),icon:const Icon(Icons.fact_check_outlined),label:Text(_t('Test saved files'))),
      if (_report!=null) ...[
        const SizedBox(height:12),Text(_t(_report!.complete ? 'Selected files passed the offline test.' : _report!.cancelled ? 'Offline test stopped.' : 'Some files need attention.')),
        Text('${_t('Ready')}: ${_report!.rows.where((r)=>r.ready).length} / ${_report!.expected}'),
        for(final row in _report!.rows.where((r)=>!r.ready).take(30)) ListTile(contentPadding:EdgeInsets.zero,
          leading:const Icon(Icons.info_outline),title:Text(RegExp(r'^\d+$').hasMatch(row.label) ? '${_t('Scan page')} ${row.label}' : row.label),
          subtitle:Text(_t(labels[row.status] ?? row.status))),
        if(_report!.rows.where((r)=>!r.ready).length>30) Text(_t('Showing the first 30 files needing attention.')),
      ],
      const Divider(height:32),Text(_t('Share Quran scans offline'),style:Theme.of(context).textTheme.titleLarge),
      Text(_t('Prepare a scan-only pack, then use Android Share or Quick Share where available. On the other phone or website, choose Import. No account or reading data is shared.')),
      const SizedBox(height:12),Wrap(spacing:8,runSpacing:8,children:[
        FilledButton.tonal(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.on_pressed_10', _busy ? null : _prepareTransfer),child:Text(_t('Prepare scan transfer'))),
        OutlinedButton(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.run_4', _busy || _prepared==null ? null : ()=>_run(()=>exportReaderPackFile(fileName:_preparedName!,bytes:_prepared!))),child:Text(_t('Save/share scan pack'))),
        OutlinedButton.icon(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.import_transfer', _busy ? null : _importTransfer),icon:const Icon(Icons.file_open_outlined),label:Text(_t('Import scan pack'))),
      ]),
      if(_prepared!=null) Text('${_t('Scan pack ready')}: ${(_prepared!.length/(1024*1024)).toStringAsFixed(1)} MB'),
      Text(_t('Checksums confirm file integrity; they do not verify the publisher or the sender.')),
    ]);
  }
  Widget _pageView(List<Widget> children) => ListView(padding:const EdgeInsets.all(20),children:children);
  @override
  void dispose() { _stop=true; _prepared=null; _page.dispose(); _tools.dispose(); _travel.dispose(); _study.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => ReaderAnalyticsScreen(name: 'reader_mushaf_tools', child:  DefaultTabController(length:3,child:Scaffold(
    appBar:AppBar(title:Text(_t('Mushaf tools')),actions:const[ReaderVoiceControlButton()],bottom:TabBar(isScrollable:true,tabAlignment:TabAlignment.start,
      tabs:[Tab(text:_t('My Mushaf')),Tab(text:_t('Revision pairs')),Tab(text:_t('Offline & transfer'))])),
    body:FutureBuilder<void>(future:_loading,builder:(context,snapshot) {
      if(snapshot.connectionState!=ConnectionState.done) return const Center(child:CircularProgressIndicator());
      if(snapshot.hasError) return Center(child:Text(_t('Personal Mushaf data could not be read.')));
      return AnimatedBuilder(animation:Listenable.merge([_tools,widget.controller,ReaderProfileStore.instance]),builder:(context,_) {
        if (!_active) return Center(child:Text(_t('Profile changed. Reopen reading tools.')));
        if (!widget.controller.availableImageEditions.contains(_edition)) return Center(child:Text(_t('Choose an available scan edition and page.')));
        return Column(children:[
        Padding(padding:const EdgeInsets.fromLTRB(20,12,20,0),child:ReaderSearchableDropdown<MushafEdition>(initialValue:_edition,isExpanded:true,
          decoration:InputDecoration(labelText:_t('Quran edition')),items:[for(final e in widget.controller.availableImageEditions) DropdownMenuItem(value:e,child:Text(_t(e.label)))],
          onChanged:ReaderAnalyticsService.instance.change('reader_mushaf_tools_screen.on_changed_4', _busy ? null : (value) { if(value!=null) setState(() { _edition=value; _page.text='1'; _report=null; _prepared=null; _preparedName=null; }); }))),
        if(_busy) const LinearProgressIndicator(),
        if(_busy) Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Row(children:[Expanded(child:Text(_status ?? _t('Checking files'))),
          TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_mushaf_tools_screen.on_pressed_11', ()=>setState(()=>_stop=true)),child:Text(_t('Stop')))])),
        const SizedBox(height:8),Expanded(child:ReaderAnalyticsTabs(source: 'reader_mushaf_tools_screen', child: TabBarView(children:[_mushaf(),_pairs(),_offline()]))),
      ]); });
    }))));
}
