import '../../data/services/reader_offline_audit_service.dart';
import '../widgets/reader_voice_assistant.dart';
import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../app/reader_localization.dart';
import '../../../../core/services/reader_file_export.dart';
import '../../../../core/storage/reader_profile_store.dart';
import '../../data/services/reader_companion_store.dart';
import '../../data/services/quran_study_data_source.dart';
import '../../domain/models/reader_growth_models.dart';
import '../../domain/models/reader_settings.dart';
import '../controllers/quran_reader_controller.dart';
import '../widgets/reader_searchable_dropdown.dart';
import 'quran_asset_packs_screen.dart';
import 'quran_study_screen.dart';
import 'reader_mushaf_tools_screen.dart';

class ReaderCompanionScreen extends StatefulWidget {
  const ReaderCompanionScreen({super.key, required this.controller, this.initialTab = 0});
  final QuranReaderController controller;
  final int initialTab;
  @override
  State<ReaderCompanionScreen> createState() => _ReaderCompanionScreenState();
}

class _ReaderCompanionScreenState extends State<ReaderCompanionScreen> {
  late final _store = ReaderCompanionStore(profileId: ReaderProfileStore.instance.activeId);
  late final Future<void> _loading = _initialize();
  final _study = QuranStudyDataSource();
  Set<String> _downloaded = {};
  int? _reciter;
  int? _addChapter;
  late MushafEdition _edition = widget.controller.settings.mushafEdition;
  bool _includeScans = true;
  ReaderOfflineAuditReport? _readiness;
  String? _readinessSelection;
  String get _selection => '$_reciter|${_edition.storageValue}|$_includeScans|${_store.travelChapters.join(",")}';
  bool _busy = false;
  bool _stopRequested = false;
  String? _activity;
  String _t(String value) => tr(context, value);
  bool get _activeProfile => _store.profileId == ReaderProfileStore.instance.activeId;
  Future<void> _initialize() async {
    await _store.load();
    final reciters = widget.controller.reciters;
    final selected = widget.controller.audioState.selectedReciter?.id;
    _reciter = reciters.any((qari) => qari.id == selected)
        ? selected : reciters.firstOrNull?.id;
    await _refreshAudio();
  }
  Future<void> _refreshAudio() async {
    final keys = await widget.controller.audioPracticeService.downloadedChapterKeys();
    if (mounted) setState(() => _downloaded = keys);
  }
  void _message(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_t(message))));
  }
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    if (!_activeProfile) { _message('Profile changed. Reopen reading tools.'); return; }
    setState(() => _busy = true);
    try { await action(); }
    catch (error) { _message(error is FormatException ? error.message : 'Unable to complete this action. Your saved data is kept.'); }
    finally { if (mounted) setState(() { _busy = false; _activity = null; }); }
  }
  Future<String?> _text(String title, {String initial = '', bool number = false, int limit = 40, bool multiline = false}) async {
    final input = TextEditingController(text: initial);
    try {
      return await showDialog<String>(context: context, builder: (context) => AlertDialog(
        title: Text(_t(title)), content: TextField(controller: input, autofocus: true,
          maxLength: limit, minLines: multiline ? 3 : 1, maxLines: multiline ? 6 : 1,
          keyboardType: number ? TextInputType.number : TextInputType.text),
        actions: [TextButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed', () => Navigator.pop(context)), child: Text(_t('Cancel'))),
          FilledButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed_2', () => Navigator.pop(context, input.text.trim())), child: Text(_t('Save')))]));
    } finally { WidgetsBinding.instance.addPostFrameCallback((_) => input.dispose()); }
  }
  Future<bool> _confirm(String title, String body) async =>
    await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(_t(title)), content: Text(body), actions: [
        TextButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed_3', () => Navigator.pop(context, false)), child: Text(_t('Cancel'))),
        FilledButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed_4', () => Navigator.pop(context, true)), child: Text(_t('Continue')))])) ?? false;
  String _chapterName(int id) {
    for (final chapter in widget.controller.chapters) {
      if (chapter.id == id) return ReaderLocalizationScope.of(context).properName(chapter.nameSimple, arabic: chapter.nameArabic);
    }
    return '${_t('Surah')} $id';
  }
  Future<void> _prepareTravel() => _run(() async {
    _stopRequested = false;
    if (_reciter == null || _store.travelChapters.isEmpty) return;
    final reciter = _reciter!;
    final chapters = List<int>.from(_store.travelChapters);
    if (_includeScans && kIsWeb && widget.controller.isBundledPackForEdition(_edition)) {
      while (mounted && _activeProfile && !_stopRequested) {
        final progress = await widget.controller.cacheBundledScanBatch();
        if (!mounted || !_activeProfile) return;
        setState(() => _activity = '${_t('Saving Quran scans')}: ${progress['completed']}/${progress['total']}');
        if (progress['state'] == 'paused') throw StateError('Browser cache paused. Check connection and free space.');
        if (progress['state'] == 'ready') break;
      }
    } else if (_includeScans && !widget.controller.isMushafEditionStoredOffline(_edition)) {
      setState(() => _activity = _t('Saving the complete scan edition'));
      await widget.controller.downloadOfflineEditionPack(_edition);
      if (!widget.controller.isMushafEditionStoredOffline(_edition)) throw StateError('Edition download did not finish.');
    }
    for (final chapter in chapters) {
      if (!mounted || !_activeProfile || _stopRequested) break;
      setState(() => _activity = '${_t('Downloading audio')}: ${_chapterName(chapter)}');
      if (!await widget.controller.audioPracticeService.isChapterDownloaded(reciterId: reciter, chapterId: chapter)) {
        await widget.controller.downloadTravelAudio(reciter, chapter);
      }
      await _refreshAudio();
    }
  });
  Future<void> _checkTravelReadiness() => _run(() async {
    final selection = _selection;
    final chapters = List<int>.from(_store.travelChapters);
    final edition = _edition, reciter = _reciter;
    if (chapters.isEmpty || reciter == null) return;
    _stopRequested = false;
    setState(() { _readiness = null; _readinessSelection = null; });
    final audit = ReaderOfflineAuditService();
    final tracks = <({String label, String? source})>[];
    for (final id in chapters) {
      if (!mounted || !_activeProfile || _stopRequested) return;
      tracks.add((label: '${_t('Audio')} $id', source: await widget.controller.audioPracticeService.localFilePathForChapter(reciterId: reciter, chapterId: id)));
    }
    final count = _includeScans ? widget.controller.scanPageCountForEdition(edition) : 0;
    final missingEdition = _includeScans && count < 1 ? [const ReaderOfflineAuditRow('Scan edition', 'missing')] : const <ReaderOfflineAuditRow>[];
    final report = await audit.check(pages: _includeScans ? [for (var page = 1; page <= count; page++) widget.controller.scanPageForEdition(page, edition)] : [],
      audio: tracks, cancelled: () => !mounted || !_activeProfile || _stopRequested,
      onProgress: (done, total) { if (mounted && _activeProfile) setState(() => _activity = '${_t('Checking saved files')}: $done/$total'); });
    if (!mounted || !_activeProfile || _stopRequested) return;
    if (!mounted || !_activeProfile || _stopRequested || selection != _selection) return;
    setState(() {
      _readinessSelection = selection;
      _readiness = ReaderOfflineAuditReport(List.unmodifiable([...report.rows, ...missingEdition]), expected: report.expected + missingEdition.length, cancelled: report.cancelled);
    });
  });
  String _readinessLabel(ReaderOfflineAuditRow row) {
    final match = RegExp(r'^translation-(en|ur):(\d+)$').firstMatch(row.label);
    if (match != null) return '${_t(match[1] == 'en' ? 'English translation' : 'Urdu translation')} · ${_chapterName(int.parse(match[2]!))}';
    return RegExp(r'^\d+$').hasMatch(row.label) ? '${_t('Scan page')} ${row.label}' : row.label;
  }

  Widget _travel() {
    final chapters = _store.travelChapters;
    final ready = chapters.where((id) => _downloaded.contains('$_reciter-$id')).length;
    final editions = widget.controller.offlineEditionPacks;
    final edition = editions.any((p) => p.edition == _edition) ? _edition : null;
    return _page([
      Text(_t('Prepare before travelling'), style: Theme.of(context).textTheme.titleLarge),
      Text(_t('Scans are saved as a complete edition. Audio downloads only the Surahs you select.')),
      const SizedBox(height: 16),
      ReaderSearchableDropdown<int>(initialValue: _reciter, isExpanded: true,
        decoration: InputDecoration(labelText: _t('Qari')),
        items: [for (final qari in widget.controller.reciters) DropdownMenuItem(value: qari.id, child: Text(qari.displayName))],
        onChanged: ReaderAnalyticsService.instance.change('reader_companion_screen.on_changed', _busy ? null : (id) => setState(() => _reciter = id))),
      const SizedBox(height: 12),
      ReaderSearchableDropdown<int>(initialValue: _addChapter, isExpanded: true,
        decoration: InputDecoration(labelText: _t('Add a Surah')),
        items: [for (final chapter in widget.controller.chapters) DropdownMenuItem(value: chapter.id, child: Text('${chapter.id}. ${_chapterName(chapter.id)}'))],
        onChanged: ReaderAnalyticsService.instance.change('reader_companion_screen.run', _busy ? null : (id) { if (id != null) _run(() => _store.setTravelChapters({...chapters, id})); })),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final id in chapters) InputChip(
        label: Text(_chapterName(id)), avatar: Icon(_downloaded.contains('$_reciter-$id') ? Icons.offline_pin_outlined : Icons.download_outlined),
        onDeleted: _busy ? null : () => _run(() => _store.setTravelChapters(chapters.where((v) => v != id))))]),
      const SizedBox(height: 12),
      Text('${_t('Audio ready')}: $ready/${chapters.length}'),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: _busy || chapters.isEmpty || _reciter == null ? null : _checkTravelReadiness,
        icon: const Icon(Icons.fact_check_outlined), label: Text(_t('Check offline readiness'))),
      Text(_t('Checks saved scans and selected audio.')),
      if (_readiness != null && _readinessSelection == _selection) ...[
        Text(_t(_readiness!.complete ? 'Selected files passed the offline test.' : 'Some files need attention.')),
        Text('${_t('Ready')}: ${_readiness!.rows.where((row) => row.ready).length}/${_readiness!.expected}'),
        for (final row in _readiness!.rows.where((row) => !row.ready).take(20)) ListTile(contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.info_outline), title: Text(_readinessLabel(row)),
          subtitle: Text(_t(row.status == 'needs-playback-check' ? 'Manual playback check needed' : row.status == 'missing' ? 'Missing' : 'Cannot read file'))),
        Text(_t('File checks do not guarantee browser startup or background audio. Test once with your connection off.')),
      ],

      if (_includeScans) Text(_t(widget.controller.isMushafEditionStoredOffline(_edition) ? 'Scans ready offline' : 'Scan cache not verified yet')),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(_t('Include Quran scans')),
        value: _includeScans, onChanged: ReaderAnalyticsService.instance.change('reader_companion_screen.on_changed_2', _busy ? null : (value) => setState(() => _includeScans = value))),
      if (_includeScans) ReaderSearchableDropdown<MushafEdition>(initialValue: edition, isExpanded: true,
        decoration: InputDecoration(labelText: _t('Quran edition')),
        items: [for (final pack in editions) DropdownMenuItem(value: pack.edition, child: Text(_t(pack.edition.label)))],
        onChanged: ReaderAnalyticsService.instance.change('reader_companion_screen.on_changed_3', _busy ? null : (value) { if (value != null) setState(() => _edition = value); })),
      const SizedBox(height: 12),
      Text(_t('The first download needs internet and free space. Browser offline storage can be cleared by the browser.')),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 10, children: [
        FilledButton.icon(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed_5', _busy || _reciter == null || chapters.isEmpty || (_includeScans && edition == null) ? null : _prepareTravel),
          icon: const Icon(Icons.download_for_offline_outlined), label: Text(_t('Prepare offline'))),
        if (_busy) OutlinedButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed_6', () => setState(() => _stopRequested = true)), child: Text(_t('Stop after current download'))),
        OutlinedButton.icon(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.run_2', _busy || ready != chapters.length || chapters.isEmpty || _reciter == null ? null : () => _run(() => widget.controller.playDownloadedQueue(_reciter!, chapters))),
          icon: const Icon(Icons.queue_music), label: Text(_t('Play downloaded selection'))),
        TextButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed_7', _busy ? null : () async {
          await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => QuranAssetPacksScreen(controller: widget.controller)));
          if (mounted) await _refreshAudio();
        }), child: Text(_t('Manage Quran editions'))),
        Tooltip(
          message: _t('Refresh'),
          excludeFromSemantics: true,
          child: IconButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.run_3', _busy ? null : () => _run(_refreshAudio)), icon: Icon(Icons.refresh_rounded, semanticLabel: _t('Refresh'))),
        ),
      ]),
      const SizedBox(height: 12),
      Text(_t('Headphone Play/Pause controls recitation. Next/Previous uses this downloaded playlist when your device supports media buttons.')),
    ]);
  }
  static const _hifzLabels = ['Not started', 'Learning', 'Needs revision', 'Memorized'];
  static const _hifzIcons = [Icons.radio_button_unchecked, Icons.school_outlined, Icons.history, Icons.check_circle_outline];
  Future<void> _markHifz(int chapter) async {
    final status = await showDialog<int>(context: context, builder: (context) => SimpleDialog(
      title: Text(_chapterName(chapter)), children: [for (var i = 0; i < _hifzLabels.length; i++)
        SimpleDialogOption(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed_8', () => Navigator.pop(context, i)), child: Row(children: [Icon(_hifzIcons[i]), const SizedBox(width: 12), Flexible(child: Text(_t(_hifzLabels[i])))]))]));
    if (status != null && mounted) await _run(() => _store.setHifz(chapter, status));
  }
  Future<void> _lesson(String reference, {bool kids = false}) => _run(() async {
    await _study.initialize();
    if (!mounted || !_activeProfile) return;
    final chapter = int.parse(reference.split(':').first);
    var ayah = int.parse(reference.split(':').last);
    final count = ReaderCompanionStore.chapterVerseCounts[chapter - 1];
    var visible = kids;
    final title = _chapterName(chapter);
    final controller = widget.controller;
    final listen = await showDialog<bool>(context: context, builder: (dialog) => StatefulBuilder(
      builder: (context, update) {
        final key = '$chapter:$ayah';
        return AlertDialog(
          title: Text('$title · $key'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (visible) SelectableText(_study.verse(key).arabic, textDirection: TextDirection.rtl,
              style: TextStyle(fontSize: kids ? 32 : 26, height: 1.9))
            else Text(_t('Recite from memory, then check the original text.')),
            const SizedBox(height: 16),
            FilledButton.tonal(onPressed: () => update(() => visible = !visible),
              child: Text(_t(visible ? 'Hide Ayah' : 'Show Ayah'))),
            if (kids && controller.chapters.any((c) => c.id == chapter))
              FilledButton.icon(icon: const Icon(Icons.headphones), label: Text(_t('Listen to Surah')),
                onPressed: () => Navigator.pop(dialog, true)),
          ])),
          actions: [
            IconButton(tooltip: _t('Previous'), icon: const Icon(Icons.arrow_back),
              onPressed: ayah == 1 ? null : () => update(() { ayah--; visible = kids; })),
            IconButton(tooltip: _t('Next'), icon: const Icon(Icons.arrow_forward),
              onPressed: ayah == count ? null : () => update(() { ayah++; visible = kids; })),
            TextButton(onPressed: () => Navigator.pop(dialog), child: Text(_t('Close'))),
          ]);
      }));
    if (listen == true && mounted && _activeProfile) {
      await controller.selectAudioChapter(controller.chapters.firstWhere((c) => c.id == chapter));
      if (mounted && _activeProfile) await controller.playSelectedSurah(forceReload: true);
    }
  });

  Widget _hifz() {
    final values = _store.hifz;
    final repeated = _store.replays.entries.where((e) => e.value >= 2).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final colors = [Theme.of(context).colorScheme.outline, Colors.blue, Colors.orange, Theme.of(context).colorScheme.primary];
    return _page([
      ExpansionTile(title: Text(_t('Kids mode')), leading: const Icon(Icons.child_care),
        children: [for (final id in [1, 108, 112, 113, 114])
          ListTile(title: Text(_chapterName(id), style: Theme.of(context).textTheme.titleLarge),
            minVerticalPadding: 18, onTap: _busy ? null : () => _lesson('$id:1', kids: true))]),
      ListTile(leading: const Icon(Icons.psychology_outlined), title: Text(_t('Memory test')),
        onTap: _busy ? null : () async {
          final ref = await _text('Surah:Ayah', initial: '1:1', limit: 7);
          if (!mounted || ref == null) return;
          if (!ReaderCompanionStore.validReference(ref)) { _message('Enter a valid Surah:Ayah reference.'); return; }
          await _lesson(ref);
        }),
      if (repeated.isNotEmpty) ExpansionTile(title: Text(_t('Frequently repeated Ayahs')),
        children: [for (final item in repeated) ListTile(title: Text('${item.key} · ×${item.value}'),
          onTap: _busy ? null : () => _lesson(item.key),
          trailing: IconButton(tooltip: _t('Mark revised'), icon: const Icon(Icons.done),
            onPressed: _busy ? null : () => _run(() => _store.clearReplay(item.key))))]),
      Text(_t('Hifz progress map'), style: Theme.of(context).textTheme.titleLarge),
      Text(_t('Your own Surah-level record, not a test or an automatic assessment. Tap a Surah to update it.')),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [for (var status = 0; status < 4; status++) Chip(
        avatar: Icon(_hifzIcons[status], color: colors[status]), label: Text('${_t(_hifzLabels[status])}: ${status == 0 ? 114 - values.length : values.values.where((v) => v == status).length}'))]),
      const SizedBox(height: 12),
      Text('${_t('Marked weak pages')}: ${widget.controller.hifzRevisionQueue.where((entry) => entry.strength == HifzPageStrength.weak).length}'),
      const SizedBox(height: 16),
      Wrap(spacing: 8, runSpacing: 8, children: [for (var id = 1; id <= 114; id++)
        ActionChip(avatar: Icon(_hifzIcons[values[id] ?? 0], color: colors[values[id] ?? 0]),
          label: Text('$id. ${_chapterName(id)}'), tooltip: _t(_hifzLabels[values[id] ?? 0]),
          onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed_9', _busy ? null : () => _markHifz(id)))]),
    ]);
  }
  Future<void> _newCollection() async {
    final name = await _text('New Ayah collection');
    if (name != null && mounted) await _run(() => _store.createCollection(name));
  }
  Future<void> _addVerse(String collection) async {
    final reference = await _text('Surah:Ayah', limit: 7);
    if (reference == null || !mounted) return;
    await _run(() async { await _study.initialize(); _study.verse(reference); await _store.addVerse(collection, reference); });
  }
  Widget _collections() => _page([
    Text(_t('Personal Ayah collections'), style: Theme.of(context).textTheme.titleLarge),
    Text(_t('Save your own references under names such as Sabr or Shukr. Collections stay on this profile.')),
    const SizedBox(height: 12),
    FilledButton.tonalIcon(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed_10', _busy ? null : _newCollection), icon: const Icon(Icons.create_new_folder_outlined), label: Text(_t('New Ayah collection'))),
    for (final entry in _store.collections.entries) Card(child: ExpansionTile(title: Text(entry.key), subtitle: Text('${entry.value.length} ${_t('Ayahs')}'), children: [
      for (final reference in entry.value) ListTile(title: Text(reference, textDirection: TextDirection.ltr),
        onTap: ReaderAnalyticsService.instance.action('reader_companion_screen.on_tap', _busy ? null : () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => QuranStudyScreen(initialVerseKey: reference, controller: widget.controller)))),
        trailing: IconButton(tooltip: _t('Remove Ayah'), icon: const Icon(Icons.remove_circle_outline), onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.run_4', _busy ? null : () => _run(() => _store.removeVerse(entry.key, reference))))),
      Wrap(spacing: 8, runSpacing: 8, children: [
        TextButton.icon(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.add_verse', _busy ? null : () => _addVerse(entry.key)), icon: const Icon(Icons.add), label: Text(_t('Add Ayah'))),
        TextButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.run_5', _busy ? null : () async {
          if (await _confirm('Remove collection?', entry.key) && mounted) await _run(() => _store.removeCollection(entry.key));
        }), child: Text(_t('Remove collection'))),
      ]),
    ])),
  ]);
  String get _memberName {
    for (final profile in ReaderProfileStore.instance.profiles) { if (profile.id == _store.profileId) return profile.name; }
    return _t('Reader');
  }
  Future<void> _createChallenge() async {
    final name = await _text('Challenge name', limit: 80); if (name == null || !mounted) return;
    final target = await _text('Shared page target', initial: '100', number: true, limit: 5); if (target == null || !mounted) return;
    final today = DateUtils.dateOnly(DateTime.now());
    final deadline = await showDatePicker(context: context, initialDate: today.add(const Duration(days: 29)), firstDate: today, lastDate: today.add(const Duration(days: 730)));
    if (deadline != null && mounted) await _run(() => _store.createChallenge(name: name, target: int.tryParse(target) ?? 0,
      deadline: deadline.toIso8601String().substring(0, 10), memberName: _memberName));
  }
  Future<void> _shareChallenge(Map<String, dynamic> challenge) async {
    try {
      final payload = _store.exportChallenge(challenge['id']);
      await showDialog<void>(context: context, builder: (context) => AlertDialog(
        title: Text(_t('Share only my progress')),
        content: SizedBox(width: 340, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_t('This shares the challenge, your display name and your self-reported pages. Your other reading data is not included.')),
          const SizedBox(height: 12),
          QrImageView(data: payload, version: QrVersions.auto, size: 250, backgroundColor: Colors.white),
          SelectableText(payload, textDirection: TextDirection.ltr, style: Theme.of(context).textTheme.bodySmall),
        ]))),
        actions: [TextButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed_11', () => Navigator.pop(context)), child: Text(_t('Close'))),
          FilledButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed_12', () async {
            try { await exportReaderFile(fileName: 'quran-challenge-${challenge['id']}.json', contents: payload, mimeType: 'application/json'); }
            catch (_) { if (mounted) _message('Unable to complete this action. Your saved data is kept.'); }
          }), child: Text(_t('Save/share JSON')))]));
    } catch (_) { _message('Save your own progress before sharing.'); }
  }
  Future<void> _previewImport(String source) async {
    try {
      final incoming = ReaderCompanionStore.readSharedChallenge(source);
      final member = (incoming['members'] as Map).values.single;
      final body = '${incoming['name']}\n${_t('Shared page target')}: ${incoming['target']}\n${incoming['deadline']}\n${member['name']}: ${member['pages']} ${_t('pages')}';
      if (await _confirm('Import shared progress?', body) && mounted) await _run(() => _store.importChallenge(source));
    } catch (_) { _message('Invalid challenge file.'); }
  }
  Future<void> _importFile() async {
    try { final source = await importReaderFile(); if (source != null && mounted) await _previewImport(source); }
    catch (_) { _message('Invalid challenge file.'); }
  }
  Widget _familyKhatam() {
    final assignments = _store.familyJuz;
    final done = assignments.values.where((v) => v['done'] == true).length;
    return ExpansionTile(title: Text('${_t('Family Khatam')} · $done/30'),
      subtitle: Text(_t('Local to this profile. Tap a Juz to assign or edit a name.')),
      children: [
        LinearProgressIndicator(value: done / 30),
        for (var i = 1; i <= 30; i++) Builder(builder: (context) {
          final entry = assignments['$i'];
          final name = entry?['name'] as String? ?? '';
          return ListTile(title: Text('${_t('Juz')} $i'), subtitle: name.isEmpty ? null : Text(name),
            onTap: _busy ? null : () async {
              final next = await _text('Name (clear to unassign)', initial: name);
              if (!mounted || next == null || next == name) return;
              await _run(() => _store.assignJuz(i, next));
            },
            trailing: Checkbox(value: entry?['done'] == true, onChanged: _busy || name.isEmpty ? null :
              (v) => _run(() => _store.assignJuz(i, name, done: v == true))));
        }),
      ]);
  }
  Widget _family() => _page([
    _familyKhatam(),
    Text(_t('Private reading challenges'), style: Theme.of(context).textTheme.titleLarge),
    Text(_t('No account or automatic sharing. Each profile keeps its own copy; share and import progress manually. Shared progress is self-reported, not identity-verified.')),
    const SizedBox(height: 12),
    Wrap(spacing: 8, runSpacing: 8, children: [
      FilledButton.tonalIcon(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed_13', _busy ? null : _createChallenge), icon: const Icon(Icons.flag_outlined), label: Text(_t('New challenge'))),
      OutlinedButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.import_file', _busy ? null : _importFile), child: Text(_t('Import JSON file'))),
      OutlinedButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed_14', _busy ? null : () async { final source = await _text('Paste QR / JSON', multiline: true, limit: 12000); if (source != null && mounted) await _previewImport(source); }), child: Text(_t('Paste QR / JSON'))),
    ]),
    for (final challenge in _store.challenges) Padding(padding: const EdgeInsets.only(top: 16), child: Card(child: Padding(padding: const EdgeInsets.all(16), child: Builder(builder: (context) {
      final members = challenge['members'] as Map;
      final own = members[_store.participantId];
      final total = members.values.fold<int>(0, (sum, item) => sum + (item['pages'] as int));
      final target = challenge['target'] as int;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(challenge['name'], style: Theme.of(context).textTheme.titleLarge),
        Text(MaterialLocalizations.of(context).formatMediumDate(DateTime.parse(challenge['deadline']))),
        const SizedBox(height: 12),
        Semantics(container: true, child: LinearProgressIndicator(value: (total / target).clamp(0, 1))),
        Text('$total / $target ${_t('pages')}'),
        for (final member in members.values) ListTile(contentPadding: EdgeInsets.zero, title: Text(member['name']), trailing: Text('${member['pages']}')),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.run_6', _busy ? null : () async {
            final value = await _text('My completed pages', initial: '${own?['pages'] ?? 0}', number: true, limit: 5);
            if (value != null && mounted) await _run(() => _store.setChallengeProgress(challenge['id'], int.tryParse(value) ?? -1, _memberName));
          }), child: Text(_t('Update my progress'))),
          TextButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.share_challenge', _busy || own == null ? null : () => _shareChallenge(challenge)), child: Text(_t('Share only my progress'))),
          TextButton(onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.run_7', _busy ? null : () async {
            if (await _confirm('Remove local challenge?', challenge['name']) && mounted) await _run(() => _store.removeChallenge(challenge['id']));
          }), child: Text(_t('Remove local challenge'))),
        ]),
      ]);
    })))),
  ]);
  Widget _page(List<Widget> children) => ListView(padding: const EdgeInsets.all(20), children: children);
  @override
  void dispose() { _stopRequested = true; _store.dispose(); _study.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => ReaderAnalyticsScreen(name: 'reader_companion', child:  DefaultTabController(length: 4, initialIndex: widget.initialTab.clamp(0, 3),
    child: Scaffold(appBar: AppBar(title: Text(_t('Reading companion')), actions: [
      const ReaderVoiceControlButton(),
      IconButton(tooltip: _t('Mushaf tools'), icon: const Icon(Icons.menu_book_outlined),
        onPressed: ReaderAnalyticsService.instance.action('reader_companion_screen.on_pressed_15', _busy ? null : () => Navigator.push(context, MaterialPageRoute<void>(
          builder: (_) => ReaderMushafToolsScreen(controller: widget.controller)))))], bottom: TabBar(isScrollable: true,
      tabAlignment: TabAlignment.start, tabs: [for (final title in ['Safar mode', 'Hifz map', 'Ayah collections', 'Family challenges']) Tab(text: _t(title))])),
      body: FutureBuilder(future: _loading, builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Center(child: Text(_t('Reading tools could not be opened. Your saved data is kept.')));
        return AnimatedBuilder(animation: Listenable.merge([_store, widget.controller, widget.controller.audioListenable]),
          builder: (context, _) => Column(children: [
            if (_busy) const LinearProgressIndicator(),
            if (_activity != null) Padding(padding: const EdgeInsets.all(8), child: Text(_activity!)),
            Expanded(child: ReaderAnalyticsTabs(source: 'reader_companion_screen', child: TabBarView(children: [_travel(), _hifz(), _collections(), _family()]))),
          ]));
      }))));
}
