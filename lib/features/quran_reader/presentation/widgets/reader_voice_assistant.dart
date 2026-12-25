import '../../../../core/services/reader_spoken_guide.dart';
import 'dart:async';
import 'dart:ui' show SemanticsRole;
import 'package:flutter/material.dart';
import '../../../../app/reader_localization.dart';
import '../../../../core/services/reader_voice_commands.dart';
import '../../../../core/services/reader_voice_actions.dart';
import '../../../../core/services/reader_voice_intent_service.dart';

/// One explicit, foreground-only microphone shared by the app's routes.
class ReaderVoiceAssistant extends StatefulWidget {
  const ReaderVoiceAssistant({super.key, required this.navigatorKey, required this.child, this.voice, this.intentService});
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  final ReaderVoiceCommands? voice;
  final ReaderVoiceIntentService? intentService;
  static bool isListeningOf(BuildContext context) =>
      context.findAncestorStateOfType<_ReaderVoiceAssistantState>()?._voice.listening ?? false;
  @override
  State<ReaderVoiceAssistant> createState() => _ReaderVoiceAssistantState();
}

class _ReaderVoiceAssistantState extends State<ReaderVoiceAssistant> with WidgetsBindingObserver {
  late final ReaderVoiceCommands _voice = widget.voice ?? ReaderVoiceCommands();
  late final ReaderVoiceIntentService _intents = widget.intentService ?? ReaderVoiceIntentService();
  final _actions = ReaderVoiceActions();
  final _aiBusy = ValueNotifier<bool>(false);
  final _selectedActions = <String, ({ReaderVoiceAction action, String? value, String? request})>{};
  late final Future<void> Function() _toggleCallback = _toggle;
  bool _configuring = false, _dispatching = false, _starting = false;
  String? _spokenLanguage;
  bool _consented = false;
  bool _aiAllowed = false, _confirming = false;
  late String _interfaceLanguage;
  bool _languageRestartPending = false;
  int _intentRevision = 0;
  String? _lastFeedback;
  int _cancelPendingAI() { _aiBusy.value = false; return ++_intentRevision; }
  @override
  void initState() {
    super.initState();
    _interfaceLanguage = ReaderLocalization.instance.locale.languageCode;
    WidgetsBinding.instance.addObserver(this);
    ReaderVoiceCommands.toggleAssistant = _toggleCallback;
    _voice.addListener(_showFeedback);
    ReaderLocalization.instance.addListener(_interfaceLanguageChanged);
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && !(state == AppLifecycleState.inactive && _starting)) unawaited(_stopListening());
  }
  Future<void> _stopListening() async {
    _languageRestartPending = false;
    await _voice.stop();
  }
  void _showFeedback() {
    if (!_voice.listening && !_voice.starting) {
      _cancelPendingAI();
      _actions.dispose(); _selectedActions.clear();
    }
    final message = _voice.error ?? (_voice.unrecognized
        ? 'Command not available here. Try a command from Voice control help.' : null);
    if (message == _lastFeedback) return;
    _lastFeedback = message;
    if (message == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _lastFeedback != message) return;
      final context = widget.navigatorKey.currentState?.overlay?.context;
      if (context == null) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(tr(context, message))));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }
  void _interfaceLanguageChanged() {
    _interfaceLanguage = ReaderLocalization.instance.locale.languageCode;
    _spokenLanguage = _interfaceLanguage;
  }
  Future<void> _startListening(String language, bool deviceService) async {
    _actions.enable();
    _starting = true;
    try {
      await _voice.startIntent('auto',
        (intent) => unawaited(_dispatch(intent)), useDeviceService: deviceService, resolveIntent: _resolveText);
    } finally {
      _starting = false;
      if (mounted && WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) await _voice.stop();
    }
  }
  ReaderVoiceIntent _controlIntent(ReaderVoiceAction action, {String? value, String? request}) {
    _selectedActions.clear();
    _selectedActions[action.choice.id] = (action: action, value: value, request: request);
    return ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: 'voiceAction', query: action.choice.id);
  }
  Future<ReaderVoiceIntent?> _resolveText(String text) async {
    final revision = _cancelPendingAI();
    final visible = _actions.collect();
    final screen = _actions.screenStamp();
    final direct = ReaderVoiceCommands.parseIntent(text);
    final continueReading = visible.where((item) => item.choice.kind == 'tap' &&
      item.node.getSemanticsData().role != SemanticsRole.tab &&
      ['Continue reading', 'پڑھنا جاری رکھیں', 'متابعة القراءة'].any((label) =>
        ReaderVoiceCommands.normalize(item.choice.label) == ReaderVoiceCommands.normalize(label))).toList();
    ReaderVoiceIntent inContext(ReaderVoiceIntent intent) {
      if (continueReading.isNotEmpty && (intent.command == ReaderVoiceCommand.next || intent.target == 'reader')) {
        return continueReading.length == 1 ? _controlIntent(continueReading.single, request: text)
          : const ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: 'reader');
      }
      return intent;
    }
    if (direct?.command == ReaderVoiceCommand.dark || direct?.command == ReaderVoiceCommand.light) return direct;
    final local = _actions.match(text, visible);
    if (local != null && (direct == null || local.node.getSemanticsData().role != SemanticsRole.tab)) {
      return _controlIntent(local, request: text);
    }
    if (direct != null) return inContext(direct);
    if (!_aiAllowed) return null;
    final request = ' ${ReaderVoiceCommands.normalize(text)} ';
    final namesAnotherFeature = ReaderVoiceCommands.featureAliases.entries.any((entry) => !['reader','plans'].contains(entry.key) &&
      entry.value.any((alias) { final name = ReaderVoiceCommands.normalize(alias);
        return name.length >= 4 && request.contains(' $name '); }));
    final builtins = <String, ReaderVoiceIntent>{
      for (final command in [ReaderVoiceCommand.back, ReaderVoiceCommand.home, ReaderVoiceCommand.next,
        ReaderVoiceCommand.previous, ReaderVoiceCommand.stop])
        if ((command != ReaderVoiceCommand.next || continueReading.isEmpty) &&
            !(namesAnotherFeature && [ReaderVoiceCommand.next,ReaderVoiceCommand.previous].contains(command)))
          'cmd:${command.name}': ReaderVoiceIntent(command),
      for (final feature in ReaderVoiceCommands.featureAliases.keys)
        if (!namesAnotherFeature || feature != 'reader')
          'feature:$feature': ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: feature),
    };
    String featureLabel(String target) {
      final aliases = ReaderVoiceCommands.featureAliases[target]!;
      final label = [aliases.first, ...aliases.where((item) => RegExp(r'[\u0600-\u06ff]').hasMatch(item) &&
        request.contains(' ${ReaderVoiceCommands.normalize(item)} '))].join(' | ');
      return label.substring(0, label.length.clamp(0,128));
    }
    final choices = <ReaderVoiceChoice>[
      for (final entry in builtins.entries) ReaderVoiceChoice(entry.key,
        entry.key == 'feature:reader' ? 'Read or continue Quran reading | پڑھو | اقرأ'
          : entry.key.startsWith('feature:') ? featureLabel(entry.value.target!)
          : switch (entry.value.command) {
              ReaderVoiceCommand.back => 'Back to the previous screen | واپس | الرجوع', ReaderVoiceCommand.home => 'Go home | ہوم | الرئيسية',
              ReaderVoiceCommand.next => 'Next Quran page | اگلا صفحہ | الصفحة التالية', ReaderVoiceCommand.previous => 'Previous Quran page | پچھلا صفحہ | الصفحة السابقة',
              _ => 'Stop microphone'}, 'command'),
      const ReaderVoiceChoice('input:page', 'Open Quran page number', 'setText'),
      const ReaderVoiceChoice('input:juz', 'Open Juz or Para number', 'setText'),
      const ReaderVoiceChoice('input:surah', 'Open Surah by name or number', 'setText'),
      const ReaderVoiceChoice('input:playSurah', 'Play Surah recitation by name or number', 'setText'),
      const ReaderVoiceChoice('input:reciter', 'Select Qari or reciter by name', 'setText'),
      const ReaderVoiceChoice('input:listenJuz', 'Select and play Sipara or Juz number in Listen', 'setText'),
      const ReaderVoiceChoice('input:edition', 'Switch Quran edition line count or Kanzul Iman', 'setText'),
      const ReaderVoiceChoice('input:language', 'Switch language to English, Urdu or Arabic', 'setText'),
    ];
    choices.addAll(visible.where((item) => !namesAnotherFeature ||
      !RegExp(r'^(continue reading|resume reading|next page|previous page|پڑھنا جاری|متابعة القراءة|اگلا صفحہ|پچھلا صفحہ|الصفحه التالیه|الصفحه السابقه)|^(quran|قران)$')
        .hasMatch(ReaderVoiceCommands.normalize(item.choice.label)))
      .take(96 - choices.length).map((item) => item.choice));
    _aiBusy.value = true;
    try {
      final decision = await _intents.resolve(text, _spokenLanguage ?? _interfaceLanguage, choices);
      if (!mounted || revision != _intentRevision || !_voice.listening || decision == null || screen != _actions.screenStamp()) return null;
      final direct = builtins[decision.actionId];
      if (direct != null) return inContext(direct);
      final value = decision.value;
      switch (decision.actionId) {
        case 'input:page': return ReaderVoiceIntent(ReaderVoiceCommand.page, number: ReaderVoiceCommands.spokenNumber(value ?? ''));
        case 'input:juz': return ReaderVoiceIntent(ReaderVoiceCommand.juz, number: ReaderVoiceCommands.spokenNumber(value ?? ''));
        case 'input:surah': return ReaderVoiceIntent(ReaderVoiceCommand.surah, target: value, number: ReaderVoiceCommands.spokenNumber(value ?? ''));
        case 'input:playSurah': return ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: 'playSurah', query: value);
        case 'input:reciter': return ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: 'selectReciter', query: value);
        case 'input:listenJuz': return ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: 'listenJuz', number: ReaderVoiceCommands.spokenNumber(value ?? ''));
        case 'input:edition': return ReaderVoiceIntent(ReaderVoiceCommand.openFeature, target: 'edition', query: value);
        case 'input:language': return value == null ? null : ReaderVoiceCommands.parseIntent(value);
      }
      final matches = visible.where((item) => item.choice.id == decision.actionId);
      if (matches.length != 1 || visible.where((item) => item.choice.label == matches.single.choice.label &&
          item.choice.kind == matches.single.choice.kind).length != 1) { return null; }
      return _controlIntent(matches.single, value: value, request: text);
    } finally { if (mounted && revision == _intentRevision) _aiBusy.value = false; }
  }
  ReaderSpokenGuide? _screenGuide;
  Future<void> _readControls(BuildContext button) async {
    if (_screenGuide?.active == true) {
      await _screenGuide?.stop();
      return;
    }
    if (_voice.listening || _voice.starting || _configuring) return;
    final controls = ReaderVoiceActions()..enable();
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !button.mounted || _voice.listening || _voice.starting ||
          ModalRoute.of(button)?.isCurrent == false) return;
      final labels = controls.collect().where((a) => a.choice.kind == 'tap')
          .map((a) => a.choice.label.trim()).where((s) => s.isNotEmpty && s.length <= 96)
          .toSet().take(20).join('. ');
      final code = ReaderLocalization.instance.locale.languageCode;
      await (_screenGuide ??= ReaderSpokenGuide()).speak(labels,
          code == 'ur' ? 'ur-PK' : code == 'ar' ? 'ar-SA' : 'en-US');
    } catch (_) {
      if (button.mounted) {
        ScaffoldMessenger.maybeOf(button)?.showSnackBar(SnackBar(content: Text(tr(button,
            'Device speech is unavailable. Install a local voice for this language or use TalkBack.'))));
      }
    } finally {
      controls.dispose();
    }
  }
  Future<void> _toggle() async {
    if (_voice.listening || _voice.starting || _languageRestartPending) { await _stopListening(); return; }
    final dialogContext = widget.navigatorKey.currentState?.overlay?.context;
    if (_configuring || dialogContext == null || ReaderVoiceCommands.navigation.value == null) return;
    if (ReaderVoiceCommands.canListen?.call() == false) return;
    if (!_consented) {
      _configuring = true;
      try {
        final route = DialogRoute<bool>(context: dialogContext, builder: (context) => AlertDialog(scrollable: true,
          title: Text(tr(context, 'Voice control')),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(context, 'Speak in English, Urdu or Arabic. No language selection is needed.')),
            const SizedBox(height: 12),
            Text(tr(context, 'Short microphone recordings are sent to your Quran server for speech recognition and are not saved. Recognized commands and current control labels are sent to Ollama; labels may include your own names.')),
            const SizedBox(height: 12),
            Text(tr(context, 'The microphone stays on during recitation until you stop it or leave the app. Use headphones to reduce playback being heard as commands. Say stop audio to stop recitation, or stop microphone to end voice control. Sensitive actions require confirmation.')),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr(context, 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr(context, 'Enable microphone')))]));
        final allowed = await Navigator.of(dialogContext, rootNavigator: true).push(route);
        await route.completed;
        if (allowed != true || !mounted) return;
        _consented = true;
      } finally { _configuring = false; }
    }
    if (!mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    await ReaderSpokenGuide.stopActive();
    _spokenLanguage = _interfaceLanguage;
    _aiAllowed = true;
    await _startListening(_interfaceLanguage, true);
  }
  Future<void> _dispatch(ReaderVoiceIntent intent) async {
    if (!mounted || _configuring || !_voice.listening || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    _cancelPendingAI();
    if (intent.command == ReaderVoiceCommand.stop) { await _stopListening(); return; }
    if (_confirming) {
      if (intent.target == 'voiceConfirm') widget.navigatorKey.currentState?.pop(true);
      if (intent.command == ReaderVoiceCommand.back) widget.navigatorKey.currentState?.pop(false);
      return;
    }
    if (intent.target == 'voiceConfirm') {
      final confirm = _actions.collect().where((item) => item.choice.kind == 'tap' &&
        ['confirm','yes','تصدیق','ہاں','نعم','تأكيد'].any((label) =>
          ReaderVoiceCommands.normalize(label) == ReaderVoiceCommands.normalize(item.choice.label))).toList();
      if (confirm.length != 1) return;
      intent = _controlIntent(confirm.single);
    }
    if (_dispatching && !['stopAudio','pauseAudio'].contains(intent.target)) return;
    final handler = ReaderVoiceCommands.navigation.value;
    if (handler == null) { await _voice.stop(); return; }
    _dispatching = true;
    try {
      var handled = false;
      if (intent.command == ReaderVoiceCommand.back) {
        handled = await widget.navigatorKey.currentState?.maybePop() ?? false;
      } else if (intent.target == 'voiceLanguage' && ['en','ur','ar'].contains(intent.query)) {
        await ReaderLocalization.instance.setLanguage(switch (intent.query) {
          'ur' => ReaderLanguage.urdu, 'ar' => ReaderLanguage.arabic, _ => ReaderLanguage.english});
        handled = true;
      } else if (intent.target == 'voiceAction') {
        final selected = _selectedActions.remove(intent.query);
        if (selected != null) {
          var allowed = !selected.action.needsConfirmation;
          final dialogContext = widget.navigatorKey.currentState?.overlay?.context;
          if (!allowed && dialogContext != null) {
            _confirming = true;
            try {
              final route = DialogRoute<bool>(context: dialogContext, builder: (context) => AlertDialog(scrollable: true,
                title: Text(tr(context, 'Confirm voice action')), content: Text(selected.action.choice.label),
                actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr(context, 'Cancel'))),
                  FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr(context, 'Confirm')))]));
              allowed = await Navigator.of(dialogContext, rootNavigator: true).push(route) == true;
              await route.completed;
            } finally { _confirming = false; }
            // Closing a confirmation route must restore the original semantics first.
            await WidgetsBinding.instance.endOfFrame;
          }
          if (!allowed || !_voice.listening) return;
          if (mounted && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
            handled = await _actions.perform(selected.action, value: selected.value, request: selected.request);
          }
        }
      }
      if (!handled && intent.target != 'voiceAction' && intent.target != 'voiceLanguage') handled = await handler(intent);
      if (mounted && !handled) _voice.unrecognized = true;
    } catch (_) {
      if (mounted) _voice.unrecognized = true;
    } finally {
      _dispatching = false;
      if (mounted) _showFeedback();
    }
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _voice.removeListener(_showFeedback);
    ReaderLocalization.instance.removeListener(_interfaceLanguageChanged);
    _actions.dispose();
    _screenGuide?.dispose();
    _aiBusy.dispose();
    if (widget.intentService == null) _intents.dispose();
    if (identical(ReaderVoiceCommands.toggleAssistant, _toggleCallback)) ReaderVoiceCommands.toggleAssistant = null;
    if (widget.voice == null) { _voice.dispose(); } else { unawaited(_voice.stop()); }
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => Listener(behavior: HitTestBehavior.translucent,
    onPointerDown: (_) { _cancelPendingAI(); }, child: widget.child);
}

class ReaderVoiceControlButton extends StatelessWidget {
  const ReaderVoiceControlButton({super.key});
  @override
  Widget build(BuildContext context) {
    final assistant = context.findAncestorStateOfType<_ReaderVoiceAssistantState>();
    if (assistant == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: Listenable.merge([assistant._voice, assistant._aiBusy, ReaderVoiceCommands.navigation]),
      builder: (context, _) {
        final voice = assistant._voice;
        final active = voice.listening || voice.starting || assistant._languageRestartPending;
        final label = tr(context, active ? 'Stop microphone' : 'Voice control');
        return Semantics(container: true, liveRegion: true, label: label, button: true,
          onLongPress: active ? null : () => assistant._readControls(context),
          onTap: assistant._toggle, excludeSemantics: true,
          child: IconButton(key: const ValueKey('reader-voice-toggle'),
            tooltip: label,
            onLongPress: active ? null : () => assistant._readControls(context),
            onPressed: ReaderVoiceCommands.navigation.value == null ? null : assistant._toggle,
            icon: assistant._aiBusy.value
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(active ? Icons.mic : Icons.mic_none,
                color: active ? Theme.of(context).colorScheme.error : null)));
      },
    );
  }
}
