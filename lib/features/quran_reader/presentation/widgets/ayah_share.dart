import 'package:flutter/material.dart';

import '../../../../app/app_theme.dart';
import '../../../../app/reader_localization.dart';
import '../../../../app/reader_messages.dart';
import '../../../../core/services/ayah_share_card.dart';
import '../../../../core/services/quran_study_binary_export.dart';

/// Which bundled translation, if any, accompanies a shared ayah.
enum AyahShareTranslation { none, english, urdu }

/// Renders one ayah as an image and hands it to the platform: the share
/// sheet on mobile, a download in the browser. Nothing leaves the device
/// until the reader chooses where to send it.
///
/// [surahName] is the name for the current interface. Returns false (after
/// telling the reader) when the image could not be made.
Future<bool> shareAyahAsImage(
  BuildContext context, {
  required String verseKey,
  required String arabic,
  required String surahName,
  String? translation,
  AyahShareTranslation translationKind = AyahShareTranslation.none,
}) async {
  final messages = ReaderMessages.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final language = ReaderLocalizationScope.of(context).language;
  final parts = verseKey.split(':');
  final chapterId = int.tryParse(parts.first) ?? 0;
  final ayah = int.tryParse(parts.last) ?? 0;
  final translated = translation?.trim() ?? '';
  final hasTranslation =
      translationKind != AyahShareTranslation.none && translated.isNotEmpty;
  // Same attribution the study export carries for the bundled sources.
  final sourceNote = [
    'Arabic text: Tanzil.info (Uthmani)',
    if (hasTranslation)
      'Translation: Quran.com resource '
          '${translationKind == AyahShareTranslation.urdu ? 97 : 84}',
  ].join(' · ');
  try {
    final image = await AyahShareCard.render(
      AyahShareContent(
        arabic: arabic,
        reference: '${messages.surahAyah(surahName, ayah)}  ($verseKey)',
        referenceRtl:
            language == ReaderLanguage.urdu ||
            language == ReaderLanguage.arabic,
        referenceFontFamily: switch (language) {
          ReaderLanguage.urdu => AppTheme.urduFontFamily,
          ReaderLanguage.arabic => AppTheme.arabicFontFamily,
          _ => null,
        },
        translation: hasTranslation ? translated : null,
        translationRtl: translationKind == AyahShareTranslation.urdu,
        translationFontFamily: translationKind == AyahShareTranslation.urdu
            ? AppTheme.urduFontFamily
            : null,
        sourceNote: sourceNote,
      ),
    );
    await exportQuranStudyBytes(
      fileName: 'ayah_${chapterId}_$ayah.png',
      bytes: image.png,
      mimeType: 'image/png',
    );
    return true;
  } catch (_) {
    messenger?.showSnackBar(
      SnackBar(content: Text(messages.shareImageFailed)),
    );
    return false;
  }
}
