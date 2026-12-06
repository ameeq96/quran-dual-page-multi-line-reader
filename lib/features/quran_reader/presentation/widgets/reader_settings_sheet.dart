import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'dart:async';

import '../../../../app/app_theme.dart';
import 'package:flutter/material.dart';

import '../../../../app/reader_localization.dart';
import '../../../../app/reader_messages.dart';
import '../../../../core/services/reader_review_service.dart';
import '../../../../core/services/reader_volume_navigation.dart';
import '../../../../core/services/reader_home_widget_service.dart';

import '../../domain/models/reader_settings.dart';
import 'app_page_header.dart';

class ReaderSettingsSheet extends StatefulWidget {
  const ReaderSettingsSheet({
    super.key,
    required this.settings,
    required this.availableImageEditions,
    this.showHandle = true,
    this.generalExtras,
    this.brightnessPreview,
    required this.onSelectMushafEdition,
    this.onTogglePreferImageMode,
    required this.onToggleFullscreen,
    required this.onTogglePageNumbers,
    required this.onToggleCustomBrightness,
    required this.onBrightnessChanged,
    required this.onToggleNightMode,
    required this.onTogglePageNightMode,
    required this.onTogglePagePreset,
    required this.onSelectPagePreset,
    required this.onTogglePageOverlay,
    required this.onTogglePageReflection,
    required this.onToggleLowMemoryMode,
    required this.onToggleHifzFocusMode,
    required this.onHifzMaskHeightFactorChanged,
    required this.onToggleHifzRevealOnHold,
  });

  final ReaderSettings settings;
  final List<MushafEdition> availableImageEditions;
  final bool showHandle;
  final Widget? generalExtras;
  final Widget? brightnessPreview;
  final ValueChanged<MushafEdition> onSelectMushafEdition;
  final ValueChanged<bool>? onTogglePreferImageMode;
  final ValueChanged<bool> onToggleFullscreen;
  final ValueChanged<bool> onTogglePageNumbers;
  final ValueChanged<bool> onToggleCustomBrightness;
  final ValueChanged<double> onBrightnessChanged;
  final ValueChanged<bool> onToggleNightMode;
  final ValueChanged<bool> onTogglePageNightMode;
  final ValueChanged<bool> onTogglePagePreset;
  final ValueChanged<PagePreset> onSelectPagePreset;
  final ValueChanged<bool> onTogglePageOverlay;
  final ValueChanged<bool> onTogglePageReflection;
  final ValueChanged<bool> onToggleLowMemoryMode;
  final ValueChanged<bool> onToggleHifzFocusMode;
  final ValueChanged<double> onHifzMaskHeightFactorChanged;
  final ValueChanged<bool> onToggleHifzRevealOnHold;

  @override
  State<ReaderSettingsSheet> createState() => _ReaderSettingsSheetState();
}

class _ReaderSettingsSheetState extends State<ReaderSettingsSheet> {
  late final ScrollController _scrollController;
  int _section = 0;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    if (ReaderVolumeNavigation.supported) {
      unawaited(ReaderVolumeNavigation.load().catchError((Object _) {}));
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }


  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final editions = widget.availableImageEditions;
    final selectedEdition = editions.contains(settings.mushafEdition)
        ? settings.mushafEdition : (editions.isEmpty ? settings.mushafEdition : editions.first);
    Widget card(List<Widget> children) => Padding(padding: const EdgeInsets.only(bottom: 16),
      child: _SettingsCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)));
    Widget heading(String title, IconData icon) => Padding(padding: const EdgeInsets.all(16),
      child: _SectionLabel(icon: icon, label: tr(context, title)));
    final general = <Widget>[
      const _InterfaceLanguageSetting(),
      const SizedBox(height: 16),
      card([_SwitchRow(icon: Icons.dark_mode_outlined, title: tr(context, 'App dark mode'),
        subtitle: tr(context, 'Use a light or dark appearance for menus.'),
        value: settings.nightMode, onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed', widget.onToggleNightMode)!)]),
      if (widget.generalExtras != null) widget.generalExtras!,
      if (ReaderHomeWidgetService.supported) card([ListTile(
        minVerticalPadding: 16, leading: const Icon(Icons.widgets_outlined),
        title: Text(tr(context, 'Reading widget')),
        subtitle: Text(tr(context, 'Add Continue Reading to your home screen.')),
        trailing: const Icon(Icons.add_to_home_screen_outlined),
        onTap: ReaderAnalyticsService.instance.action('reader_settings_sheet.on_tap', () async {
          final requested = await ReaderHomeWidgetService.pin();
          if (!requested && context.mounted) ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr(context, 'Add the Quran Pak 16 Line: Dual Page widget from your home-screen widget picker.'))));
        }),
      )]),
      if (ReaderReviewService.canOpenStore) card([ListTile(
        minVerticalPadding: 16, leading: const Icon(Icons.star_outline_rounded),
        title: Text(ReaderMessages.of(context).rateOnGooglePlay), trailing: const Icon(Icons.open_in_new_rounded),
        onTap: ReaderAnalyticsService.instance.action('reader_settings_sheet.on_tap_2', () async {
          final opened = await ReaderReviewService.openStoreListing();
          if (!opened && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(tr(context, 'Unable to open Google Play.'))));
          }
        }),
      )]),
    ];
    final reading = <Widget>[
      card([heading('Quran edition', Icons.menu_book_outlined),
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(context, 'Choose the number of lines you prefer on each page.')),
            const SizedBox(height: 16),
            if (editions.isEmpty) Text(tr(context, 'No Mushaf images are available right now.'))
            else _ChoiceBlock<MushafEdition>(values: editions, selected: selectedEdition,
              labelBuilder: (edition) => edition.label, colorBuilder: _mushafEditionColor,
              onSelected: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_selected', widget.onSelectMushafEdition)!),
          ],
        )),
      ]),
      card([
        _SwitchRow(icon: Icons.fullscreen, title: tr(context, 'Fullscreen reading'),
          subtitle: tr(context, 'Give the Quran page more space.'), value: settings.fullscreenReading,
          onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_2', widget.onToggleFullscreen)!),
        _SwitchRow(icon: Icons.pin_outlined, title: tr(context, 'Page numbers'),
          subtitle: tr(context, 'Show page numbers while reading.'), value: settings.showPageNumbers,
          onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_3', widget.onTogglePageNumbers)!),
        _SwitchRow(icon: Icons.auto_stories_outlined, title: tr(context, 'Quran page dark mode'),
          subtitle: tr(context, 'Choose dark or light Quran pages.'), value: settings.pageNightMode,
          onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_4', widget.onTogglePageNightMode)!),
        _SwitchRow(icon: Icons.light_mode_outlined, title: tr(context, 'Custom brightness'),
          subtitle: tr(context, 'Adjust the page brightness inside the app.'), value: settings.customBrightnessEnabled,
          onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_5', widget.onToggleCustomBrightness)!),
        if (settings.customBrightnessEnabled) Padding(padding: const EdgeInsets.all(16), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.brightnessPreview != null) ...[
              widget.brightnessPreview!,
              const SizedBox(height: 16),
            ],
            _SliderBlock(
              label: '${tr(context, 'Page brightness')} · ${(settings.pageBrightness * 100).round()}%',
              value: settings.pageBrightness, min: 0.7, max: 1.25,
              onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_6', widget.onBrightnessChanged)!),
          ],
        )),
      ]),
      if (ReaderVolumeNavigation.supported) card([ValueListenableBuilder<bool>(
        valueListenable: ReaderVolumeNavigation.enabled,
        builder: (context, enabled, _) => SwitchListTile.adaptive(
          title: Text(tr(context, 'Volume buttons turn pages')),
          subtitle: Text(tr(context, 'Volume down: next page. Volume up: previous page. Audio keeps normal volume controls.')),
          value: enabled, onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_7', (value) async {
            try { await ReaderVolumeNavigation.setEnabled(value); }
            catch (_) { if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(tr(context, 'Unable to save settings.'))));
            } }
          }),
        ),
      )]),
    ];
    final advanced = <Widget>[
      Text(tr(context, 'Optional controls. You can leave these as they are.'), style: Theme.of(context).textTheme.bodyMedium),
      const SizedBox(height: 16),
      card([
        _SwitchRow(icon: Icons.visibility_off_outlined, title: tr(context, 'Hifz focus mode'),
          subtitle: tr(context, 'Hide part of the page while you practise.'), value: settings.hifzFocusMode,
          onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_8', widget.onToggleHifzFocusMode)!),
        if (settings.hifzFocusMode) Padding(padding: const EdgeInsets.all(16), child: Column(children: [
          _SliderBlock(label: tr(context, 'Hidden area size'), value: settings.hifzMaskHeightFactor,
            min: 0.18, max: 0.7, divisions: 13, onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_9', widget.onHifzMaskHeightFactorChanged)!),
          _InlineSwitchTile(icon: Icons.pan_tool_alt_outlined, title: tr(context, 'Reveal on hold'),
            subtitle: tr(context, 'Hold the page to see the hidden text.'), value: settings.hifzRevealOnHold,
            onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_10', widget.onToggleHifzRevealOnHold)!),
        ])),
      ]),
      card([
        _SwitchRow(icon: Icons.palette_outlined, title: tr(context, 'Page colour'),
          subtitle: tr(context, 'Choose a background tone for Quran pages.'), value: settings.pagePresetEnabled,
          onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_11', widget.onTogglePagePreset)!),
        if (settings.pagePresetEnabled) Padding(padding: const EdgeInsets.all(16), child: _ChoiceBlock<PagePreset>(
          values: PagePreset.values, selected: settings.pagePreset, labelBuilder: (preset) => preset.label,
          colorBuilder: _pagePresetColor, onSelected: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_selected_2', widget.onSelectPagePreset)!)),
        _SwitchRow(icon: Icons.layers_outlined, title: tr(context, 'Page overlay'),
          subtitle: tr(context, 'Add a soft tint to the page.'), value: settings.pageOverlayEnabled,
          onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_12', widget.onTogglePageOverlay)!),
        _SwitchRow(icon: Icons.auto_awesome_outlined, title: tr(context, 'Page reflection'),
          subtitle: tr(context, 'Show a gentle highlight on the page.'), value: settings.pageReflectionEnabled,
          onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_13', widget.onTogglePageReflection)!),
        _SwitchRow(icon: Icons.memory_outlined, title: tr(context, 'Use less memory'),
          subtitle: tr(context, 'Helpful if your device feels slow.'), value: settings.lowMemoryMode,
          onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_14', widget.onToggleLowMemoryMode)!),
      ]),
    ];
    return SafeArea(top: false, child: DefaultTabController(length: 3, child: Column(children: [
      if (widget.showHandle) const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.drag_handle)),
      Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 12), child: AppPageHeader(
        title: tr(context, 'Settings'), icon: Icons.settings_outlined, compact: true,
        onBack: widget.showHandle ? null : () => Navigator.of(context).maybePop())),
      TabBar(isScrollable: true, onTap: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_tap_3', (index) {
        setState(() => _section = index);
        if (_scrollController.hasClients) _scrollController.jumpTo(0);
      }), tabs: [Tab(text: tr(context, 'General')), Tab(text: tr(context, 'Reading')), Tab(text: tr(context, 'Advanced'))]),
      Expanded(child: PrimaryScrollController.none(child: ListView(
        controller: _scrollController, primary: false, padding: const EdgeInsets.all(20),
        children: switch (_section) { 0 => general, 1 => reading, _ => advanced },
      ))),
    ])));
  }

  Color _pagePresetColor(PagePreset preset) {
    return switch (preset) {
      PagePreset.classic => const Color(0xFF1B6B5D),
      PagePreset.warm => const Color(0xFF9C6B2D),
      PagePreset.emerald => const Color(0xFF2B7A63),
      PagePreset.slate => const Color(0xFF51657F),
    };
  }

  Color _mushafEditionColor(MushafEdition edition) {
    return switch (edition) {
      MushafEdition.lines10 => const Color(0xFF7B4C2F),
      MushafEdition.lines13 => const Color(0xFF8A5B2B),
      MushafEdition.lines14 => const Color(0xFF6E5E9A),
      MushafEdition.lines15 => const Color(0xFF416D9C),
      MushafEdition.lines16 => const Color(0xFF1B6B5D),
      MushafEdition.lines17 => const Color(0xFF945F2A),
      MushafEdition.kanzulIman => const Color(0xFF2D7F64),
      _ => const Color(0xFF1B6B5D),
    };
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        boxShadow: AppDecor.of(context).cardShadow,
        border: Border.all(
          color: theme.dividerColor,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: child,
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SwitchListTile.adaptive(
      secondary: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: value
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          icon,
          size: 19,
          color: value ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
        ),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      value: value,
      onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_15', onChanged),
      title: Text(
        tr(context, title),
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        tr(context, subtitle),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: AppTheme.scriptLineHeight(1.34),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Row(
      children: [
        Icon(
          icon,
          size: 17,
          color: theme.colorScheme.secondary,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            tr(context, label),
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
              letterSpacing: AppTheme.scriptLetterSpacing(0.2),
            ),
          ),
        ),
      ],
    );
  }
}

class _SliderBlock extends StatelessWidget {
  const _SliderBlock({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(context, label),
          style: theme.textTheme.labelLarge,
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions ?? 11,
          label: '${(value * 100).round()}%',
          semanticFormatterCallback: (value) => '${(value * 100).round()}%',
          onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_16', onChanged),
        ),
      ],
    );
  }
}

class _InlineSwitchTile extends StatelessWidget {
  const _InlineSwitchTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color:
            theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.38),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          onTap: ReaderAnalyticsService.instance.action('reader_settings_sheet.on_tap_4', () => onChanged(!value)),
          leading: Icon(icon, color: theme.colorScheme.primary),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          title: Text(tr(context, title)),
          subtitle: Text(tr(context, subtitle)),
          trailing: Switch.adaptive(
            value: value,
            onChanged: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_changed_17', onChanged),
          ),
        ),
      ),
    );
  }
}

class _ChoiceBlock<T> extends StatelessWidget {
  const _ChoiceBlock({
    required this.values,
    required this.selected,
    required this.labelBuilder,
    required this.colorBuilder,
    required this.onSelected,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) labelBuilder;
  final Color Function(T value) colorBuilder;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: values.map((value) {
        final selectedValue = value == selected;
        return ChoiceChip(
          selected: selectedValue,
          showCheckmark: false,
          selectedColor: theme.colorScheme.primary,
          labelStyle: theme.textTheme.labelLarge?.copyWith(
            color: selectedValue
                ? theme.colorScheme.onPrimary
                : theme.colorScheme.onSurface,
          ),
          side: BorderSide(
            color: selectedValue
                ? theme.colorScheme.primary
                : theme.dividerColor,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          onSelected: ReaderAnalyticsService.instance.change('reader_settings_sheet.on_selected_3', (_) => onSelected(value)),
          avatar: value is MushafEdition
              ? Icon(
                  Icons.menu_book_outlined,
                  size: 17,
                  color: selectedValue
                      ? theme.colorScheme.onPrimary
                      : theme.colorScheme.primary,
                )
              : Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colorBuilder(value),
                  ),
                ),
          label: Text(tr(context, labelBuilder(value))),
        );
      }).toList(),
    );
  }
}

class _InterfaceLanguageSetting extends StatelessWidget {
  const _InterfaceLanguageSetting();

  @override
  Widget build(BuildContext context) {
    final localization = ReaderLocalizationScope.of(context);
    final theme = Theme.of(context);
    return _SettingsCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(context, 'Interface language'),
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            // Same title/description pairing as the cards below.
            Text(
              tr(context, 'Choose the language for menus and controls.'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: AppTheme.scriptLineHeight(1.34),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ReaderLanguage.values.where((language) => language != ReaderLanguage.romanUrdu).map((language) => ChoiceChip(
                labelPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                label: Text(
                  language.label,
                  locale: Locale(switch (language) {
                    ReaderLanguage.urdu => 'ur',
                    ReaderLanguage.arabic => 'ar',
                    _ => 'en',
                  }),
                  textDirection: language == ReaderLanguage.urdu || language == ReaderLanguage.arabic
                      ? TextDirection.rtl : TextDirection.ltr,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0,
                    height: 1.8,
                  ),
                ),
                selected: localization.language == language,
                onSelected: ReaderAnalyticsService.instance.change('reader_settings_sheet.set_language', (_) async {
                  try {
                    await localization.setLanguage(language);
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(tr(context, 'Unable to save interface language.')),
                      ));
                    }
                  }
                }),
              )).toList(growable: false),
            ),
            const SizedBox(height: 10),
            Text(
              tr(context, 'Quran text, translations, AI and server responses keep their source language.'),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
