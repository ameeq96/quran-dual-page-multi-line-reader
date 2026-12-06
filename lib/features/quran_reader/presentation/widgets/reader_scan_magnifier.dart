import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../app/reader_localization.dart';

class ReaderScanMagnifier extends StatefulWidget {
  const ReaderScanMagnifier({super.key, required this.child, required this.enabled,
    this.isCurrent});
  final Widget child;
  final bool enabled;
  final bool Function()? isCurrent;
  @override
  State<ReaderScanMagnifier> createState() => _ReaderScanMagnifierState();
}

class _ReaderScanMagnifierState extends State<ReaderScanMagnifier> {
  final _boundary = GlobalKey();
  ui.Image? _image;
  Offset _focus = const Offset(.5, .5);
  double _magnification = 2;
  bool _capturing = false;
  bool _failed = false;
  int _generation = 0;
  bool get _visible => widget.enabled && (widget.isCurrent?.call() ?? true);
  String _t(String text) => tr(context, text);

  @override
  void didUpdateWidget(covariant ReaderScanMagnifier oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.child != widget.child || oldWidget.enabled != widget.enabled) {
      _generation++;
      _image?.dispose();
      _image = null;
      _failed = false;
    }
  }
  Future<void> _capture() async {
    if (!_visible || _capturing) return;
    _capturing = true;
    final generation = _generation;
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !_visible || generation != _generation) return;
      final boundary = _boundary.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary || boundary.size.isEmpty) return;
      final ratio = math.min(MediaQuery.devicePixelRatioOf(context),
        2048 / math.max(boundary.size.width, boundary.size.height)).clamp(.25, 3).toDouble();
      final image = await boundary.toImage(pixelRatio: ratio);
      if (!mounted || !_visible || generation != _generation) { image.dispose(); return; }
      final previous = _image;
      setState(() { _image = image; _failed = false; });
      previous?.dispose();
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _failed = true);
    } finally { _capturing = false; }
  }
  void _move(Offset point, Size size, {bool refresh = false}) {
    if (!_visible || size.isEmpty) return;
    setState(() => _focus = Offset((point.dx / size.width).clamp(0, 1).toDouble(),
      (point.dy / size.height).clamp(0, 1).toDouble()));
    if (refresh || _image == null) _capture();
  }
  @override
  void dispose() { _generation++; _image?.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final visible = _visible;
    final lensHeight = (constraints.maxHeight * .23).clamp(56.0, 120.0);
    return Column(children: [
      Expanded(child: LayoutBuilder(builder: (context, bounds) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanDown: visible ? (event) => _move(event.localPosition, bounds.biggest, refresh: true) : null,
        onPanUpdate: visible ? (event) => _move(event.localPosition, bounds.biggest) : null,
        child: AbsorbPointer(absorbing: visible, child: RepaintBoundary(key: _boundary,
          child: widget.child)),
      ))),
      if (visible) Material(color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(key: const ValueKey('reader-scan-magnifier-strip'), height: lensHeight,
            width: double.infinity, child: _image == null
              ? Center(child: Padding(padding: const EdgeInsets.all(8), child: Text(_t(_failed
                ? 'Magnifier could not capture this page. Try refresh.'
                : 'Touch the scan to magnify a line.'), maxLines: 2, overflow: TextOverflow.ellipsis)))
              : Semantics(label: _t('Magnified original scan'), image: true,
                child: CustomPaint(painter: _ScanLensPainter(_image!, _focus, _magnification)))),
          Row(children: [
            IconButton(onPressed: ReaderAnalyticsService.instance.action('reader_scan_magnifier.on_pressed', _capture), tooltip: _t('Refresh magnifier'), icon: const Icon(Icons.refresh)),
            Expanded(child: Slider(value: _magnification, min: 1.5, max: 4, divisions: 5,
              label: '${_magnification.toStringAsFixed(1)}x',
              onChanged: ReaderAnalyticsService.instance.change('reader_scan_magnifier.on_changed', (value) => setState(() => _magnification = value)))),
            Padding(padding: const EdgeInsetsDirectional.only(end: 12),
              child: Text('${_magnification.toStringAsFixed(1)}x')),
          ]),
        ])),
    ]);
  });
}

class _ScanLensPainter extends CustomPainter {
  _ScanLensPainter(this.image, this.focus, this.magnification);
  final ui.Image image;
  final Offset focus;
  final double magnification;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final width = math.min(image.width / magnification, image.height * size.width / size.height);
    final height = width * size.height / size.width;
    final left = (focus.dx * image.width - width / 2).clamp(0, image.width - width).toDouble();
    final top = (focus.dy * image.height - height / 2).clamp(0, image.height - height).toDouble();
    canvas.drawImageRect(image, Rect.fromLTWH(left, top, width, height), Offset.zero & size,
      Paint()..filterQuality = FilterQuality.high);
  }
  @override
  bool shouldRepaint(covariant _ScanLensPainter old) => old.image != image ||
    old.focus != focus || old.magnification != magnification;
}
