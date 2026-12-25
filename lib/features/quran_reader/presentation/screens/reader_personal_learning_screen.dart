import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import '../widgets/reader_voice_assistant.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../app/app_theme.dart';
import '../../../../app/reader_localization.dart';
import '../../../../core/services/reader_recording_store.dart';
import '../../../../core/storage/reader_profile_store.dart';
import '../../data/services/quran_study_data_source.dart';
import '../../data/services/reader_mushaf_tools_service.dart';
import '../../data/services/reader_offline_audit_service.dart';
import '../../data/services/reader_personal_learning_service.dart';
import '../../data/services/reader_practice_store.dart';
import '../../domain/models/reader_settings.dart';
import '../controllers/quran_reader_controller.dart';
import '../widgets/reader_hifz_hint_view.dart';
import '../widgets/reader_searchable_dropdown.dart';

class ReaderPersonalLearningScreen extends StatefulWidget {
  const ReaderPersonalLearningScreen({super.key,required this.controller,this.initialTab=0});
  final QuranReaderController controller;
  final int initialTab;
  @override State<ReaderPersonalLearningScreen> createState()=>_ReaderPersonalLearningScreenState();
}

class _ReaderPersonalLearningScreenState extends State<ReaderPersonalLearningScreen> with WidgetsBindingObserver {
  late final _profile=ReaderProfileStore.instance.activeId;
  late final _learning=ReaderPersonalLearningService(profileId:_profile);
  late final _tools=ReaderMushafToolsService(profileId:_profile);
  late final _recordings=ReaderRecordingStore.forLesson(profileId:_profile);
  final _study=QuranStudyDataSource();
  late final _loading=_load();
  final _samples=TextEditingController();
  final _pages=TextEditingController(text:'2');
  final _seconds=TextEditingController(text:'180');
  final _minutes=TextEditingController(text:'7');
  final _note=TextEditingController();
  final _at=TextEditingController(text:'0');
  late MushafEdition _edition=widget.controller.settings.mushafEdition;
  late MushafEdition _target=widget.controller.settings.mushafEdition;
  late final _page=TextEditingController(text:'${widget.controller.currentPageNumber}');
  String? _message;
  bool _busy=false,_editing=true,_markWord=true;
  int _reveal=0;
  Rect? _word,_line;
  Uint8List? _scan;
  String? _digest;
  ({String edition,int page,int count})? _loadedScan;
  List<({String edition,int matches,int missing})>? _matches;
  String? _quizPrompt,_quizAnswer;
  Map<String,dynamic>? _quizPair;
  bool _showAnswer=false,_rated=false;
  String? _selectedRecording;
  final _compared=<String>{};
  int? _estimatedPages;
  bool _planCalculated=false;
  late bool _large=widget.controller.experienceSettings.largerTextMode;
  late bool _contrast=widget.controller.experienceSettings.highContrastMode;
  late PagePreset _tone=widget.controller.settings.pagePreset;
  bool get _active=>mounted && ReaderProfileStore.instance.activeId==_profile;
  String _t(String value)=>tr(context,value);
  String _digits(String value)=>ReaderPracticeStore.normalizeReference(value);
  int? _integer(String value)=>int.tryParse(_digits(value));
  Future<void> _load() async { await Future.wait([_learning.load(),_tools.load()]); if(_recordings.supported) await _recordings.refresh(); }
  void _profileChanged() { if(ReaderProfileStore.instance.activeId!=_profile) _recordings.stopPlayback(); }
  @override void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); ReaderProfileStore.instance.addListener(_profileChanged); }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if(state!=AppLifecycleState.resumed) _recordings.stopPlayback();
  }
  Future<void> _run(Future<void> Function() action) async {
    if(_busy || !_active) return;
    setState(() { _busy=true;_message=null; });
    try { await action(); }
    catch(error) { if(mounted) setState(()=>_message=error is FormatException?error.message:
      error is ReaderRecordingFailure?error.message:'Unable to complete this action. Your saved data is kept.'); }
    finally { if(mounted) setState(()=>_busy=false); }
  }
  void _say(String value) { if(_active) setState(()=>_message=value); }
  Widget _button(String text,Future<void> Function() action,{bool enabled=true})=>FilledButton.tonal(
    onPressed:ReaderAnalyticsService.instance.action('reader_personal_learning_screen.run', _busy || !enabled?null:()=>_run(action)),child:Text(_t(text)));
  Widget _field(TextEditingController c,String label,{bool multiline=false})=>Padding(
    padding:const EdgeInsets.only(bottom:12),child:TextField(controller:c,enabled:!_busy,maxLength:multiline?500:40,
      minLines:multiline?2:1,maxLines:multiline?5:1,decoration:InputDecoration(labelText:_t(label),border:const OutlineInputBorder())));
  Widget _section(String title,List<Widget> children)=>Padding(padding:const EdgeInsets.only(bottom:16),child:Card(
    child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,
      children:[Text(_t(title),style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:12),...children]))));
  Widget _list(String id,List<Widget> children)=>ListView(key:PageStorageKey('personal-$id'),primary:false,
    padding:const EdgeInsets.all(16),children:children);
  Widget _editionPicker(MushafEdition value,ValueChanged<MushafEdition> onChanged)=>ReaderSearchableDropdown<MushafEdition>(
    initialValue:value,isExpanded:true,decoration:InputDecoration(labelText:_t('Quran edition')),
    items:[for(final e in widget.controller.availableImageEditions) DropdownMenuItem(value:e,child:Text(_t(e.label)))],
    onChanged:ReaderAnalyticsService.instance.change('reader_personal_learning_screen.on_changed', _busy?null:(e) { if(e!=null) onChanged(e); }));

  Widget _mushaf()=>_list('mushaf',[
    _section('Find a familiar Mushaf',[
      Text(_t('Enter Surah starting pages from your printed copy, one per line: 1:1=1. Compared only with your saved personal anchors; this does not verify a publisher.')),
      const SizedBox(height:12),_field(_samples,'Surah starting pages',multiline:true),
      _button('Compare my page samples',() async {
        final samples=<String,int>{};
        for(final row in _digits(_samples.text).split('\n').where((r)=>r.trim().isNotEmpty)) {
          final parts=row.split('=');
          if(parts.length!=2 || _integer(parts[1])==null || samples.containsKey(parts[0].trim())) {
            throw const FormatException('Enter at least two Surah starting pages.');
          }
          samples[parts[0].trim()]=_integer(parts[1])!;
        }
        final results=_tools.matchPrintedSamples(samples,{for(final e in widget.controller.availableImageEditions)
          e.storageValue:widget.controller.scanPageCountForEdition(e)});
        if(_active) setState(()=>_matches=results);
      }),
      if(_matches!=null) ...[
        const SizedBox(height:12),Text(_t(_matches!.isEmpty?'No exact sample match is available. Save checked personal anchors in Mushaf tools first.':'Possible personal matches. Check the original scans before choosing.')),
        for(final m in _matches!) ListTile(contentPadding:EdgeInsets.zero,title:Text(_t(MushafEditionX.fromStorageValue(m.edition).label)),
          subtitle:Text('${_t('Matching samples')}: ${m.matches} · ${_t('Missing samples')}: ${m.missing}')),
      ],
    ]),
    _section('Keep my Ayah when switching',[
      Text(_t('Uses matching personal Ayah anchors and unchanged downloaded scans. Opens the anchored page, not an exact word position. If unavailable, your edition stays unchanged.')),
      const SizedBox(height:12),_editionPicker(_target,(e)=>setState(()=>_target=e)),const SizedBox(height:12),
      _button('Switch at my saved Ayah',() async {
        final changed=await widget.controller.selectMushafEditionAtPersonalAyah(_target);
        _say(changed?'Opened the matching personal Ayah page.':'Exact Ayah match unavailable. Your edition was not changed.');
      },enabled:_target!=widget.controller.settings.mushafEdition),
    ]),
  ]);

  Future<void> _loadScan() async {
    final page=_integer(_page.text),edition=_edition;
    final count=widget.controller.scanPageCountForEdition(edition);
    if(page==null || page<1 || page>count) throw const FormatException('Enter a valid page number.');
    final source=widget.controller.scanPageForEdition(page,edition).assetPath;
    final bytes=source==null?null:await ReaderOfflineAuditService().localBytes(source);
    if(bytes==null) throw const FormatException('Download this scan edition before using these tools.');
    await ReaderOfflineAuditService.verifyImage(bytes);
    final digest=ReaderOfflineAuditService.digest(bytes);
    final hint=_learning.hintFor(edition.storageValue,page,count,digest);
    Rect? rect(dynamic value)=>value==null?null:Rect.fromLTRB((value[0] as num).toDouble(),(value[1] as num).toDouble(),(value[2] as num).toDouble(),(value[3] as num).toDouble());
    if(_active) setState(() { _scan=bytes;_digest=digest;_loadedScan=(edition:edition.storageValue,page:page,count:count);
      _word=rect(hint?['word']);_line=rect(hint?['line']);_editing=hint==null;_reveal=0; });
  }
  List<double> _coords(Rect value)=>[value.left,value.top,value.right,value.bottom];
  Future<void> _saveHint() async {
    final scan=_loadedScan,word=_word,line=_line,digest=_digest;
    if(scan==null || word==null || line==null || digest==null ||
        !ReaderPersonalLearningService.containsRegion(_coords(line),_coords(word))) {
      throw const FormatException('Mark a word inside its line before saving.');
    }
    await _learning.saveHint(edition:scan.edition,page:scan.page,pageCount:scan.count,sha256:digest,word:_coords(word),line:_coords(line));
    if(_active) setState(() { _editing=false;_reveal=0; });
  }
  Future<void> _startQuiz(Map<String,dynamic> pair,{required bool right}) async {
    await _study.initialize();
    final reference=(right?pair['right']:pair['left']) as String;
    final parts=reference.split(':').map(int.parse).toList();
    final verse=_study.verse(reference);
    String? answer;
    try { answer=_study.verse('${parts[0]}:${parts[1]+1}').arabic; } on FormatException { /* End of this Surah. */ }
    if(!_active) return;
    setState(() { _quizPair=pair;_quizPrompt='$reference\n${verse.arabic}';_quizAnswer=answer;_showAnswer=false;_rated=false; });
  }
  Widget _hifz()=>_list('hifz',[
    _section('A hint when you need it',[
      Text(_t('Drag to mark your word and its complete line on the original scan. These are personal marks, not verified word or line mapping.')),
      const SizedBox(height:12),_editionPicker(_edition,(e)=>setState(() { _edition=e;_scan=null;_loadedScan=null; })),
      const SizedBox(height:12),_field(_page,'Scan page'),_button('Load saved scan',_loadScan),
      if(_scan!=null) ...[
        Text('${_t('Scan page')}: ${_loadedScan!.page} · ${_loadedScan!.edition}'),
        if(_editing) Wrap(spacing:8,runSpacing:8,children:[
          ChoiceChip(label:Text(_t('Mark word')),selected:_markWord,onSelected:ReaderAnalyticsService.instance.change('reader_personal_learning_screen.on_selected', _busy?null:(_)=>setState(()=>_markWord=true))),
          ChoiceChip(label:Text(_t('Mark line')),selected:!_markWord,onSelected:ReaderAnalyticsService.instance.change('reader_personal_learning_screen.on_selected_2', _busy?null:(_)=>setState(()=>_markWord=false))),
        ]),const SizedBox(height:12),
        SizedBox(height:MediaQuery.sizeOf(context).height*.58,child:ReaderHifzHintView(bytes:_scan!,
          word:_word??Rect.zero,line:_line??Rect.zero,reveal:_reveal,
          onMark:_editing && !_busy?(r)=>setState(() { if(_markWord) { _word=r; } else { _line=r; } }):null)),
        const SizedBox(height:12),
        if(_editing) _button('Save personal hint',_saveHint) else Wrap(spacing:8,runSpacing:8,children:[
          for(final step in [(0,'Hide page'),(1,'Word hint'),(2,'Line hint'),(3,'Full page')])
            ChoiceChip(label:Text(_t(step.$2)),selected:_reveal==step.$1,onSelected:ReaderAnalyticsService.instance.change('reader_personal_learning_screen.on_selected_3', (_)=>setState(()=>_reveal=step.$1))),
          TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_personal_learning_screen.on_pressed', ()=>setState(()=>_editing=true)),child:Text(_t('Edit marks'))),
        ]),
      ],
    ]),
    _section('Personal confusion test',[
      Text(_t('Choose one of your revision pairs, recall the next Ayah, then reveal it. Rate your own recall; no automatic recitation judgement.')),
      if(_tools.pairs.isEmpty) Text(_t('Add revision pairs in Mushaf tools first.')),
      for(final pair in _tools.pairs) Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('${pair['left']} / ${pair['right']}'),
        for(final review in _learning.reviews.where((r)=>ReaderPersonalLearningService.pairKey(r['left'],r['right'])==ReaderPersonalLearningService.pairKey(pair['left'],pair['right'])))
          Text('${_t('Next revision')}: ${MaterialLocalizations.of(context).formatShortDate(DateTime.parse(review['due']).toLocal())}'),
        Wrap(spacing:8,runSpacing:8,children:[_button('Test first Ayah',()=>_startQuiz(pair,right:false)),_button('Test second Ayah',()=>_startQuiz(pair,right:true))]),
      ])),
      if(_quizPrompt!=null) ...[
        const Divider(height:28),SelectableText(_quizPrompt!,textDirection:TextDirection.rtl,
          style:Theme.of(context).textTheme.headlineSmall?.copyWith(height:1.9,fontFamilyFallback:AppTheme.sourceArabicFontFallback)),
        if(_quizAnswer==null) Text(_t('This is the last Ayah of this Surah. No next-Ayah test is available.')) else ...[
          TextButton(onPressed:ReaderAnalyticsService.instance.action('reader_personal_learning_screen.on_pressed_2', ()=>setState(()=>_showAnswer=true)),child:Text(_t('Reveal next Ayah'))),
          if(_showAnswer) ...[
            SelectableText(_quizAnswer!,textDirection:TextDirection.rtl,style:Theme.of(context).textTheme.headlineSmall?.copyWith(height:1.9,fontFamilyFallback:AppTheme.sourceArabicFontFallback)),
            Wrap(spacing:8,runSpacing:8,children:[for(final rating in [(true,'Remembered'),(false,'Needs revision')])
              _button(rating.$2,() async { final p=_quizPair!; await _learning.ratePair(p['left'],p['right'],remembered:rating.$1); if(_active) setState(()=>_rated=true); },enabled:!_rated)]),
          ],
        ],
      ],
    ]),
  ]);

  Widget _recordingTab()=>_list('recordings',[
    _section('Hear your progress',[
      Text(_t('Recordings stay on this device and profile. Select two with the same non-empty passage label, oldest first. Confirm they cover the same passage; the app cannot verify your voice.')),
      const SizedBox(height:12),
      if(!_recordings.supported) Text(_t('Recordings are unavailable on this device.')) else ...[
        _button('Refresh recordings',_recordings.refresh),
        for(final r in _recordings.recordings) CheckboxListTile(contentPadding:EdgeInsets.zero,
          title:Text(r.label.isEmpty?_t('Practice recording'):r.label),
          subtitle:Text('${r.reference}\n${MaterialLocalizations.of(context).formatShortDate(r.createdAt.toLocal())}'),
          value:_compared.contains(r.id),onChanged:ReaderAnalyticsService.instance.change('reader_personal_learning_screen.on_changed_2', _busy?null:(value)=>setState(() {
            if(value==true && _compared.length<2) { _compared.add(r.id); } else { _compared.remove(r.id); }
          }))),
        _button('Compare same passage',() async {
          final chosen=_recordings.recordings.where((r)=>_compared.contains(r.id)).toList()..sort((a,b)=>a.createdAt.compareTo(b.createdAt));
          if(chosen.length!=2 || !ReaderPersonalLearningService.comparable(chosen[0],chosen[1])) {
            throw const FormatException('Choose two recordings with the same passage label.');
          }
          await _recordings.compare(chosen[0].id,chosen[1].id);
        },enabled:_compared.length==2),
        if(_recordings.playingId!=null) Tooltip(
          message: _t('Stop playback'),
          excludeFromSemantics: true,
          child: IconButton(onPressed:ReaderAnalyticsService.instance.action('reader_personal_learning_screen.on_pressed_3', _recordings.stopPlayback),icon: Icon(Icons.stop_rounded, semanticLabel: _t('Stop playback'))),
        ),
        if(_recordings.errorMessage!=null) Text(_t(_recordings.errorMessage!)),
        if(_recordings.recordings.isEmpty) Text(_t('Save a recording from Voice input to build your practice library.')),
      ],
    ]),
    if(_recordings.recordings.isNotEmpty) _section('Timestamped correction notes',[
      Text(_t('Add your own or your teacher’s note. Notes are not an automatic assessment.')),
      const SizedBox(height:12),ReaderSearchableDropdown<String>(initialValue:_selectedRecording,isExpanded:true,
        decoration:InputDecoration(labelText:_t('Practice recording')),
        items:[for(final r in _recordings.recordings) DropdownMenuItem(value:r.id,child:Text('${r.label} · ${r.reference}'))],
        onChanged:ReaderAnalyticsService.instance.change('reader_personal_learning_screen.on_changed_3', _busy?null:(id)=>setState(()=>_selectedRecording=id))),
      const SizedBox(height:12),_field(_at,'Timestamp in seconds'),_field(_note,'Correction note',multiline:true),
      _button('Save timestamp note',() async {
        final recording=_recordings.recordings.where((r)=>r.id==_selectedRecording).firstOrNull;
        final seconds=double.tryParse(_digits(_at.text));
        if(recording==null || seconds==null || !seconds.isFinite || seconds<0 || seconds*1000>=recording.durationMillis) {
          throw const FormatException('Choose a timestamp inside this recording.');
        }
        await _learning.saveNote(recording,atMillis:(seconds*1000).floor(),text:_note.text);
        if(_active) _note.clear();
      }),
      for(final n in _learning.notes.where((n)=>n['id']==_selectedRecording)) ...[
        if(_recordings.recordings.any((r)=>r.id==n['id'] && r.durationMillis==n['duration'])) ListTile(contentPadding:EdgeInsets.zero,
          title:Text(n['text']),subtitle:Text('${(n['at']/1000).toStringAsFixed(1)} s'),
          trailing:IconButton(tooltip:_t('Play from note'),onPressed:ReaderAnalyticsService.instance.action('reader_personal_learning_screen.run_2', _busy?null:()=>_run(()=>_recordings.playFrom(n['id'],Duration(milliseconds:n['at'])))),icon:const Icon(Icons.play_arrow))),
      ],
    ]),
  ]);

  Widget _reading()=>_list('reading',[
    _section('Fit reading into your time',[
      Text(_t('Time yourself reading a few pages in this edition, then enter the pages and seconds. This is your estimate, not a suggested Quran stopping or waqf point.')),
      const SizedBox(height:12),_field(_pages,'Pages read'),_field(_seconds,'Seconds spent'),
      _button('Save my reading pace',() async {
        await _learning.savePace(widget.controller.settings.mushafEdition.storageValue,pages:_integer(_pages.text)??0,seconds:_integer(_seconds.text)??0);
        if(_active) setState(() { _planCalculated=false;_estimatedPages=null; }); _say('Reading pace saved for this edition.');
      }),const SizedBox(height:12),_field(_minutes,'Minutes available'),
      _button('Estimate reading pages',() async {
        final c=widget.controller;
        final estimate=_learning.pagesForMinutes(c.settings.mushafEdition.storageValue,_integer(_minutes.text)??0,
          remaining:c.scanPageCountForEdition(c.settings.mushafEdition)-c.currentPageNumber+1);
        if(_active) setState(() { _estimatedPages=estimate;_planCalculated=true; });
      }),
      if(_planCalculated) Padding(padding:const EdgeInsets.only(top:12),child:Text(_t(_estimatedPages==null?
        'Save a pace for this edition and enter 1–180 minutes.':_estimatedPages==0?
        'Your time estimate is shorter than one complete page. Read at your own pace.':'Estimated pages')+(_estimatedPages==null || _estimatedPages==0?'':': $_estimatedPages'))),
      if(_estimatedPages!=null && _estimatedPages!>0) ...[
        Text('${_t('Scan pages')}: ${widget.controller.currentPageNumber}–${widget.controller.currentPageNumber+_estimatedPages!-1}'),
        Text(_t('No verified stopping-point mapping is available. Finish the Ayah and choose a suitable stopping point; ask a teacher if unsure.')),
      ],
    ]),
    _section('Reading comfort setup',[
      Text(_t('Choose the sample you can read comfortably. This changes app text size, contrast and page tone; it is not an eyesight test.')),
      const SizedBox(height:12),
      SwitchListTile(contentPadding:EdgeInsets.zero,title:Text(_t('Larger text mode')),value:widget.controller.experienceSettings.easyMode || _large,
        onChanged:ReaderAnalyticsService.instance.change('reader_personal_learning_screen.on_changed_4', _busy || widget.controller.experienceSettings.easyMode?null:(v)=>setState(()=>_large=v))),
      SwitchListTile(contentPadding:EdgeInsets.zero,title:Text(_t('High contrast mode')),value:_contrast,onChanged:ReaderAnalyticsService.instance.change('reader_personal_learning_screen.on_changed_5', _busy?null:(v)=>setState(()=>_contrast=v))),
      const SizedBox(height:12),ReaderSearchableDropdown<PagePreset>(initialValue:_tone,isExpanded:true,
        decoration:InputDecoration(labelText:_t('Page preset')),items:[for(final p in PagePreset.values) DropdownMenuItem(value:p,child:Text(_t(p.label)))],
        onChanged:ReaderAnalyticsService.instance.change('reader_personal_learning_screen.on_changed_6', _busy?null:(p) { if(p!=null) setState(()=>_tone=p); })),
      const SizedBox(height:16),Container(padding:const EdgeInsets.all(20),
        decoration:BoxDecoration(color:_tone==PagePreset.warm?const Color(0xFFFFF3DC):_tone==PagePreset.emerald?const Color(0xFFE0F0E8):_tone==PagePreset.slate?const Color(0xFFE0E4EB):Colors.white,
          borderRadius:BorderRadius.circular(12)),
        child:Text(_t('Choose a comfortable size and contrast.'),style:TextStyle(fontSize:_large?26:19,color:_contrast?Colors.black:const Color(0xFF455B51)))),
      const SizedBox(height:16),_button('Apply reading comfort',() async {
        final c=widget.controller;
        await c.setLargerTextMode(c.experienceSettings.easyMode || _large); if(!_active) return;
        await c.setHighContrastMode(_contrast); if(!_active) return;
        await c.setPagePreset(_tone); _say('Reading comfort saved.');
      }),
    ]),
  ]);
  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ReaderProfileStore.instance.removeListener(_profileChanged);
    for(final c in [_samples,_pages,_seconds,_minutes,_note,_at,_page]) { c.dispose(); }
    _scan=null;_recordings.dispose();_learning.dispose();_tools.dispose();_study.dispose();super.dispose();
  }
  @override Widget build(BuildContext context)=> ReaderAnalyticsScreen(name: 'reader_personal_learning', child: DefaultTabController(length:4,initialIndex:widget.initialTab.clamp(0,3),child:Scaffold(
    appBar:AppBar(title:Text(_t('Personal learning'),maxLines:1,overflow:TextOverflow.ellipsis),actions:const[ReaderVoiceControlButton()],bottom:TabBar(isScrollable:true,tabAlignment:TabAlignment.start,
      tabs:[Tab(text:_t('My Mushaf')),Tab(text:_t('Hifz practice')),Tab(text:_t('My recordings')),Tab(text:_t('Reading'))])),
    body:FutureBuilder<void>(future:_loading,builder:(context,snapshot) {
      if(snapshot.connectionState!=ConnectionState.done) return const Center(child:CircularProgressIndicator());
      if(snapshot.hasError) return Center(child:Text(_t('Personal learning data could not be read.')));
      return AnimatedBuilder(animation:Listenable.merge([_learning,_tools,_recordings,ReaderProfileStore.instance,widget.controller.settingsListenable]),builder:(context,_) {
        if(!_active) return Center(child:Text(_t('Profile changed. Reopen reading tools.')));
        return Column(children:[if(_busy) const LinearProgressIndicator(),
          if(_message!=null) Padding(padding:const EdgeInsets.all(12),child:Text(_t(_message!))),
          Expanded(child:ReaderAnalyticsTabs(source: 'reader_personal_learning_screen', child: TabBarView(children:[_mushaf(),_hifz(),_recordingTab(),_reading()]))),
        ]);
      });
    }))));
}
