import 'dart:async';
import '../../../../core/services/reader_search_matcher.dart';
import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'package:flutter/material.dart';

import '../../../../app/reader_localization.dart';

/// Searchable selection using the same values, labels and callbacks as a dropdown.
class ReaderSearchableDropdown<T> extends FormField<T> {
  ReaderSearchableDropdown({
    super.key,
    T? initialValue,
    T? value,
    required this.items,
    required this.onChanged,
    this.decoration = const InputDecoration(),
    this.isExpanded = true,
    this.menuMaxHeight,
    this.borderRadius,
    this.dropdownColor,
    this.icon,
    this.underline,
    this.selectedItemBuilder,
    super.validator,
    super.onSaved,
    super.autovalidateMode,
  }) : super(
          initialValue: initialValue ?? value,
          enabled: onChanged != null && items != null && items.isNotEmpty,
          builder: (state) =>
              (state as _ReaderSearchableDropdownState<T>)._build(),
        );

  final List<DropdownMenuItem<T>>? items;
  final ValueChanged<T?>? onChanged;
  final InputDecoration decoration;
  final bool isExpanded;
  final double? menuMaxHeight;
  final BorderRadius? borderRadius;
  final Color? dropdownColor;
  final Widget? icon;
  final Widget? underline;
  final DropdownButtonBuilder? selectedItemBuilder;

  static Future<V?> showOptions<V>(
    BuildContext context, {
    required List<DropdownMenuItem<V>> items,
    V? selected,
    String? title,
  }) =>
      showDialog<V>(
          context: context,
          builder: (_) => _SearchableOptions<V>(
              items: items, selected: selected, title: title));

  @override
  FormFieldState<T> createState() => _ReaderSearchableDropdownState<T>();
}

class _ReaderSearchableDropdownState<T> extends FormFieldState<T> {
  ReaderSearchableDropdown<T> get _dropdown =>
      widget as ReaderSearchableDropdown<T>;
  bool _opening = false;

  @override
  void didUpdateWidget(covariant ReaderSearchableDropdown<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue) {
      setValue(widget.initialValue);
    }
  }

  @override
  void reset() {
    super.reset();
    _dropdown.onChanged?.call(value);
  }

  Future<void> _open() async {
    if (!widget.enabled || _opening) return;
    _opening = true;
    try {
      final selected = await showDialog<T>(
        context: context,
        builder: (_) => _SearchableOptions<T>(
          items: List.of(_dropdown.items!),
          selected: value,
          title: _dropdown.decoration.labelText,
          borderRadius: _dropdown.borderRadius,
          backgroundColor: _dropdown.dropdownColor,
          maxHeight: _dropdown.menuMaxHeight,
        ),
      );
      if (!mounted || selected == null || !widget.enabled) return;
      final matching = _dropdown.items!
          .where((item) => item.value == selected && item.enabled);
      if (matching.isEmpty) return;
      final item = matching.first;
      didChange(selected);
      item.onTap?.call();
      _dropdown.onChanged?.call(selected);
    } finally {
      _opening = false;
    }
  }

  Widget _build() {
    final dropdown = _dropdown;
    final items = dropdown.items ?? <DropdownMenuItem<T>>[];
    final index = items.indexWhere((item) => item.value == value);
    final selectedWidgets = dropdown.selectedItemBuilder?.call(context);
    final selected = index < 0
        ? null
        : selectedWidgets != null
            ? selectedWidgets[index]
            : items[index].child;
    final decoration = dropdown.decoration.copyWith(
      enabled: widget.enabled,
      errorText: errorText ?? dropdown.decoration.errorText,
      suffixIcon: dropdown.decoration.suffixIcon ??
          dropdown.icon ??
          const Icon(Icons.expand_more_rounded),
    );
    return Semantics(
      container: true,
      button: true,
      enabled: widget.enabled,
      child: InkWell(
        onTap: ReaderAnalyticsService.instance.action('reader_searchable_dropdown.on_tap', widget.enabled ? _open : null),
        borderRadius: dropdown.borderRadius ?? BorderRadius.circular(12),
        child: InputDecorator(
          decoration: dropdown.underline == null
              ? decoration
              : decoration.copyWith(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  disabledBorder: InputBorder.none),
          isEmpty: selected == null,
          child: DefaultTextStyle.merge(
            style: TextStyle(
                color: widget.enabled ? null : Theme.of(context).disabledColor),
            child: selected ?? const SizedBox(height: 24),
          ),
        ),
      ),
    );
  }
}

String _dropdownText(Widget widget) {
  if (widget is Text) {
    return widget.data ?? widget.textSpan?.toPlainText() ?? '';
  }
  if (widget is RichText) return widget.text.toPlainText();
  if (widget is SingleChildRenderObjectWidget && widget.child != null) {
    return _dropdownText(widget.child!);
  }
  if (widget is MultiChildRenderObjectWidget) {
    return widget.children.map(_dropdownText).join(' ');
  }
  if (widget is ProxyWidget) return _dropdownText(widget.child);
  return '';
}



String _selectorText(
        BuildContext context, String english, String urdu, String arabic) =>
    switch (ReaderLocalizationScope.of(context).language) {
      ReaderLanguage.urdu => urdu,
      ReaderLanguage.arabic => arabic,
      _ => english,
    };

class _SearchableOptions<T> extends StatefulWidget {
  const _SearchableOptions(
      {required this.items,
      required this.selected,
      this.title,
      this.borderRadius,
      this.backgroundColor,
      this.maxHeight});
  final List<DropdownMenuItem<T>> items;
  final T? selected;
  final String? title;
  final BorderRadius? borderRadius;
  final Color? backgroundColor;
  final double? maxHeight;

  @override
  State<_SearchableOptions<T>> createState() => _SearchableOptionsState<T>();
}

class _SearchableOptionsState<T> extends State<_SearchableOptions<T>> {
  String _query = '';
  final _text = TextEditingController();
  List<String> _recent = const [];
  String get _historyScope => 'selector:${widget.title ?? ''}:${widget.items.map((item) => item.value).take(120).join(',')}';
  @override void initState() {
    super.initState();
    unawaited(ReaderSearchHistory.read(_historyScope).then((value) { if (mounted) setState(() => _recent = value); }));
  }
  @override void dispose() { _text.dispose(); super.dispose(); }


  @override
  Widget build(BuildContext context) {
    final searchLabel = _selectorText(context, 'Search', 'تلاش کریں', 'بحث');
    final options = ReaderSearchMatcher.rank(widget.items, _query,
        (item) => [_dropdownText(item.child), '${item.value ?? ''}']);
    return Dialog(
      backgroundColor: widget.backgroundColor,
      shape: RoundedRectangleBorder(
          borderRadius: widget.borderRadius ?? BorderRadius.circular(20)),
      child: SizedBox(
        width: 480,
        height: widget.maxHeight == null
            ? MediaQuery.sizeOf(context).height * 0.7
            : widget.maxHeight!
                .clamp(0, MediaQuery.sizeOf(context).height * 0.7)
                .toDouble(),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: LayoutBuilder(builder: (context, constraints) {
            final header = Material(
              color: widget.backgroundColor ??
                  Theme.of(context).dialogTheme.backgroundColor ??
                  Theme.of(context).colorScheme.surfaceContainerHigh,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Expanded(
                      child: Text(widget.title ?? searchLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge)),
                  IconButton(
                    tooltip:
                        MaterialLocalizations.of(context).closeButtonTooltip,
                    onPressed: ReaderAnalyticsService.instance.action('reader_searchable_dropdown.on_pressed', () => Navigator.pop(context)),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ]),
                const SizedBox(height: 8),
                TextField(
                  controller: _text,
                  autofocus: true,
                  decoration: InputDecoration(
                      labelText: searchLabel,
                      prefixIcon: const Icon(Icons.search_rounded)),
                  onChanged: ReaderAnalyticsService.instance.change('reader_searchable_dropdown.on_changed', (value) => setState(() => _query = value)),
                ),
                const SizedBox(height: 8),
                if (_query.isEmpty && _recent.isNotEmpty) Wrap(spacing: 6, runSpacing: 4, children: [
                  for (final query in _recent) ActionChip(avatar: const Icon(Icons.history, size: 16),
                    label: Text(query, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onPressed: () { _text.text = query; setState(() => _query = query); }),
                  IconButton(tooltip: tr(context, 'Clear recent searches'), icon: const Icon(Icons.history_toggle_off),
                    onPressed: () { unawaited(ReaderSearchHistory.clear(_historyScope)); setState(() => _recent = const []); }),
                ]),
                if (_query.isNotEmpty && options.isNotEmpty && !options.any((item) => ReaderSearchMatcher.normalize(_dropdownText(item.child)).contains(ReaderSearchMatcher.normalize(_query))))
                  Text(tr(context, 'Similar matches — choose a result below.')),
              ]),
            );
            return CustomScrollView(slivers: [
              if (constraints.maxHeight >= 240)
                PinnedHeaderSliver(child: header)
              else
                SliverToBoxAdapter(child: header),
              if (options.isEmpty)
                SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                        child: Text(_selectorText(context, 'No results found',
                            'کوئی نتیجہ نہیں ملا', 'لم يتم العثور على نتائج'))))
              else
                SliverList.builder(
                  itemCount: options.length,
                  itemBuilder: (context, index) {
                    final item = options[index];
                    return ListTile(
                      enabled: item.enabled,
                      selected: item.value == widget.selected,
                      title: item.child,
                      trailing: item.value == widget.selected
                          ? const Icon(Icons.check_rounded)
                          : null,
                      onTap: ReaderAnalyticsService.instance.action('reader_searchable_dropdown.on_tap_2', item.enabled
                          ? () { unawaited(ReaderSearchHistory.remember(_historyScope, _query)); Navigator.pop(context, item.value); }
                          : null),
                    );
                  },
                ),
            ]);
          }),
        ),
      ),
    );
  }
}
