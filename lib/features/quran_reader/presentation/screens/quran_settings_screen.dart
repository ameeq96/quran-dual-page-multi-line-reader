import 'reader_listening_tools_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/app_theme.dart';
import '../../../../app/reader_localization.dart';
import '../../../../core/services/reader_analytics_service.dart';
import 'quran_growth_hub_screen.dart';
import 'reader_personal_learning_screen.dart';
import '../controllers/quran_reader_controller.dart';
import '../widgets/reader_settings_sheet.dart';
import '../widgets/mushaf_page_widget.dart';

class QuranSettingsScreen extends StatelessWidget {
  const QuranSettingsScreen({
    super.key,
    required this.controller,
  });

  final QuranReaderController controller;

  @override
  Widget build(BuildContext context) {
    return ReaderAnalyticsScreen(name: 'quran_settings', child: AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        controller.settingsListenable,
        controller.experienceListenable,
        ReaderAnalyticsService.instance,
      ]),
      builder: (context, _) {
        final settings = controller.settings;
        final experience = controller.experienceSettings;
        final theme = settings.nightMode
              ? AppTheme.dark(
                  highContrast: experience.highContrastMode,
                  largerText: experience.largerTextMode,
                )
              : AppTheme.light(
                  highContrast: experience.highContrastMode,
                  largerText: experience.largerTextMode,
                );
        return Theme(
          data: theme,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: theme.appBarTheme.systemOverlayStyle!,
            child: Scaffold(
            body: SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 840),
                  child: ReaderSettingsSheet(
                    generalExtras: Column(children: [
                      Card(child: ListTile(minVerticalPadding: 16, leading: const Icon(Icons.health_and_safety_outlined),
                        title: Text(tr(context, 'App health & support')),
                        subtitle: Text(tr(context, 'Version, saved files and a private support report.')),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => ReaderListeningToolsScreen(controller: controller, initialTab: 3))))),
                      const SizedBox(height: 16),
                      Card(child: ListTile(minVerticalPadding: 16, leading: const Icon(Icons.accessibility_new_rounded),
                        title: Text(tr(context, 'Listening & accessibility')),
                        subtitle: Text(tr(context, 'Spoken guide, audio bookmarks and checks.')),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => ReaderListeningToolsScreen(controller: controller))))),
                      const SizedBox(height: 16),
                      Card(child:ListTile(minVerticalPadding:16,leading:const Icon(Icons.visibility_outlined),
                        title:Text(tr(context,'Reading comfort setup')),trailing:const Icon(Icons.chevron_right),
                        onTap:ReaderAnalyticsService.instance.action('quran_settings_screen.on_tap', ()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>
                          ReaderPersonalLearningScreen(controller:controller,initialTab:3)))))),
                      const SizedBox(height:16),
                      Card(child: Column(children: [
                        SwitchListTile.adaptive(
                          title: Text(tr(context, 'Low data reading')),
                          subtitle: Text(tr(context, 'Use saved pages first and stop network page preloading. Manual downloads stay available.')),
                          value: settings.lowDataReading, onChanged: controller.setLowDataReading),
                        SwitchListTile.adaptive(
                          title: Text(tr(context, 'Keep screen on while reading')),
                          subtitle: Text(tr(context, 'Applies only while the reader is visible. Browsers may decline this request.')),
                          value: settings.keepScreenOn, onChanged: controller.setKeepScreenOn),
                        SwitchListTile.adaptive(
                          title: Text(tr(context, 'Easy mode')),
                          subtitle: Text(tr(context, 'Bigger text and buttons, with fewer options.')),
                          value: experience.easyMode,
                          onChanged: ReaderAnalyticsService.instance.change('quran_settings_screen.set_easy_mode', controller.setEasyMode)),
                        SwitchListTile.adaptive(
                          title: Text(tr(context, 'Larger text mode')),
                          value: experience.largerTextMode,
                          onChanged: ReaderAnalyticsService.instance.change('quran_settings_screen.set_larger_text_mode', experience.easyMode ? null : controller.setLargerTextMode)),
                        SwitchListTile.adaptive(
                          title: Text(tr(context, 'High contrast mode')),
                          value: experience.highContrastMode,
                          onChanged: ReaderAnalyticsService.instance.change('quran_settings_screen.set_high_contrast_mode', controller.setHighContrastMode)),
                        SwitchListTile.adaptive(
                          title: Text(tr(context, 'Reduced motion')),
                          value: experience.reducedMotion,
                          onChanged: ReaderAnalyticsService.instance.change('quran_settings_screen.set_reduced_motion', controller.setReducedMotion)),
                      ])),
                      const SizedBox(height: 16),
                      if (ReaderAnalyticsService.instance.supported) ...[
                        Card(child: SwitchListTile.adaptive(
                          title: Text(tr(context, 'Optional app analytics')),
                          subtitle: Text(tr(context, ReaderAnalyticsService.instance.failed
                            ? 'Your analytics choice could not be applied. Restart the app and try again.'
                            : 'Share screen, button and feature usage with Google Firebase to improve the app. No private content or personalized ads. You can turn this off anytime.')),
                          value: ReaderAnalyticsService.instance.enabled,
                          onChanged: ReaderAnalyticsService.instance.busy ? null
                            : (value) => ReaderAnalyticsService.instance.setEnabled(value))),
                        const SizedBox(height: 16),
                      ],
                      Card(child: ListTile(minVerticalPadding: 16,
                        leading: const Icon(Icons.people_outline),
                        title: Text(tr(context, 'Profiles & backup')),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: ReaderAnalyticsService.instance.action('quran_settings_screen.on_tap_2', () => Navigator.of(context).push<void>(MaterialPageRoute(
                          builder: (_) => QuranGrowthHubScreen(controller: controller, initialTab: 4)))))),
                      const SizedBox(height: 16),
                    ]),
                    brightnessPreview: settings.customBrightnessEnabled ? SizedBox(
                      height: 240,
                      child: IgnorePointer(child: ExcludeSemantics(child: MushafPageWidget(
                        page: controller.currentPage,
                        settings: settings,
                        showPageNumbers: false,
                      ))),
                    ) : null,
                    settings: settings,
                    availableImageEditions: controller.availableImageEditions,
                    showHandle: false,
                    onSelectMushafEdition: controller.selectMushafEdition,
                    onTogglePreferImageMode: controller.togglePreferImageMode,
                    onToggleFullscreen: controller.toggleFullscreen,
                    onTogglePageNumbers: controller.togglePageNumbers,
                    onToggleCustomBrightness: controller.toggleCustomBrightness,
                    onBrightnessChanged: controller.setPageBrightness,
                    onToggleNightMode: controller.toggleNightMode,
                    onTogglePageNightMode: controller.togglePageNightMode,
                    onTogglePagePreset: controller.togglePagePreset,
                    onSelectPagePreset: controller.setPagePreset,
                    onTogglePageOverlay: controller.togglePageOverlay,
                    onTogglePageReflection: controller.togglePageReflection,
                    onToggleLowMemoryMode: controller.toggleLowMemoryMode,
                    onToggleHifzFocusMode: controller.toggleHifzFocusMode,
                    onHifzMaskHeightFactorChanged:
                        controller.setHifzMaskHeightFactor,
                    onToggleHifzRevealOnHold: controller.toggleHifzRevealOnHold,
                  ),
                ),
              ),
            ),
            ),
          ),
        );
      },
    ));
  }
}
