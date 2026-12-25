import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../app/reader_localization.dart';
import '../../../../core/storage/reader_profile_store.dart';
import 'reader_scan_magnifier.dart';

class ReaderTouchGuard extends StatelessWidget {
  const ReaderTouchGuard({super.key, required this.locked, required this.onUnlock, required this.child, this.audioControls});
  final bool locked;
  final VoidCallback onUnlock;
  final Widget child;
  final Widget? audioControls;
  @override Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
    ExcludeSemantics(excluding: locked, child: AbsorbPointer(absorbing: locked, child: child)),
    if (locked) SafeArea(child: Align(alignment: Alignment.topCenter, child: Padding(
      padding: const EdgeInsets.all(16), child: Card(child: Padding(padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr(context, 'Reading controls locked'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          FilledButton.icon(onPressed: onUnlock, style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
            icon: const Icon(Icons.lock_open_rounded), label: Text(tr(context, 'Unlock reading controls'))),
          if (audioControls != null) audioControls!,
        ])))))),
  ]);
}

class ReaderAssistScope extends InheritedWidget {
  const ReaderAssistScope({super.key,required this.controls,required this.resetGeneration,required super.child});
  final List<Widget> Function(BuildContext) controls;
  final int resetGeneration;
  static ReaderAssistScope? of(BuildContext context)=>context.dependOnInheritedWidgetOfExactType<ReaderAssistScope>();
  @override bool updateShouldNotify(ReaderAssistScope old)=>old.controls!=controls || old.resetGeneration!=resetGeneration;
}

class ReaderZoomViewport extends StatefulWidget {
  const ReaderZoomViewport({
    super.key,
    required this.child,
    required this.onZoomChanged,
    this.rememberZoomKey,
    this.rulerPage,
    this.visibilityListenable,
    this.isCurrent,
  });

  final Widget child;
  final ValueChanged<bool> onZoomChanged;
  final String? rememberZoomKey;
  final String? rulerPage;
  final Listenable? visibilityListenable;
  final bool Function()? isCurrent;

  @override
  State<ReaderZoomViewport> createState() => _ReaderZoomViewportState();
}

class _ReaderZoomViewportState extends State<ReaderZoomViewport> {
  static const double _minZoomScale = 1;
  static const double _maxZoomScale = 4;
  static const double _zoomEpsilon = 0.01;

  late final TransformationController _transformationController;
  final String _zoomProfile = ReaderProfileStore.instance.activeId;
  bool _isZoomed = false;
  int _lastZoomPercent = 100;
  int? _assistReset;
  bool _atMaxZoom = false;
  bool _userChangedZoom = false;
  bool _magnifierEnabled = false;
  Drag? _pageDrag;
  Size _viewport = Size.zero;
  Timer? _saveTimer;
  static final _rulers = <String, ValueNotifier<({bool enabled, double position, double band})>>{};
  late ValueNotifier<({bool enabled, double position, double band})> _ruler;
  String _rulerScope = '';
  void _bindRuler() {
    final scope = '${ReaderProfileStore.instance.activeId}:${widget.rememberZoomKey}';
    if (_rulerScope == scope) return;
    if (_rulerScope.isNotEmpty) _ruler.removeListener(_rulerChanged);
    _rulerScope = scope;
    _ruler = _rulers.putIfAbsent(scope, () => ValueNotifier((enabled: false, position: .5, band: .07)));
    _ruler.addListener(_rulerChanged);
  }
  String get _guideKey => ReaderProfileStore.keyFor('reader.lastGuide.${widget.rememberZoomKey}', _zoomProfile);
  bool _adjustedGuide = false;
  Future<void> _restoreGuide() async {
    final page = widget.rulerPage;
    if (page == null || !(widget.isCurrent?.call() ?? true)) return;
    try {
      final data = (await SharedPreferences.getInstance()).getStringList(_guideKey);
      if (!mounted || _adjustedGuide || data == null || data.length != 3 || data.first != page ||
          widget.rulerPage != page || !(widget.isCurrent?.call() ?? true)) return;
      final position = double.tryParse(data[1]);
      final band = double.tryParse(data[2]);
      if (position != null && position >= .05 && position <= .95 && band != null && band >= .025 && band <= .25) {
        _ruler.value = (enabled: true, position: position, band: band);
      }
    } catch (_) {}
  }
  Future<void> _saveGuide() async {
    final page = widget.rulerPage;
    if (page == null) return;
    final value = _ruler.value;
    final key = _guideKey;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (value.enabled) {
        await prefs.setStringList(key, [page, '${value.position}', '${value.band}']);
      } else {
        await prefs.remove(key);
      }
    } catch (_) {}
  }
  void _rulerChanged() { if (mounted) setState(() {}); }
  Future<void> _showRuler() async {
    _adjustedGuide = true;
    await showModalBottomSheet<void>(context: context,
    showDragHandle: true, isScrollControlled: true,
    builder: (context) => SafeArea(child: SingleChildScrollView(child: Padding(
      padding: const EdgeInsets.all(20), child: ValueListenableBuilder(
        valueListenable: _ruler, builder: (context, value, _) => Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SwitchListTile(title: Text(tr(context, 'Reading ruler')), value: value.enabled,
              onChanged: ReaderAnalyticsService.instance.change('reader_zoom_viewport.on_changed', (enabled) => _ruler.value = (enabled: enabled, position: value.position, band: value.band))),
            Text(tr(context, 'Guide position')),
            Slider(value: value.position, min: .05, max: .95,
              onChanged: ReaderAnalyticsService.instance.change('reader_zoom_viewport.on_changed_2', (position) => _ruler.value = (enabled: true, position: position, band: value.band))),
            Text(tr(context, 'Reading band height')),
            Slider(value: value.band, min: .025, max: .25,
              onChanged: ReaderAnalyticsService.instance.change('reader_zoom_viewport.on_changed_3', (band) => _ruler.value = (enabled: true, position: value.position, band: band))),
            Text(tr(context, 'A screen guide, not an Ayah marker. Your scan stays unchanged.')),
          ]))))));
    if (mounted) await _saveGuide();
  }

  @override
  void initState() {
    super.initState();
    _bindRuler();
    _transformationController = TransformationController()
      ..addListener(_handleTransformChanged);
    widget.visibilityListenable?.addListener(_reportCurrentZoom);
    _reportMagnifier();
    if (widget.rememberZoomKey != null) unawaited(_restoreZoom());
    unawaited(_restoreGuide());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final generation=ReaderAssistScope.of(context)?.resetGeneration;
    if(_assistReset!=null && generation!=_assistReset) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if(mounted) _changeZoom(1); });
    }
    _assistReset=generation;
  }

  @override
  void didUpdateWidget(covariant ReaderZoomViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bindRuler();
    if (oldWidget.visibilityListenable != widget.visibilityListenable) {
      oldWidget.visibilityListenable?.removeListener(_reportCurrentZoom);
      widget.visibilityListenable?.addListener(_reportCurrentZoom);
    }
  }

  void _reportCurrentZoom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (widget.isCurrent?.call() ?? true)) {
        widget.onZoomChanged(_isZoomed);
        _ReaderMagnifierNotification(_magnifierEnabled || _isZoomed).dispatch(context);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _reportMagnifier() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (widget.isCurrent?.call() ?? true)) {
        _ReaderMagnifierNotification(_magnifierEnabled || _isZoomed).dispatch(context);
      }
    });
  }

  Future<void> _restoreZoom() async {
    try {
      final saved = (await SharedPreferences.getInstance())
          .getDouble(ReaderProfileStore.keyFor('reader.zoomScale.${widget.rememberZoomKey}', _zoomProfile));
      if (!mounted || _userChangedZoom || saved == null || !saved.isFinite) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_userChangedZoom) _setScale(saved);
      });
      if (mounted) setState(() {});
    } catch (_) { /* A zoom preference must not prevent reading. */ }
  }

  Future<void> _saveZoom() async {
    final key = widget.rememberZoomKey;
    final scale = _transformationController.value.getMaxScaleOnAxis();
    if (key == null || !scale.isFinite) return;
    try {
      await (await SharedPreferences.getInstance()).setDouble(
          ReaderProfileStore.keyFor('reader.zoomScale.$key', _zoomProfile), scale.clamp(_minZoomScale, _maxZoomScale));
    } catch (_) { /* Reading continues if local storage is unavailable. */ }
  }

  void _queueSave() {
    if (widget.rememberZoomKey == null) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 250), () => unawaited(_saveZoom()));
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _pageDrag?.cancel();
    _ruler.removeListener(_rulerChanged);
    widget.visibilityListenable?.removeListener(_reportCurrentZoom);
    if (_userChangedZoom) unawaited(_saveZoom());
    _transformationController.removeListener(_handleTransformChanged);
    if (_isZoomed && (widget.isCurrent?.call() ?? true)) widget.onZoomChanged(false);
    _transformationController.dispose();
    super.dispose();
  }

  void _handleTransformChanged() {
    final scale = _transformationController.value.getMaxScaleOnAxis();
    final zoomed = scale > 1 + _zoomEpsilon;
    final percent = (scale * 100).round();
    final atMax = scale >= _maxZoomScale - _zoomEpsilon;
    final changed = _isZoomed != zoomed;
    if (!changed && (widget.rememberZoomKey == null ||
        (_lastZoomPercent == percent && _atMaxZoom == atMax))) {
      return;
    }
    setState(() { _isZoomed = zoomed; _lastZoomPercent = percent; _atMaxZoom = atMax; });
    if (changed && (widget.isCurrent?.call() ?? true)) {
      widget.onZoomChanged(zoomed);
      _ReaderMagnifierNotification(_magnifierEnabled || _isZoomed).dispatch(context);
    }
  }

  void _setScale(double requested) {
    final scale = requested.clamp(_minZoomScale, _maxZoomScale).toDouble();
    _transformationController.value = Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(_viewport.width * (1 - scale) / 2,
          _viewport.height * (1 - scale) / 2, 0);
  }

  void _changeZoom(double scale) {
    _userChangedZoom = true;
    _setScale(scale);
    _queueSave();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final landscape = constraints.maxWidth > constraints.maxHeight;
      final scale = _transformationController.value.getMaxScaleOnAxis();
      final page = LayoutBuilder(builder: (context, pageConstraints) {
        _viewport = pageConstraints.biggest;
        return Stack(fit: StackFit.expand, children: [GestureDetector(
          onDoubleTap: ReaderAnalyticsService.instance.action('reader_zoom_viewport.on_double_tap', _isZoomed ? () => _changeZoom(1) : null),
          child: InteractiveViewer(
            transformationController: _transformationController,
            minScale: _minZoomScale,
            maxScale: _maxZoomScale,
            panEnabled: _isZoomed,
            scaleEnabled: true,
            onInteractionStart: (_) => _userChangedZoom = true,
            onInteractionEnd: ReaderAnalyticsService.instance.change('reader_zoom_viewport.on_interaction_end', (_) => _queueSave()),
            clipBehavior: Clip.hardEdge,
            boundaryMargin: const EdgeInsets.all(160),
            child: RawGestureDetector(
              gestures: _isZoomed || _magnifierEnabled ? const {} : {
                _ReaderPageDragGestureRecognizer: GestureRecognizerFactoryWithHandlers<_ReaderPageDragGestureRecognizer>(
                  _ReaderPageDragGestureRecognizer.new,
                  (recognizer) => recognizer
                    ..onStart = (details) {
                      _pageDrag?.cancel();
                      _pageDrag = Scrollable.maybeOf(context, axis: Axis.horizontal)?.position.drag(
                        details, () => _pageDrag = null);
                    }
                    ..onUpdate = (details) { _pageDrag?.update(details); }
                    ..onEnd = (details) { final drag = _pageDrag; _pageDrag = null; drag?.end(details); }
                    ..onCancel = () { final drag = _pageDrag; _pageDrag = null; drag?.cancel(); },
                ),
              },
              child: widget.child,
            ),
          ),
        ),
          if (_ruler.value.enabled && widget.rememberZoomKey != null) Positioned(
            top: (_viewport.height * (_ruler.value.position - _ruler.value.band / 2)).clamp(0, _viewport.height * (1 - _ruler.value.band)),
            left: 0, right: 0, height: _viewport.height * _ruler.value.band,
            child: IgnorePointer(child: DecoratedBox(key: const ValueKey('reader-reading-ruler'),
              decoration: BoxDecoration(border: Border.symmetric(horizontal: BorderSide(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: .7), width: 2)))))),
        ]);
      });
      if (widget.rememberZoomKey == null) return page;
      final readingControls = [
        ...?ReaderAssistScope.of(context)?.controls(context),
        IconButton(tooltip: tr(context, 'Line magnifier'),
          isSelected: _magnifierEnabled,
          onPressed: ReaderAnalyticsService.instance.action('reader_zoom_viewport.on_pressed', () {
            setState(() => _magnifierEnabled = !_magnifierEnabled);
            if (widget.isCurrent?.call() ?? true) {
              _ReaderMagnifierNotification(_magnifierEnabled || _isZoomed).dispatch(context);
            }
          }),
          icon: Icon(_magnifierEnabled ? Icons.zoom_out_map : Icons.manage_search)),
        IconButton(tooltip: tr(context, 'Reading ruler'),
          isSelected: _ruler.value.enabled,
          onPressed: ReaderAnalyticsService.instance.action('reader_zoom_viewport.show_ruler', _showRuler), icon: Icon(_ruler.value.enabled ? Icons.straighten : Icons.straighten_outlined)),
      ];
      final zoomControls = [
        IconButton(tooltip: tr(context, 'Zoom out'), constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: ReaderAnalyticsService.instance.action('reader_zoom_viewport.on_pressed_3', !_isZoomed ? null : () => _changeZoom(scale - 0.25)), icon: const Icon(Icons.remove)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text('${(scale * 100).round()}%', textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600))),
        IconButton(tooltip: tr(context, 'Zoom in'), constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: ReaderAnalyticsService.instance.action('reader_zoom_viewport.on_pressed_2', scale >= 4 - _zoomEpsilon ? null : () => _changeZoom(scale + 0.25)), icon: const Icon(Icons.add)),
        if (_isZoomed) IconButton(tooltip: tr(context, 'Reset zoom'),
          onPressed: ReaderAnalyticsService.instance.action('reader_zoom_viewport.on_pressed_4', () => _changeZoom(1)), icon: const Icon(Icons.center_focus_strong_outlined)),
      ];
      final scan = ReaderScanMagnifier(enabled: _magnifierEnabled,
        isCurrent: widget.isCurrent, child: page);
      final controls = SizedBox(width: landscape ? null : constraints.maxWidth,
          child: Card(elevation: 0, margin: const EdgeInsets.all(8),
            color: Theme.of(context).colorScheme.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
            child: Padding(
            padding: const EdgeInsets.all(6),
            child: IconButtonTheme(data: IconButtonThemeData(style: ButtonStyle(
              minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
              maximumSize: const WidgetStatePropertyAll(Size(48, 48)),
              shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
              backgroundColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected)
                ? Theme.of(context).colorScheme.primaryContainer : Colors.transparent))),
            child: landscape
              ? SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ...readingControls,
                  Padding(padding: const EdgeInsets.symmetric(vertical: 6),
                    child: SizedBox(width: 28, height: 1,
                      child: ColoredBox(color: Theme.of(context).colorScheme.outlineVariant))),
                  ...zoomControls]))
              : Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12, runSpacing: 4, children: [
                    Row(mainAxisSize: MainAxisSize.min, children: readingControls),
                    DecoratedBox(decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: zoomControls)),
                  ])),
          )));
      if (!landscape) return Column(children: [Expanded(child: scan), controls]);
      return CustomMultiChildLayout(
        delegate: _CenteredSpreadLayout(Directionality.of(context)),
        children: [
          LayoutId(id: 'scan', child: scan),
          LayoutId(id: 'controls', child: controls),
        ],
      );
    });
  }
}

class _CenteredSpreadLayout extends MultiChildLayoutDelegate {
  _CenteredSpreadLayout(this.direction);
  final TextDirection direction;

  @override
  void performLayout(Size size) {
    final controls = layoutChild('controls', BoxConstraints(
      maxWidth: size.width / 2, maxHeight: size.height,
    ));
    final side = controls.width;
    layoutChild('scan', BoxConstraints.tight(Size(size.width - 2 * side, size.height)));
    positionChild('scan', Offset(side, 0));
    positionChild('controls', Offset(
      direction == TextDirection.rtl ? 0 : size.width - side,
      (size.height - controls.height) / 2,
    ));
  }

  @override
  bool shouldRelayout(_CenteredSpreadLayout oldDelegate) => direction != oldDelegate.direction;
}

class ReaderMagnifierPageLock extends StatefulWidget {
  const ReaderMagnifierPageLock({super.key, required this.builder});
  final Widget Function(ScrollPhysics? physics) builder;

  @override
  State<ReaderMagnifierPageLock> createState() => _ReaderMagnifierPageLockState();
}

class _ReaderMagnifierPageLockState extends State<ReaderMagnifierPageLock> {
  bool _locked = false;
  bool _paging = false;
  bool? _pendingLock;

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(
    onNotification: (notification) {
      if (notification.depth == 0 && notification.metrics.axis == Axis.horizontal) {
        if (notification is ScrollStartNotification) _paging = true;
        if (notification is ScrollEndNotification) {
          _paging = false;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _paging) return;
            final pending = _pendingLock;
            _pendingLock = null;
            if (pending != null && pending != _locked) setState(() => _locked = pending);
          });
        }
      }
      return false;
    },
    child: NotificationListener<_ReaderMagnifierNotification>(
      onNotification: (notification) {
        _pendingLock = notification.active;
        if (!_paging && _locked != notification.active) {
          setState(() => _locked = notification.active);
          _pendingLock = null;
        }
        return true;
      },
      child: widget.builder(_locked ? const NeverScrollableScrollPhysics() : null),
    ),
  );
}

class _ReaderPageDragGestureRecognizer extends HorizontalDragGestureRecognizer {
  int? _pointer;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer != null) {
      resolve(GestureDisposition.rejected);
      return;
    }
    _pointer = event.pointer;
    super.addAllowedPointer(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointer = null;
    super.didStopTrackingLastPointer(pointer);
  }
}

class _ReaderMagnifierNotification extends Notification {
  const _ReaderMagnifierNotification(this.active);
  final bool active;
}
