import '../../app/reader_extra_translations.dart';
import 'reader_search_matcher.dart';
import 'package:flutter/rendering.dart';
import 'dart:ui' show Tristate, CheckedState;
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'reader_voice_commands.dart';
import 'reader_voice_intent_service.dart';

class ReaderVoiceAction {
  ReaderVoiceAction(this.choice, this.node, this.owner, this.action, {String? labelContext})
      : _labelContext = labelContext ?? choice.label;
  final ReaderVoiceChoice choice;
  final SemanticsNode node;
  final SemanticsOwner owner;
  final SemanticsAction action;
  final String _labelContext;
  bool get needsConfirmation => RegExp(
    r'delete|remove|restore|reset|share|send|submit|export|download|invite|purchase|payment|consent|analytics|allow|حذف|مٹا|بحال|بھیج|شیئر|ڈاؤن|اجازت|حذف|مشاركة|ارسال|إرسال|تنزيل|سماح',
    caseSensitive: false).hasMatch(_labelContext) &&
    !['reset zoom', 'زوم ری سیٹ کریں', 'إعادة ضبط التكبير'].contains(choice.label.toLowerCase());
}

/// Only current, enabled Flutter controls are offered. Input values are never collected.
class ReaderVoiceActions {
  static final _variantsByLabel = _indexTranslations();

  static Map<String, Set<String>> _indexTranslations() {
    final index = <String, Set<String>>{};
    for (final entry in readerExtraTranslations.entries) {
      final variants = [entry.key, entry.value.$1, readerArabicTranslations[entry.key] ?? entry.value.$2];
      for (final label in variants) {
        final key = ReaderVoiceCommands.normalize(label);
        (index[key] ??= <String>{}).addAll(variants);
      }
    }
    return index;
  }

  SemanticsHandle? _handle;
  void enable() { _handle ??= SemanticsBinding.instance.ensureSemantics(); }
  void dispose() { _handle?.dispose(); _handle = null; }

  List<ReaderVoiceAction> collect() {
    final result = <ReaderVoiceAction>[];
    for (final view in RendererBinding.instance.renderViews) {
      final owner = view.owner?.semanticsOwner;
      final root = owner?.rootSemanticsNode;
      if (owner == null || root == null) continue;
      void visit(SemanticsNode node, [String parentLabel = '']) {
        final data = node.getSemanticsData();
        final flags = data.flagsCollection;
        if (flags.isHidden || flags.isObscured || flags.isEnabled == Tristate.isFalse) return;
        final context = (data.label.trim().isEmpty ? data.hint : data.label).trim();
        var label = context.split('\n').first.trim();
        if (label.length > 128) label = label.substring(0,128);
        if (label.isEmpty && flags.isTextField) label = 'Text input field';
        if (label.isEmpty && data.hasAction(SemanticsAction.increase)) label = parentLabel.isEmpty ? 'Adjustment slider' : parentLabel;
        if (label.isNotEmpty && label.length <= 128 && !node.rect.isEmpty) {
          final actions = <String, SemanticsAction>{
            if (data.hasAction(SemanticsAction.tap)) 'tap': SemanticsAction.tap,
            if (data.hasAction(SemanticsAction.increase)) 'increase': SemanticsAction.increase,
            if (data.hasAction(SemanticsAction.decrease)) 'decrease': SemanticsAction.decrease,
            if (flags.isTextField && !flags.isReadOnly) 'setText': SemanticsAction.setText,
          };
          if (data.hasAction(SemanticsAction.increase) && RegExp(r'[%٪]').hasMatch(data.value)) {
            actions['setText'] = SemanticsAction.increase;
          }
          for (final entry in actions.entries) {
            result.add(ReaderVoiceAction(ReaderVoiceChoice('n${node.id}-${entry.key}', label, entry.key), node, owner, entry.value, labelContext: context));
          }
        }
        for (final entry in const {'scrollDown': SemanticsAction.scrollDown, 'scrollUp': SemanticsAction.scrollUp}.entries) {
          if (data.hasAction(entry.value)) {
            result.add(ReaderVoiceAction(
              ReaderVoiceChoice('n${node.id}-${entry.key}', entry.key == 'scrollDown' ? 'Scroll down' : 'Scroll up', entry.key), node, owner, entry.value));
          }
        }
        node.visitChildren((child) { visit(child, context.isEmpty ? parentLabel : context); return true; });
      }
      visit(root);
    }
    return result.take(96).toList();
  }

  ReaderVoiceAction? match(String text, List<ReaderVoiceAction> choices) {
    var target = ReaderVoiceCommands.normalize(text);
    if (RegExp(r'\b(do not|dont|never)\b|مت |نہیں|لا ').hasMatch(target)) return null;
    Iterable<String> labels(ReaderVoiceAction choice) sync* {
      yield choice.choice.label;
      yield choice.choice.label.replaceAll(RegExp("['’]"), '');
      final variants = _variantsByLabel[ReaderVoiceCommands.normalize(choice.choice.label)];
      if (variants != null) yield* variants;
    }
    bool same(ReaderVoiceAction choice) => labels(choice).any((label) => ReaderVoiceCommands.normalize(label) == target);
    final percentage = RegExp(r'^(?:set |make |اضبط )?(.+?)(?: to| پر)? (\d{1,3})(?:\s*[%٪]| percent| فیصد| بالمئه)?$').firstMatch(target);
    if (percentage != null && int.parse(percentage.group(2)!) <= 100) {
      final inputs = choices.where((choice) => choice.choice.kind == 'setText' &&
        choice.action == SemanticsAction.increase && labels(choice).any((label) =>
          ReaderSearchMatcher.score(percentage.group(1)!,[label]) >= 350)).toList();
      if (inputs.length == 1) return inputs.single;
    }
    final spokenNumber = ReaderVoiceCommands.spokenNumber(target);
    if (spokenNumber != null) {
      final numbered = choices.where((choice) => choice.choice.kind == 'tap' &&
        (choice.choice.label == '$spokenNumber' || RegExp('^$spokenNumber[. ]').hasMatch(choice.choice.label))).toList();
      if (numbered.length == 1) return numbered.single;
    }
    if (const ['رات','راد','رعد'].contains(target)) target = 'raad';
    final exact = choices.where((choice) => choice.choice.kind == 'tap' &&
      same(choice)).toList();
    if (exact.length == 1) return exact.single;
    if (exact.length > 1) return null;
    for (final prefix in ['please ', 'turn on ', 'turn off ', 'enable ', 'disable ', 'tap on ', 'click on ', 'press on ', 'tap ', 'click ', 'press ', 'select ', 'open ', 'the ', 'افتح ', 'اضغط على ', 'اضغط ', 'اختر ']) {
      final normalized = '${ReaderVoiceCommands.normalize(prefix)} ';
      if (target.startsWith(normalized)) target = target.substring(normalized.length);
    }
    for (final suffix in [' on', ' off', ' please', ' چالو کرو', ' بند کرو', ' فعال کرو', ' کھولو', ' کھول دو', ' دباؤ', ' دبا دو', ' دبائیں', ' منتخب کرو', ' کو کھولو']) {
      final normalized = ' ${ReaderVoiceCommands.normalize(suffix)}';
      if (target.endsWith(normalized)) { target = target.substring(0, target.length - normalized.length); break; }
    }
    final ordinal = RegExp(r'^(first|second|third|پہلا|دوسرا|تیسرا|الاول|الثانی|الثالث) (.+)$').firstMatch(target);
    if (ordinal != null) target = ordinal.group(2)!;
    final matches = choices.where((choice) => choice.choice.kind == 'tap' &&
      same(choice)).toList();
    if (ordinal != null) {
      final index = const ['first','پہلا','الاول'].contains(ordinal.group(1)) ? 0
        : const ['second','دوسرا','الثانی'].contains(ordinal.group(1)) ? 1 : 2;
      return matches.length > index ? matches[index] : null;
    }
    if (matches.length == 1) return matches.single;
    if (matches.isNotEmpty || target.length < 3) return null;
    final candidates = <({ReaderVoiceAction action,int score})>[];
    for (final choice in choices.where((c) => c.choice.kind == 'tap' && !c.needsConfirmation)) {
      final score = ReaderSearchMatcher.score(target,labels(choice));
      if (score >= 350 || (score >= 180 && RegExp(r'^\d+[. ]').hasMatch(choice.choice.label))) candidates.add((action:choice,score:score));
    }
    candidates.sort((a,b)=>b.score.compareTo(a.score));
    if (candidates.isEmpty || (candidates.length > 1 && candidates[0].score == candidates[1].score)) return null;
    return candidates.first.action;
  }

  int screenStamp() {
    final markers = <Object>[];
    for (final view in RendererBinding.instance.renderViews) {
      void visit(SemanticsNode node) {
        final data = node.getSemanticsData();
        if (data.flagsCollection.isHidden || data.flagsCollection.isObscured) return;
        if (data.flagsCollection.isHeader || data.hasAction(SemanticsAction.tap) ||
            data.hasAction(SemanticsAction.setText) || data.hasAction(SemanticsAction.increase)) {
          markers.addAll([node.id, data.label, if (data.flagsCollection.isTextField) data.value, data.flagsCollection.toString()]);
        }
        node.visitChildren((child) { visit(child); return true; });
      }
      final root = view.owner?.semanticsOwner?.rootSemanticsNode;
      if (root != null) visit(root);
    }
    return Object.hashAll(markers);
  }

  Future<bool> perform(ReaderVoiceAction selected, {String? value, String? request}) async {
    final current = collect().where((entry) => entry.choice.id == selected.choice.id);
    if (current.length != 1 || !identical(current.single.node, selected.node) ||
        !identical(current.single.owner, selected.owner) || current.single.choice.label != selected.choice.label ||
        current.single._labelContext != selected._labelContext) { return false; }
    if (selected.choice.kind == 'setText' && selected.action == SemanticsAction.increase) {
      final input = ReaderVoiceCommands.normalize(value ?? request ?? '');
      final number = RegExp(r'\d{1,3}').firstMatch(input);
      final desired = number == null ? null : int.tryParse(number.group(0)!);
      if (desired == null || desired > 100) return false;
      double? percent(String text) => double.tryParse(ReaderVoiceCommands.normalize(text).replaceAll(RegExp(r'[%٪\s]'),''));
      for (var step = 0; step < 100; step++) {
        final current = collect().where((entry) => entry.choice.id == selected.choice.id);
        if (current.length != 1 || !identical(current.single.node,selected.node)) return false;
        final data = selected.node.getSemanticsData();
        final before = percent(data.value);
        if (before == null) return false;
        if ((before - desired).abs() < .51) return true;
        final increasing = desired > before;
        final next = percent(increasing ? data.increasedValue : data.decreasedValue);
        if (next == null || next == before || (desired-next).abs() >= (desired-before).abs()) return false;
        selected.owner.performAction(selected.node.id,increasing ? SemanticsAction.increase : SemanticsAction.decrease);
        await WidgetsBinding.instance.endOfFrame;
      }
      return false;
    }
    if (selected.action == SemanticsAction.tap && request != null) {
      final words = ' ${ReaderVoiceCommands.normalize(request)} ';
      bool has(List<String> terms) => terms.any((term) => words.contains(' ${ReaderVoiceCommands.normalize(term)} '));
      final desired = has(['turn off','switch off','disable','بند','غیر فعال','تعطيل','اوقف','إيقاف','عطل']) || RegExp(r' off(?: please)? $').hasMatch(words) ? false
        : has(['open','افتح','کھولو','کھول دو','turn on','switch on','enable','چالو','فعال','چلاؤ','چلاو','تشغيل','تفعيل','شغل','فعل']) || RegExp(r' on(?: please)? $').hasMatch(words) ? true : null;
      final flags = selected.node.getSemanticsData().flagsCollection;
      final current = switch (flags.isToggled) {
        Tristate.isTrue => true, Tristate.isFalse => false,
        _ => switch (flags.isChecked) { CheckedState.isTrue => true, CheckedState.isFalse => false, _ => null },
      };
      if (desired != null && current == desired) return true;
    }
    if (selected.action == SemanticsAction.setText && (value == null || value.length > 160)) return false;
    if (selected.action == SemanticsAction.setText && !selected.node.getSemanticsData().hasAction(SemanticsAction.setText)) {
      if (!selected.node.getSemanticsData().hasAction(SemanticsAction.tap)) return false;
      selected.owner.performAction(selected.node.id, SemanticsAction.tap);
      await WidgetsBinding.instance.endOfFrame;
      final focused = collect().where((entry) => entry.choice.id == selected.choice.id);
      if (focused.length != 1 || !identical(focused.single.node, selected.node) ||
          !selected.node.getSemanticsData().hasAction(SemanticsAction.setText)) { return false; }
    }
    selected.owner.performAction(selected.node.id, selected.action, value);
    return true;
  }
}
