import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../app/app_theme.dart';

/// Everything that goes on a shared ayah image.
@immutable
class AyahShareContent {
  const AyahShareContent({
    required this.arabic,
    required this.reference,
    this.referenceRtl = false,
    this.referenceFontFamily,
    this.translation,
    this.translationRtl = false,
    this.translationFontFamily,
    this.sourceNote,
  });

  /// The ayah, drawn exactly as given.
  final String arabic;

  /// Surah name and ayah number, already in the interface language.
  final String reference;
  final bool referenceRtl;
  final String? referenceFontFamily;

  /// A bundled translation, or null to show the Arabic alone.
  final String? translation;
  final bool translationRtl;
  final String? translationFontFamily;

  /// Small attribution line for the text sources.
  final String? sourceNote;
}

@immutable
class AyahShareImage {
  const AyahShareImage({
    required this.png,
    required this.width,
    required this.height,
  });

  final Uint8List png;
  final int width;
  final int height;
}

/// Measured layout of a share card. Exposed so tests can prove that no text
/// is clipped without rasterising anything.
class AyahShareLayout {
  AyahShareLayout._({
    required this.height,
    required this.arabicFontSize,
    required this.panel,
    required this.arabic,
    required this.reference,
    required this.translation,
    required this.footer,
    required this.source,
    required this.contentTop,
  });

  final int height;
  final double arabicFontSize;
  final Rect panel;
  final TextPainter arabic;
  final TextPainter reference;
  final TextPainter? translation;
  final TextPainter footer;
  final TextPainter? source;
  final double contentTop;

  /// Bottom edge of the last line of text inside the panel.
  double get contentBottom =>
      contentTop +
      AyahShareCard._ornamentBlock +
      arabic.height +
      AyahShareCard._dividerBlock +
      reference.height +
      (translation == null
          ? 0
          : AyahShareCard._translationGap + translation!.height);

  /// True when every paragraph fits inside the panel, uncut.
  bool get fits =>
      contentTop >= panel.top + AyahShareCard._panelPadding - 0.5 &&
      contentBottom <= panel.bottom - AyahShareCard._panelPadding + 0.5 &&
      !arabic.didExceedMaxLines &&
      !(translation?.didExceedMaxLines ?? false) &&
      arabic.width <= AyahShareCard.textWidth + 0.5 &&
      (translation?.width ?? 0) <= AyahShareCard.textWidth + 0.5;
}

/// Draws an ayah as a shareable image in the app's emerald and gold design
/// language: an emerald gradient frame, an ivory panel with a fine gold rule,
/// the ayah, its reference, an optional translation and a small app footer.
///
/// The Arabic is never altered, truncated or clipped. Short ayahs are set
/// large; longer ones step down in size, and beyond that the card simply
/// grows taller.
abstract final class AyahShareCard {
  static const String footerText =
      'Quran Pak 16 Line: Dual Page · quranreading.online';

  static const int width = 1080;
  static const int minHeight = 1080;
  static const int maxHeight = 8192;

  static const double _margin = 44;
  static const double _panelPadding = 84;
  static const double _ornamentBlock = 96;
  static const double _dividerBlock = 104;
  static const double _translationGap = 30;
  static const double _footerBlock = 132;

  /// Width available to every paragraph.
  static const double textWidth = width - _margin * 2 - _panelPadding * 2;

  static const List<double> _arabicSizes = <double>[64, 58, 52, 46, 42, 38, 34];
  static const int _comfortableArabicLines = 7;

  static TextPainter _paragraph(
    String text, {
    required double size,
    required Color color,
    required double height,
    bool rtl = false,
    TextAlign align = TextAlign.center,
    FontWeight weight = FontWeight.w400,
    String? family,
    List<String>? fallback,
    double maxWidth = textWidth,
  }) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: size,
          height: height,
          color: color,
          fontWeight: weight,
          fontFamily: family,
          fontFamilyFallback: fallback,
          letterSpacing: 0,
        ),
      ),
      textAlign: align,
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
    )..layout(minWidth: maxWidth, maxWidth: maxWidth);
  }

  static AyahShareLayout layout(AyahShareContent content) {
    final theme = AppTheme.light();
    final scheme = theme.colorScheme;
    final decor = theme.extension<AppDecor>()!;

    // The exported image uses the bundled Arabic font on every platform;
    // no platform font or online fallback is needed to draw the ayah.
    TextPainter arabicAt(double size) => _paragraph(
      content.arabic,
      size: size,
      height: 1.9,
      color: scheme.onPrimaryContainer,
      rtl: true,
      family: AppTheme.arabicFontFamily,
      fallback: AppTheme.sourceArabicFontFallback,
    );
    var arabicSize = _arabicSizes.last;
    var arabic = arabicAt(arabicSize);
    for (final size in _arabicSizes) {
      final candidate = arabicAt(size);
      if (candidate.computeLineMetrics().length <= _comfortableArabicLines) {
        arabicSize = size;
        arabic = candidate;
        break;
      }
    }

    final reference = _paragraph(
      content.reference,
      size: 32,
      height: content.referenceRtl ? 1.8 : 1.3,
      color: scheme.secondary,
      rtl: content.referenceRtl,
      weight: FontWeight.w600,
      family: content.referenceFontFamily ?? AppTheme.displayFontFamily,
    );

    final translated = content.translation?.trim() ?? '';
    final nastaliq = content.translationFontFamily == AppTheme.urduFontFamily;
    TextPainter? translationAt(double size) => translated.isEmpty
        ? null
        : _paragraph(
            translated,
            size: size,
            height: nastaliq ? 2.1 : (content.translationRtl ? 1.8 : 1.55),
            color: scheme.onSurface,
            rtl: content.translationRtl,
            family: content.translationFontFamily ?? AppTheme.bodyFontFamily,
          );
    var translationSize = translated.length > 420 ? 28.0 : 32.0;
    var translation = translationAt(translationSize);

    final footer = _paragraph(
      footerText,
      size: 26,
      height: 1.3,
      color: decor.onHero,
      weight: FontWeight.w600,
      family: AppTheme.displayFontFamily,
      maxWidth: width - _margin * 2,
    );
    final sourceNote = content.sourceNote?.trim() ?? '';
    final source = sourceNote.isEmpty
        ? null
        : _paragraph(
            sourceNote,
            size: 19,
            height: 1.3,
            color: decor.onHero.withValues(alpha: 0.7),
            family: AppTheme.bodyFontFamily,
            maxWidth: width - _margin * 2,
          );

    double measure() {
      final translationHeight = translation?.height;
      return _ornamentBlock +
          arabic.height +
          _dividerBlock +
          reference.height +
          (translationHeight == null ? 0 : _translationGap + translationHeight);
    }
    const chrome = _margin + _panelPadding * 2 + _footerBlock;
    // A very long ayah keeps shrinking, text intact, until the image is a
    // size every platform can encode and share.
    while (chrome + measure() > maxHeight && arabicSize > 14) {
      arabicSize *= 0.88;
      translationSize *= 0.88;
      arabic = arabicAt(arabicSize);
      translation = translationAt(translationSize);
    }
    final contentHeight = measure();
    final needed = (chrome + contentHeight).ceil();
    final height = math.max(minHeight, needed);
    if (height > maxHeight) {
      throw StateError('This ayah is too long for a single image.');
    }
    final panel = Rect.fromLTRB(
      _margin,
      _margin,
      width - _margin,
      height - _footerBlock,
    );
    // Short ayahs sit in the middle of the panel rather than at its top.
    final contentTop = panel.top + (panel.height - contentHeight) / 2;
    return AyahShareLayout._(
      height: height,
      arabicFontSize: arabicSize,
      panel: panel,
      arabic: arabic,
      reference: reference,
      translation: translation,
      footer: footer,
      source: source,
      contentTop: contentTop,
    );
  }

  static Path _khatam(Offset center, double radius, {double inset = 0.72}) {
    final path = Path();
    for (var i = 0; i < 16; i++) {
      final r = i.isEven ? radius : radius * inset;
      final angle = -math.pi / 2 + i * math.pi / 8;
      final point = center + Offset(math.cos(angle), math.sin(angle)) * r;
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    return path..close();
  }

  static void _ornament(Canvas canvas, Offset center, Color color) {
    canvas.drawPath(
      _khatam(center, 15, inset: 0.62),
      Paint()..color = color,
    );
    for (final direction in const [-1.0, 1.0]) {
      final from = center + Offset(direction * 34, 0);
      final to = center + Offset(direction * 190, 0);
      canvas.drawLine(
        from,
        to,
        Paint()
          ..strokeWidth = 2
          ..shader = ui.Gradient.linear(from, to, [
            color.withValues(alpha: 0.75),
            color.withValues(alpha: 0),
          ]),
      );
      canvas.drawPath(
        _khatam(center + Offset(direction * 24, 0), 5, inset: 0.62),
        Paint()..color = color.withValues(alpha: 0.6),
      );
    }
  }

  static void paint(Canvas canvas, AyahShareLayout layout) {
    final theme = AppTheme.light();
    final scheme = theme.colorScheme;
    final decor = theme.extension<AppDecor>()!;
    final size = Size(width.toDouble(), layout.height.toDouble());
    final bounds = Offset.zero & size;

    canvas.drawRect(
      bounds,
      Paint()
        ..shader = ui.Gradient.linear(
          bounds.topLeft,
          bounds.bottomRight,
          [decor.heroStart, decor.heroEnd],
        ),
    );
    // Faint khatam rings in the emerald frame.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = decor.gold.withValues(alpha: 0.14);
    for (final center in [bounds.topRight, bounds.bottomLeft]) {
      canvas.drawPath(_khatam(center, 250), ring);
      canvas.drawPath(_khatam(center, 170), ring);
    }

    final panel = RRect.fromRectAndRadius(
      layout.panel,
      const Radius.circular(40),
    );
    canvas.drawRRect(
      panel.shift(const Offset(0, 14)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24),
    );
    canvas.drawRRect(panel, Paint()..color = scheme.surface);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        layout.panel.deflate(18),
        const Radius.circular(26),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = decor.gold.withValues(alpha: 0.85),
    );

    final left = layout.panel.left + _panelPadding;
    final centerX = size.width / 2;
    var y = layout.contentTop;
    _ornament(canvas, Offset(centerX, y + 20), scheme.secondary);
    y += _ornamentBlock;
    layout.arabic.paint(canvas, Offset(left, y));
    y += layout.arabic.height;
    _ornament(canvas, Offset(centerX, y + _dividerBlock / 2), decor.gold);
    y += _dividerBlock;
    layout.reference.paint(canvas, Offset(left, y));
    y += layout.reference.height;
    final translation = layout.translation;
    if (translation != null) {
      y += _translationGap;
      translation.paint(canvas, Offset(left, y));
    }

    final footerTop = layout.panel.bottom;
    final source = layout.source;
    final footerHeight =
        layout.footer.height + (source == null ? 0 : 6 + source.height);
    var footerY = footerTop + (_footerBlock - footerHeight) / 2;
    layout.footer.paint(canvas, Offset(_margin, footerY));
    if (source != null) {
      footerY += layout.footer.height + 6;
      source.paint(canvas, Offset(_margin, footerY));
    }
  }

  /// Renders [content] to a PNG.
  static Future<AyahShareImage> render(AyahShareContent content) async {
    final measured = layout(content);
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder), measured);
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, measured.height);
    picture.dispose();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw StateError('The ayah image could not be rendered.');
      }
      return AyahShareImage(
        png: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        width: width,
        height: measured.height,
      );
    } finally {
      image.dispose();
    }
  }
}
