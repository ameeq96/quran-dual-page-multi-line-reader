import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'reader_searchable_dropdown.dart';
import 'package:flutter/material.dart';

import '../../../../app/reader_localization.dart';
import '../../data/services/quran_audio_service.dart';
import '../../data/services/reader_companion_store.dart';
import '../../../../core/storage/reader_profile_store.dart';
import '../models/reader_audio_state.dart';

Duration? parseReaderAudioTime(String text) {
  final parts = text.trim().split(':');
  if (parts.length < 2 || parts.length > 3) return null;
  if (!RegExp(r'^\d{1,3}$').hasMatch(parts.first)) return null;
  final seconds = RegExp(r'^([0-5]\d)(?:\.(\d{1,3}))?$').firstMatch(parts.last);
  if (seconds == null) return null;
  var minutes = int.parse(parts.first);
  if (parts.length == 3) {
    if (!RegExp(r'^[0-5]\d$').hasMatch(parts[1])) return null;
    minutes = minutes * 60 + int.parse(parts[1]);
  }
  return Duration(
      minutes: minutes,
      seconds: int.parse(seconds[1]!),
      milliseconds: int.parse((seconds[2] ?? '').padRight(3, '0')));
}

String formatReaderAudioTime(Duration duration) {
  final minutes = duration.inMinutes.toString().padLeft(2, '0');
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  final millis = duration.inMilliseconds.remainder(1000);
  return '$minutes:$seconds${millis == 0 ? '' : '.${millis.toString().padLeft(3, '0')}'}';
}

class ReaderAudioPracticePanel extends StatefulWidget {
  const ReaderAudioPracticePanel(
      {super.key, required this.service, required this.audio, this.verseKey});
  final QuranAudioService service;
  final ReaderAudioState audio;
  final String? verseKey;
  @override
  State<ReaderAudioPracticePanel> createState() =>
      _ReaderAudioPracticePanelState();
}

class _ReaderAudioPracticePanelState extends State<ReaderAudioPracticePanel> {
  final _fromAyah = TextEditingController();
  final _toAyah = TextEditingController();
  final _a = TextEditingController(text: '00:00');
  final _b = TextEditingController(text: '00:10');
  int _repeats = 3;
  int _gapSeconds = 2;
  int _sleepMinutes = 0;
  String? _error;

  @override
  void dispose() {
    _fromAyah.dispose();
    _toAyah.dispose();
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  Future<void> _begin({String? reference, Duration? teacherGap}) async {
    final profile = ReaderProfileStore.instance.activeId;
    try {
      final start = parseReaderAudioTime(_a.text);
      final end = parseReaderAudioTime(_b.text);
      if (start == null || end == null) {
        throw const FormatException(
            'Enter times as minutes:seconds, with optional milliseconds.');
      }
      setState(() => _error = null);
      await widget.service.practice.begin(
          start: start,
          end: end,
          repetitions: _repeats,
          gap: teacherGap ?? Duration(seconds: _gapSeconds));
      if (reference != null && ReaderCompanionStore.validReference(reference)) {
        final store = ReaderCompanionStore(profileId: profile);
        try {
          await store.recordReplay(reference);
        } catch (_) {
          if (mounted) setState(() => _error = 'Practice history could not be saved.');
        } finally { store.dispose(); }
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is FormatException
            ? error.message
            : 'A–B practice stopped. Try loading the recitation again.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final practice = widget.service.practice;
    final theme = Theme.of(context);
    final loaded = !widget.audio.isLoading &&
        !widget.audio.isBuffering &&
        widget.audio.errorMessage == null &&
        widget.audio.durationMillis > 0 &&
        widget.audio.currentChapterId == widget.service.loadedChapterId &&
        widget.audio.selectedReciter?.id == widget.service.loadedReciterId;
    return AnimatedBuilder(
        animation: practice,
        builder: (context, _) {
          final range = widget.verseKey == null
              ? null
              : widget.service.practiceRangeForAyah(widget.verseKey!);
          final remaining = practice.sleepUntil?.difference(DateTime.now());
          return Padding(
              // The host card supplies the outer spacing.
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ReaderSearchableDropdown<double>(
                    initialValue: widget.service.playbackSpeed,
                    decoration: InputDecoration(labelText: tr(context, 'Recitation speed')),
                    items: [for (final speed in [0.5, 0.75, 1.0, 1.25, 1.5])
                      DropdownMenuItem(value: speed, child: Text('${speed}x'))],
                    onChanged: ReaderAnalyticsService.instance.change('reader_audio_practice_panel.on_changed', practice.busy ? null : (speed) async {
                      if (speed == null) return;
                      try { await widget.service.setPlaybackSpeed(speed); if (mounted) setState(() {}); }
                      catch (_) { if (mounted) setState(() => _error = 'Unable to change recitation speed.'); }
                    })),
                  const SizedBox(height: 12),
                  Text(tr(context, 'Audio practice'),
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(
                      tr(context,
                          'Choose an audio section, repeat it, and leave a pause to recite along.'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(child: TextField(controller: _fromAyah,
                      enabled: loaded && !practice.active && !practice.busy,
                      keyboardType: TextInputType.number, textDirection: TextDirection.ltr,
                      decoration: InputDecoration(labelText: tr(context, 'From Ayah')))),
                    const SizedBox(width: 12),
                    Expanded(child: TextField(controller: _toAyah,
                      enabled: loaded && !practice.active && !practice.busy,
                      keyboardType: TextInputType.number, textDirection: TextDirection.ltr,
                      decoration: InputDecoration(labelText: tr(context, 'To Ayah')))),
                  ]),
                  TextButton.icon(
                    icon: const Icon(Icons.repeat_rounded),
                    label: Text(tr(context, 'Use Ayah range')),
                    onPressed: ReaderAnalyticsService.instance.action('reader_audio_practice_panel.on_pressed', !loaded || practice.active || practice.busy ? null : () {
                      final first = int.tryParse(_fromAyah.text.trim());
                      final last = int.tryParse(_toAyah.text.trim().isEmpty
                          ? _fromAyah.text.trim() : _toAyah.text.trim());
                      final chapter = widget.service.loadedChapterId;
                      final start = first == null ? null : widget.service.practiceRangeForAyah('$chapter:$first');
                      final end = last == null ? null : widget.service.practiceRangeForAyah('$chapter:$last');
                      if (first == null || last == null || first < 1 || last < first || start == null || end == null || end.end <= start.start) {
                        setState(() => _error = 'Ayah timings are unavailable for this range. Use A and B instead.');
                        return;
                      }
                      setState(() { _error = null; _a.text = formatReaderAudioTime(start.start); _b.text = formatReaderAudioTime(end.end); });
                    })),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(icon: const Icon(Icons.repeat_one_rounded), label: Text(tr(context, 'Repeat current Ayah')),
                    onPressed: !loaded || range == null || practice.active || practice.busy ? null : () async {
                      _a.text = formatReaderAudioTime(range.start); _b.text = formatReaderAudioTime(range.end);
                      await _begin(reference: widget.verseKey);
                    }),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.record_voice_over_outlined),
                    label: Text(tr(context, 'Teacher mode · listen and repeat')),
                    onPressed: !loaded || range == null || practice.active || practice.busy ? null : () async {
                      _a.text = formatReaderAudioTime(range.start);
                      _b.text = formatReaderAudioTime(range.end);
                      final seconds = ((range.end - range.start).inMilliseconds /
                          (1000 * widget.service.playbackSpeed)).ceil().clamp(2, 30);
                      await _begin(reference: widget.verseKey, teacherGap: Duration(seconds: seconds));
                    }),
                  Text(tr(context, 'Pause for the length of the Ayah, up to 30 seconds.'),
                      style: theme.textTheme.bodySmall),
                  Row(children: [
                    Expanded(
                        child: TextField(
                            controller: _a,
                            enabled: !practice.active && !practice.busy,
                            keyboardType: TextInputType.datetime,
                            textDirection: TextDirection.ltr,
                            decoration: InputDecoration(
                                labelText: tr(context, 'A · start time'),
                                hintText: '00:00'))),
                    const SizedBox(width: 12),
                    Expanded(
                        child: TextField(
                            controller: _b,
                            enabled: !practice.active && !practice.busy,
                            keyboardType: TextInputType.datetime,
                            textDirection: TextDirection.ltr,
                            decoration: InputDecoration(
                                labelText: tr(context, 'B · end time'),
                                hintText: '00:10'))),
                  ]),
                  const SizedBox(height: 4),
                  Wrap(spacing: 8, children: [
                    TextButton(
                        onPressed: ReaderAnalyticsService.instance.action('reader_audio_practice_panel.on_pressed_2', !loaded || practice.active || practice.busy
                            ? null
                            : () => _a.text = formatReaderAudioTime(Duration(
                                milliseconds: widget.audio.positionMillis))),
                        child: Text(tr(context, 'Set A here'))),
                    TextButton(
                        onPressed: ReaderAnalyticsService.instance.action('reader_audio_practice_panel.on_pressed_3', !loaded || practice.active || practice.busy
                            ? null
                            : () => _b.text = formatReaderAudioTime(Duration(
                                milliseconds: widget.audio.positionMillis))),
                        child: Text(tr(context, 'Set B here'))),
                    TextButton(
                        onPressed: ReaderAnalyticsService.instance.action('reader_audio_practice_panel.on_pressed_4', !loaded ||
                                range == null ||
                                practice.active ||
                                practice.busy
                            ? null
                            : () {
                                _a.text = formatReaderAudioTime(range.start);
                                _b.text = formatReaderAudioTime(range.end);
                              }),
                        child: Text(tr(context, 'Use current Ayah'))),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                        child: ReaderSearchableDropdown<int>(
                            isExpanded: true,
                            initialValue: _repeats,
                            decoration: InputDecoration(
                                labelText: tr(context, 'Repeats')),
                            items: [
                              for (final value in [3, 5, 10])
                                DropdownMenuItem(
                                    value: value, child: Text('$value'))
                            ],
                            onChanged: ReaderAnalyticsService.instance.change('reader_audio_practice_panel.on_changed_2', practice.active || practice.busy
                                ? null
                                : (value) =>
                                    setState(() => _repeats = value ?? 3)))),
                    const SizedBox(width: 12),
                    Expanded(
                        child: ReaderSearchableDropdown<int>(
                            isExpanded: true,
                            initialValue: _gapSeconds,
                            decoration: InputDecoration(
                                labelText:
                                    tr(context, 'Pause between repeats')),
                            items: [
                              for (final value in [0, 2, 5, 10, 30])
                                DropdownMenuItem(
                                    value: value,
                                    child: Text(tr(context, '{seconds} seconds',
                                        args: {'seconds': value}), maxLines: 1,
                                        overflow: TextOverflow.ellipsis))
                            ],
                            onChanged: ReaderAnalyticsService.instance.change('reader_audio_practice_panel.on_changed_3', practice.active || practice.busy
                                ? null
                                : (value) =>
                                    setState(() => _gapSeconds = value ?? 0)))),
                  ]),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48)),
                        onPressed: ReaderAnalyticsService.instance.action('reader_audio_practice_panel.on_pressed_5', !loaded || practice.active || practice.busy
                            ? null
                            : _begin),
                        child: Text(tr(context, 'Start A–B practice'))),
                  ),
                  if (practice.active || practice.busy) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 48)),
                          onPressed: ReaderAnalyticsService.instance.action('reader_audio_practice_panel.on_pressed_6', () async {
                            try {
                              await practice.cancel();
                              await widget.service.pause();
                            } catch (_) {
                              if (mounted) {
                                setState(() => _error =
                                    'A–B practice stopped. Try loading the recitation again.');
                              }
                            }
                          }),
                          child: Text(tr(context, 'Cancel practice'))),
                    ),
                  ],
                  if (practice.active || practice.completed > 0) ...[
                    const SizedBox(height: 10),
                    Text(
                        tr(context, 'Completed {done} of {total}', args: {
                          'done': practice.completed,
                          'total': practice.repetitions,
                        }),
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600)),
                    if (practice.waiting)
                      Text(tr(context, 'Waiting between repeats'),
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                  ],
                  const SizedBox(height: 16),
                  ReaderSearchableDropdown<int>(
                      isExpanded: true,
                      initialValue: _sleepMinutes,
                      decoration: InputDecoration(
                          labelText: tr(context, 'Sleep timer')),
                      items: [
                        for (final value in [0, 5, 15, 30, 60])
                          DropdownMenuItem(
                              value: value,
                              child: Text(tr(context,
                                  value == 0 ? 'Off' : '{minutes} minutes',
                                  args: {'minutes': value})))
                      ],
                      onChanged: ReaderAnalyticsService.instance.change('reader_audio_practice_panel.on_changed_4', (value) {
                        setState(() => _sleepMinutes = value ?? 0);
                        practice.setSleepTimer(value == null || value == 0
                            ? null
                            : Duration(minutes: value));
                      })),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr(context, 'Stop at end of Surah')),
                    subtitle: Text(tr(context, 'Finish this Surah even when repeat is enabled.')),
                    value: practice.stopAtEnd,
                    onChanged: ReaderAnalyticsService.instance.change('reader_audio_practice_panel.on_changed_5', widget.audio.currentChapterId == null ? null : (enabled) async {
                      try { await practice.setStopAtEnd(enabled); }
                      catch (_) { if (mounted) setState(() => _error = 'Unable to save settings.'); }
                    }),
                  ),
                  if (remaining != null)
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                            tr(context, 'Playback pauses in {time}', args: {
                              'time': formatReaderAudioTime(remaining.isNegative
                                  ? Duration.zero
                                  : remaining),
                            }),
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant))),
                  if (_error != null || practice.errorMessage != null)
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                            tr(context, _error ?? practice.errorMessage!),
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: theme.colorScheme.error))),
                ],
              ));
        });
  }
}
