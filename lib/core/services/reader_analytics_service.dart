import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract class ReaderAnalyticsAdapter {
  Future<void> initialize();
  Future<void> setCollectionEnabled(bool enabled);
  Future<void> setConsent({
    required bool analyticsStorage,
    required bool adStorage,
    required bool adUserData,
    required bool adPersonalization,
  });
  Future<void> resetData();
  Future<void> logEvent(String name, Map<String, Object> parameters);
}

class _FirebaseReaderAnalytics implements ReaderAnalyticsAdapter {
  FirebaseAnalytics get _analytics => FirebaseAnalytics.instance;

  @override
  Future<void> initialize() async {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
  }

  @override
  Future<void> setCollectionEnabled(bool enabled) =>
      _analytics.setAnalyticsCollectionEnabled(enabled);

  @override
  Future<void> setConsent({
    required bool analyticsStorage,
    required bool adStorage,
    required bool adUserData,
    required bool adPersonalization,
  }) => _analytics.setConsent(
    analyticsStorageConsentGranted: analyticsStorage,
    adStorageConsentGranted: adStorage,
    adUserDataConsentGranted: adUserData,
    adPersonalizationSignalsConsentGranted: adPersonalization,
  );

  @override
  Future<void> resetData() => _analytics.resetAnalyticsData();

  @override
  Future<void> logEvent(String name, Map<String, Object> parameters) =>
      name == 'screen_view'
          ? _analytics.logScreenView(screenName: parameters['screen_name']! as String,
              screenClass: 'ReaderScreen')
          : _analytics.logEvent(name: name, parameters: parameters);
}

/// Optional usage events with fixed identifiers; never reader content or profiles.
class ReaderAnalyticsService extends ChangeNotifier with WidgetsBindingObserver {
  ReaderAnalyticsService._({
    required this.supported,
    required ReaderAnalyticsAdapter adapter,
    required Future<SharedPreferences> Function() loadPreferences,
    DateTime Function()? now,
  }) : _adapter = adapter, _loadPreferences = loadPreferences,
       _now = now ?? DateTime.now;

  static final instance = ReaderAnalyticsService._(
    supported: !kIsWeb && kReleaseMode &&
        defaultTargetPlatform == TargetPlatform.android,
    adapter: _FirebaseReaderAnalytics(),
    loadPreferences: SharedPreferences.getInstance,
  );

  @visibleForTesting
  factory ReaderAnalyticsService.forTesting({
    required ReaderAnalyticsAdapter adapter,
    required Future<SharedPreferences> Function() loadPreferences,
    bool supported = true,
    DateTime Function()? now,
  }) => ReaderAnalyticsService._(
    supported: supported, adapter: adapter, loadPreferences: loadPreferences, now: now);

  static const consentKey = 'reader_optional_analytics_consent_v2';
  final bool supported;
  final DateTime Function() _now;
  final ReaderAnalyticsAdapter _adapter;
  final Future<SharedPreferences> Function() _loadPreferences;
  Future<void>? _initialization;
  Future<void> _pending = Future<void>.value();
  SharedPreferences? _preferences;
  bool _sdkReady = false;
  bool _enabled = false;
  bool _busy = false;
  bool _failed = false;
  int _generation = 0;
  bool _foreground = true;
  bool _withdrawn = true;
  String? _screen;
  DateTime? _screenStarted;
  final _routes = <Route<dynamic>, String>{};
  final _lastAction = <String, DateTime>{};
  final _lastResult = <String, DateTime>{};

  // Fixed source identifiers only; caller-supplied text is never a parameter.
  static const actionIds = <String>{
    'mushaf_page_widget.on_long_press_end',
    'reader_hifz_hint_view.on_pan_end',
    'reader_hifz_trainer_sheet.on_double_tap',
    'reader_page_pin_overlay.on_tap_up',
    'reader_sheet_frame.on_vertical_drag_end',
    'reader_zoom_viewport.on_double_tap',
    'reader_zoom_viewport.on_interaction_end',
    'ayah_audio_follow_screen.is_audio_enabled',
    'prayer_settings_screen.on_tap',
    'prayer_settings_screen.on_pressed',
    'prayer_settings_screen.on_changed',
    'prayer_settings_screen.on_changed_2',
    'prayer_settings_screen.save',
    'prayer_settings_screen.on_pressed_2',
    'prayer_settings_screen.on_pressed_3',
    'prayer_settings_screen.save_rule',
    'prayer_settings_screen.save_rule_2',
    'prayer_settings_screen.on_pressed_4',
    'prayer_settings_screen.on_changed_3',
    'prayer_settings_screen.save_2',
    'prayer_settings_screen.save_3',
    'prayer_settings_screen.on_pressed_5',
    'prayer_settings_screen.on_pressed_6',
    'prayer_settings_screen.on_pressed_7',
    'prayer_settings_screen.on_pressed_8',
    'prayer_settings_screen.on_pressed_9',
    'prayer_settings_screen.on_pressed_10',
    'prayer_settings_screen.save_custom',
    'prayer_settings_screen.on_pressed_11',
    'prayer_settings_screen.delete_custom',
    'prayer_settings_screen.on_pressed_12',
    'prayer_settings_screen.on_pressed_13',
    'prayer_settings_screen.on_pressed_14',
    'prayer_settings_screen.on_pressed_15',
    'prayer_settings_screen.on_pressed_16',
    'prayer_settings_screen.on_pressed_17',
    'prayer_settings_screen.toggle_background',
    'prayer_settings_screen.on_pressed_18',
    'prayer_settings_screen.on_pressed_19',
    'prayer_settings_screen.on_pressed_20',
    'prayer_settings_screen.on_pressed_21',
    'prayer_settings_screen.on_pressed_22',
    'prayer_settings_screen.on_changed_4',
    'prayer_settings_screen.on_pressed_23',
    'prayer_settings_screen.on_changed_5',
    'prayer_settings_screen.on_changed_6',
    'prayer_settings_screen.on_pressed_24',
    'prayer_settings_screen.on_pressed_25',
    'prayer_settings_screen.on_pressed_26',
    'prayer_settings_screen.on_pressed_27',
    'prayer_settings_screen.on_selected',
    'prayer_settings_screen.on_changed_7',
    'prayer_settings_screen.on_pressed_28',
    'prayer_settings_screen.on_pressed_29',
    'quran_ai_studio_screen.on_pressed',
    'quran_ai_studio_screen.on_pressed_2',
    'quran_ai_studio_screen.on_pressed_3',
    'quran_ai_studio_screen.select_tool',
    'quran_ai_studio_screen.run_tool',
    'quran_ai_studio_screen.copy_study_result',
    'quran_ai_studio_screen.save_study_result',
    'quran_ai_studio_screen.on_changed',
    'quran_ai_studio_screen.on_pressed_4',
    'quran_ai_studio_screen.on_pressed_5',
    'quran_ai_studio_screen.on_pressed_6',
    'quran_ai_studio_screen.on_pressed_7',
    'quran_ai_studio_screen.on_pressed_8',
    'quran_ai_studio_screen.on_pressed_9',
    'quran_ai_studio_screen.on_pressed_10',
    'quran_ai_studio_screen.on_pressed_11',
    'quran_ai_studio_screen.on_pressed_12',
    'quran_ai_studio_screen.on_pressed_13',
    'quran_ai_studio_screen.on_pressed_14',
    'quran_ai_studio_screen.on_pressed_15',
    'quran_ai_studio_screen.on_selected',
    'quran_ai_studio_screen.on_selected_2',
    'quran_ai_studio_screen.on_changed_2',
    'quran_ai_studio_screen.on_changed_3',
    'quran_ai_studio_screen.on_pressed_16',
    'quran_ai_studio_screen.on_pressed_17',
    'quran_ai_studio_screen.on_pressed_18',
    'quran_ai_studio_screen.on_pressed_19',
    'quran_ai_studio_screen.on_pressed_20',
    'quran_ai_studio_screen.on_pressed_21',
    'quran_ai_studio_screen.on_pressed_22',
    'quran_ai_studio_screen.on_tap',
    'quran_asset_packs_screen.on_pressed',
    'quran_asset_packs_screen.on_pressed_2',
    'quran_asset_packs_screen.on_pressed_3',
    'quran_asset_packs_screen.on_pressed_4',
    'quran_asset_packs_screen.on_pressed_5',
    'quran_asset_packs_screen.on_pressed_6',
    'quran_asset_packs_screen.supports_wifi_only_downloads',
    'quran_growth_hub_screen.on_changed',
    'quran_growth_hub_screen.on_changed_2',
    'quran_growth_hub_screen.surah_entries',
    'quran_growth_hub_screen.surah_entries_2',
    'quran_growth_hub_screen.save_surah_revision',
    'quran_growth_hub_screen.on_pressed',
    'quran_growth_hub_screen.on_changed_3',
    'quran_growth_hub_screen.on_pressed_2',
    'quran_growth_hub_screen.restore_state_backup_json',
    'quran_growth_hub_screen.on_tap',
    'quran_growth_hub_screen.on_tap_2',
    'quran_growth_hub_screen.open_page',
    'quran_growth_hub_screen.set_reading_plan_preset',
    'quran_growth_hub_screen.set_reading_plan_deadline',
    'quran_growth_hub_screen.set_reading_plan_deadline_2',
    'quran_growth_hub_screen.set_custom_reading_plan',
    'quran_growth_hub_screen.set_custom_reading_plan_2',
    'quran_growth_hub_screen.on_pressed_3',
    'quran_growth_hub_screen.on_pressed_4',
    'quran_growth_hub_screen.mark_current_page_for_hifz',
    'quran_growth_hub_screen.mark_current_page_for_hifz_2',
    'quran_growth_hub_screen.mark_current_page_for_hifz_3',
    'quran_growth_hub_screen.clear_hifz_review_entry',
    'quran_growth_hub_screen.open_revision',
    'quran_growth_hub_screen.on_tap_3',
    'quran_growth_hub_screen.share_backup',
    'quran_growth_hub_screen.on_pressed_5',
    'quran_growth_hub_screen.set_tajweed_mode',
    'quran_growth_hub_screen.set_recitation_sync_enabled',
    'quran_growth_hub_screen.set_sync_mode',
    'quran_growth_hub_screen.on_pressed_6',
    'quran_growth_hub_screen.on_pressed_7',
    'quran_growth_hub_screen.on_pressed_8',
    'quran_growth_hub_screen.clear_session',
    'quran_growth_hub_screen.clear_session_2',
    'quran_growth_hub_screen.clear_session_3',
    'quran_growth_hub_screen.on_pressed_9',
    'quran_growth_hub_screen.on_pressed_10',
    'quran_growth_hub_screen.on_pressed_11',
    'quran_growth_hub_screen.on_pressed_12',
    'quran_growth_hub_screen.on_pressed_13',
    'quran_growth_hub_screen.on_pressed_14',
    'quran_growth_hub_screen.next_question',
    'quran_growth_hub_screen.on_pressed_15',
    'quran_home_screen.on_tap',
    'quran_home_screen.open_reader',
    'quran_home_screen.select_mushaf_edition',
    'quran_home_screen.open_reader_2',
    'quran_home_screen.on_tap_2',
    'quran_home_screen.toggle_night_mode',
    'quran_home_screen.language',
    'quran_home_screen.open_settings_page',
    'quran_home_screen.select_tab',
    'quran_home_screen.select_tab_2',
    'quran_onboarding_screen.on_tap',
    'quran_onboarding_screen.on_pressed',
    'quran_onboarding_screen.next',
    'quran_onboarding_screen.on_page_changed',
    'quran_onboarding_screen.on_pressed_2',
    'quran_reader_screen.on_pressed',
    'quran_reader_screen.on_pressed_2',
    'quran_reader_screen.toggle_voice',
    'quran_reader_screen.on_pressed_3',
    'quran_reader_screen.on_pressed_4',
    'quran_reader_screen.set_current_page_number',
    'quran_reader_screen.set_current_spread_index',
    'quran_reader_screen.toggle_reader_controls',
    'quran_reader_screen.toggle_reader_fullscreen',
    'quran_reader_screen.on_pressed_5',
    'quran_reader_screen.on_pressed_6',
    'quran_reader_screen.on_pressed_7',
    'quran_reader_screen.on_page_changed',
    'quran_reader_screen.on_page_changed_2',
    'quran_reader_screen.on_selected',
    'quran_reader_screen.on_changed',
    'quran_reader_screen.on_changed_2',
    'quran_reader_screen.on_pressed_8',
    'quran_reader_screen.on_pressed_9',
    'quran_reader_screen.on_pressed_10',
    'quran_reader_screen.on_pressed_11',
    'quran_settings_screen.on_tap',
    'quran_settings_screen.set_easy_mode',
    'quran_settings_screen.set_larger_text_mode',
    'quran_settings_screen.set_high_contrast_mode',
    'quran_settings_screen.set_reduced_motion',
    'quran_settings_screen.on_tap_2',
    'quran_study_screen.on_pressed',
    'quran_study_screen.on_pressed_2',
    'quran_study_screen.on_pressed_3',
    'quran_study_screen.on_pressed_4',
    'quran_study_screen.on_pressed_5',
    'quran_study_screen.on_tap',
    'quran_study_screen.on_pressed_6',
    'quran_study_screen.show_sources',
    'quran_study_screen.on_pressed_7',
    'quran_study_screen.open_reference',
    'quran_study_screen.open_reference_2',
    'quran_study_screen.show_ayah_comparison',
    'quran_study_screen.on_selected',
    'quran_study_screen.on_selected_2',
    'quran_study_screen.open_reference_3',
    'quran_study_screen.open_reference_4',
    'quran_study_screen.on_selected_3',
    'quran_study_screen.on_selected_4',
    'quran_study_screen.on_changed',
    'quran_study_screen.on_pressed_8',
    'quran_study_screen.save_to_collection',
    'quran_study_screen.share_image',
    'quran_study_screen.export',
    'quran_study_screen.export_2',
    'quran_study_screen.export_3',
    'quran_study_screen.on_pressed_9',
    'quran_study_screen.on_changed_2',
    'quran_study_screen.on_submitted',
    'quran_study_screen.on_pressed_10',
    'quran_study_screen.on_pressed_11',
    'quran_study_screen.on_pressed_12',
    'quran_ustad_screen.on_pressed',
    'quran_ustad_screen.on_pressed_2',
    'quran_ustad_screen.on_changed',
    'quran_ustad_screen.on_changed_2',
    'quran_ustad_screen.on_pressed_3',
    'quran_ustad_screen.on_pressed_4',
    'quran_ustad_screen.on_pressed_5',
    'quran_ustad_screen.on_changed_3',
    'quran_ustad_screen.on_changed_4',
    'quran_ustad_screen.on_pressed_6',
    'quran_ustad_screen.on_pressed_7',
    'quran_ustad_screen.on_pressed_8',
    'quran_ustad_screen.on_changed_5',
    'quran_ustad_screen.on_pressed_9',
    'quran_ustad_screen.on_pressed_10',
    'quran_ustad_screen.on_pressed_11',
    'quran_ustad_screen.on_pressed_12',
    'quran_ustad_screen.on_pressed_13',
    'quran_ustad_screen.on_pressed_14',
    'quran_ustad_screen.run',
    'quran_ustad_screen.play_submission',
    'quran_ustad_screen.on_pressed_15',
    'quran_ustad_screen.run_2',
    'quran_ustad_screen.on_pressed_16',
    'quran_ustad_screen.on_pressed_17',
    'quran_ustad_screen.play_submission_2',
    'quran_ustad_screen.on_pressed_18',
    'quran_ustad_screen.run_3',
    'quran_ustad_screen.run_4',
    'quran_ustad_screen.on_pressed_19',
    'quran_ustad_screen.on_pressed_20',
    'quran_ustad_screen.on_pressed_21',
    'quran_ustad_screen.stop_playback',
    'quran_ustad_screen.run_5',
    'quran_ustad_screen.on_pressed_22',
    'quran_ustad_screen.run_6',
    'quran_ustad_screen.run_7',
    'quran_ustad_screen.on_pressed_23',
    'reader_companion_screen.on_pressed',
    'reader_companion_screen.on_pressed_2',
    'reader_companion_screen.on_pressed_3',
    'reader_companion_screen.on_pressed_4',
    'reader_companion_screen.on_changed',
    'reader_companion_screen.run',
    'reader_companion_screen.on_changed_2',
    'reader_companion_screen.on_changed_3',
    'reader_companion_screen.on_pressed_5',
    'reader_companion_screen.on_pressed_6',
    'reader_companion_screen.run_2',
    'reader_companion_screen.on_pressed_7',
    'reader_companion_screen.run_3',
    'reader_companion_screen.on_pressed_8',
    'reader_companion_screen.on_pressed_9',
    'reader_companion_screen.on_pressed_10',
    'reader_companion_screen.on_tap',
    'reader_companion_screen.run_4',
    'reader_companion_screen.add_verse',
    'reader_companion_screen.run_5',
    'reader_companion_screen.on_pressed_11',
    'reader_companion_screen.on_pressed_12',
    'reader_companion_screen.on_pressed_13',
    'reader_companion_screen.import_file',
    'reader_companion_screen.on_pressed_14',
    'reader_companion_screen.run_6',
    'reader_companion_screen.share_challenge',
    'reader_companion_screen.run_7',
    'reader_companion_screen.on_pressed_15',
    'reader_mushaf_tools_screen.on_pressed',
    'reader_mushaf_tools_screen.on_pressed_2',
    'reader_mushaf_tools_screen.on_pressed_3',
    'reader_mushaf_tools_screen.on_pressed_4',
    'reader_mushaf_tools_screen.on_pressed_5',
    'reader_mushaf_tools_screen.on_tap',
    'reader_mushaf_tools_screen.on_changed',
    'reader_mushaf_tools_screen.on_pressed_6',
    'reader_mushaf_tools_screen.save_anchor',
    'reader_mushaf_tools_screen.open_anchor',
    'reader_mushaf_tools_screen.run',
    'reader_mushaf_tools_screen.save_print',
    'reader_mushaf_tools_screen.save_print_2',
    'reader_mushaf_tools_screen.run_2',
    'reader_mushaf_tools_screen.on_pressed_7',
    'reader_mushaf_tools_screen.add_pair',
    'reader_mushaf_tools_screen.on_pressed_8',
    'reader_mushaf_tools_screen.open_anchor_2',
    'reader_mushaf_tools_screen.run_3',
    'reader_mushaf_tools_screen.on_changed_2',
    'reader_mushaf_tools_screen.on_changed_3',
    'reader_mushaf_tools_screen.on_pressed_9',
    'reader_mushaf_tools_screen.on_pressed_10',
    'reader_mushaf_tools_screen.run_4',
    'reader_mushaf_tools_screen.import_transfer',
    'reader_mushaf_tools_screen.on_changed_4',
    'reader_mushaf_tools_screen.on_pressed_11',
    'reader_personal_learning_screen.run',
    'reader_personal_learning_screen.on_changed',
    'reader_personal_learning_screen.on_selected',
    'reader_personal_learning_screen.on_selected_2',
    'reader_personal_learning_screen.on_selected_3',
    'reader_personal_learning_screen.on_pressed',
    'reader_personal_learning_screen.on_pressed_2',
    'reader_personal_learning_screen.on_changed_2',
    'reader_personal_learning_screen.on_pressed_3',
    'reader_personal_learning_screen.on_changed_3',
    'reader_personal_learning_screen.run_2',
    'reader_personal_learning_screen.on_changed_4',
    'reader_personal_learning_screen.on_changed_5',
    'reader_personal_learning_screen.on_changed_6',
    'reader_practice_screen.run',
    'reader_practice_screen.run_2',
    'reader_practice_screen.run_3',
    'reader_practice_screen.run_4',
    'reader_practice_screen.run_5',
    'reader_practice_screen.on_pressed',
    'reader_practice_screen.on_pressed_2',
    'reader_practice_screen.run_6',
    'reader_practice_screen.on_pressed_3',
    'reader_scan_match_screen.on_pressed',
    'reader_scan_match_screen.on_pressed_2',
    'reader_scan_match_screen.on_pressed_3',
    'reader_scan_match_screen.on_pressed_4',
    'reader_scan_match_screen.on_changed',
    'reader_scan_match_screen.on_changed_2',
    'reader_scan_match_screen.on_pressed_5',
    'reader_scan_match_screen.on_pressed_6',
    'reader_scan_match_screen.on_tap',
    'reader_together_screen.on_pressed',
    'reader_together_screen.on_pressed_2',
    'reader_together_screen.on_pressed_3',
    'reader_together_screen.on_pressed_4',
    'reader_together_screen.on_pressed_5',
    'reader_together_screen.start',
    'reader_together_screen.on_changed',
    'reader_together_screen.start_2',
    'reader_utilities_screen.on_pressed',
    'reader_utilities_screen.on_pressed_2',
    'reader_utilities_screen.on_pressed_3',
    'reader_utilities_screen.on_selected',
    'reader_utilities_screen.open',
    'reader_utilities_screen.on_pressed_4',
    'reader_utilities_screen.audio_practice_service',
    'reader_utilities_screen.on_pressed_5',
    'reader_utilities_screen.remove',
    'worship_hub_screen.on_tap',
    'worship_hub_screen.on_pressed',
    'worship_hub_screen.on_pressed_2',
    'worship_hub_screen.run',
    'worship_hub_screen.run_2',
    'worship_hub_screen.on_pressed_3',
    'worship_hub_screen.on_pressed_4',
    'worship_hub_screen.run_3',
    'worship_hub_screen.run_4',
    'worship_hub_screen.run_5',
    'worship_hub_screen.on_pressed_5',
    'worship_hub_screen.on_changed',
    'worship_hub_screen.on_changed_2',
    'worship_hub_screen.run_6',
    'worship_hub_screen.on_changed_3',
    'worship_hub_screen.on_changed_4',
    'worship_hub_screen.on_changed_5',
    'worship_hub_screen.on_pressed_6',
    'worship_hub_screen.on_pressed_7',
    'worship_hub_screen.on_pressed_8',
    'worship_hub_screen.on_pressed_9',
    'worship_hub_screen.on_changed_6',
    'worship_hub_screen.on_changed_7',
    'worship_hub_screen.run_7',
    'worship_hub_screen.on_pressed_10',
    'worship_hub_screen.on_pressed_11',
    'worship_learning_screen.on_pressed',
    'worship_learning_screen.stop_audio',
    'worship_learning_screen.on_pressed_2',
    'worship_learning_screen.copy',
    'worship_learning_screen.run',
    'worship_learning_screen.on_pressed_3',
    'worship_learning_screen.run_2',
    'worship_learning_screen.run_3',
    'worship_learning_screen.stop_audio_2',
    'worship_learning_screen.on_changed',
    'worship_learning_screen.run_4',
    'worship_learning_screen.run_5',
    'worship_learning_screen.reset_counter',
    'worship_learning_screen.on_pressed_4',
    'worship_learning_screen.on_pressed_5',
    'worship_learning_screen.show_letter',
    'worship_learning_screen.run_6',
    'worship_learning_screen.on_pressed_6',
    'worship_learning_screen.on_pressed_7',
    'worship_learning_screen.run_7',
    'worship_learning_screen.on_selected',
    'worship_learning_screen.on_selected_2',
    'worship_learning_screen.stop_device_speech',
    'app_page_header.on_pressed',
    'home_daily_cards.on_tap',
    'home_daily_cards.on_tap_2',
    'home_daily_cards.on_pressed',
    'home_daily_cards.on_tap_3',
    'home_daily_cards.on_pressed_2',
    'home_daily_cards.share',
    'home_daily_cards.on_tap_4',
    'home_daily_cards.on_pressed_3',
    'home_daily_cards.on_pressed_4',
    'home_hero_card.on_pressed',
    'home_hero_card.on_tap',
    'home_sections.on_tap',
    'home_sections.on_pressed',
    'home_sections.on_tap_2',
    'home_sections.on_tap_3',
    'home_sections.on_pressed_2',
    'home_sections.on_tap_4',
    'jump_to_page_dialog.text',
    'jump_to_page_dialog.on_pressed',
    'jump_to_page_dialog.text_2',
    'kanzul_iman_study_sheet.on_selected',
    'kanzul_iman_study_sheet.on_selected_2',
    'kanzul_iman_study_sheet.on_pressed',
    'mushaf_page_widget.on_tap',
    'placeholder_quran_page.on_pressed',
    'placeholder_quran_page.on_pressed_2',
    'prayer_reminder_banner.on_pressed',
    'prayer_reminder_banner.on_pressed_2',
    'reader_account_settings.export_backup',
    'reader_account_settings.on_pressed',
    'reader_account_settings.on_pressed_2',
    'reader_account_settings.on_pressed_3',
    'reader_account_settings.on_pressed_4',
    'reader_account_settings.on_changed',
    'reader_account_settings.on_pressed_5',
    'reader_account_settings.on_pressed_6',
    'reader_account_settings.on_pressed_7',
    'reader_account_settings.prepare_reader_account',
    'reader_account_settings.on_pressed_8',
    'reader_account_settings.on_pressed_9',
    'reader_account_settings.cancel_reader_pairing_code',
    'reader_account_settings.on_pressed_10',
    'reader_account_settings.open_account',
    'reader_account_settings.open_account_2',
    'reader_account_settings.open_account_3',
    'reader_account_settings.show_pairing',
    'reader_account_settings.open_account_4',
    'reader_app_bar.on_pressed',
    'reader_app_bar.on_pressed_2',
    'reader_app_bar.toggle_page_night_mode',
    'reader_app_bar.on_pressed_3',
    'reader_app_bar.on_selected',
    'reader_app_bar.on_pressed_4',
    'reader_app_bar.on_pressed_5',
    'reader_app_bar.on_tap',
    'reader_app_bar.on_pressed_6',
    'reader_audio_practice_panel.on_changed',
    'reader_audio_practice_panel.on_pressed',
    'reader_audio_practice_panel.on_pressed_2',
    'reader_audio_practice_panel.on_pressed_3',
    'reader_audio_practice_panel.on_pressed_4',
    'reader_audio_practice_panel.on_changed_2',
    'reader_audio_practice_panel.on_changed_3',
    'reader_audio_practice_panel.on_pressed_5',
    'reader_audio_practice_panel.on_pressed_6',
    'reader_audio_practice_panel.on_changed_4',
    'reader_audio_practice_panel.on_changed_5',
    'reader_audio_sheet.on_tap',
    'reader_audio_sheet.play_selected_surah',
    'reader_audio_sheet.stop_audio',
    'reader_audio_sheet.is_selected_audio_downloaded',
    'reader_audio_sheet.is_selected_audio_downloaded_2',
    'reader_audio_sheet.chapters',
    'reader_audio_sheet.reciters',
    'reader_audio_sheet.seek_audio',
    'reader_audio_sheet.toggle_audio_repeat',
    'reader_bookmarks_sheet.on_pressed',
    'reader_bookmarks_sheet.create_bookmark_folder',
    'reader_bookmarks_sheet.on_pressed_2',
    'reader_bookmarks_sheet.jump_to_page',
    'reader_bookmarks_sheet.jump_to_page_2',
    'reader_bottom_dock.on_tap',
    'reader_bottom_dock.on_tap_2',
    'reader_bottom_dock.pause_audio',
    'reader_bottom_dock.on_tap_3',
    'reader_browser_reminder_settings.on_changed',
    'reader_browser_reminder_settings.on_pressed',
    'reader_compare_sheet.on_pressed',
    'reader_compare_sheet.on_pressed_2',
    'reader_controls_overlay.on_pressed',
    'reader_controls_overlay.on_pressed_2',
    'reader_controls_overlay.on_pressed_3',
    'reader_dashboard_sheet.on_pressed',
    'reader_dashboard_sheet.on_pressed_2',
    'reader_dashboard_sheet.on_pressed_3',
    'reader_dashboard_sheet.on_pressed_4',
    'reader_dashboard_sheet.on_pressed_5',
    'reader_dashboard_sheet.on_pressed_6',
    'reader_dashboard_sheet.on_pressed_7',
    'reader_dashboard_sheet.on_pressed_8',
    'reader_dashboard_sheet.on_pressed_9',
    'reader_dashboard_sheet.on_pressed_10',
    'reader_dashboard_sheet.copy_to_clipboard',
    'reader_dashboard_sheet.copy_to_clipboard_2',
    'reader_dashboard_sheet.share_text',
    'reader_dashboard_sheet.share_notes_export',
    'reader_dashboard_sheet.on_pressed_11',
    'reader_hifz_line_mask.on_pressed',
    'reader_hifz_line_mask.on_pressed_2',
    'reader_hifz_trainer_sheet.toggle_lines_visibility',
    'reader_hifz_trainer_sheet.on_pressed',
    'reader_insights_sheet.toggle_favorite_page',
    'reader_insights_sheet.toggle_bookmark_current_page',
    'reader_insights_sheet.on_selected',
    'reader_insights_sheet.on_pressed',
    'reader_insights_sheet.on_changed',
    'reader_insights_sheet.set_daily_target_pages',
    'reader_insights_sheet.open_page',
    'reader_insights_sheet.save_current_note',
    'reader_insights_sheet.open_page_2',
    'reader_insights_sheet.on_pressed_2',
    'reader_interruption_sheet.on_pressed',
    'reader_interruption_sheet.on_pressed_2',
    'reader_local_data_settings.on_pressed',
    'reader_local_data_settings.on_tap',
    'reader_local_data_settings.on_pressed_2',
    'reader_local_data_settings.on_pressed_3',
    'reader_local_data_settings.run',
    'reader_local_data_settings.on_pressed_4',
    'reader_local_data_settings.on_pressed_5',
    'reader_local_data_settings.on_pressed_6',
    'reader_local_data_settings.on_pressed_7',
    'reader_local_data_settings.on_pressed_8',
    'reader_local_data_settings.on_pressed_9',
    'reader_now_playing_bar.on_tap',
    'reader_now_playing_bar.pause_audio',
    'reader_now_playing_bar.stop_audio',
    'reader_page_pin_overlay.on_tap',
    'reader_page_pin_overlay.on_selected',
    'reader_page_pin_overlay.on_changed',
    'reader_page_pin_overlay.on_pressed',
    'reader_page_pin_overlay.on_pressed_2',
    'reader_page_pin_overlay.on_pressed_3',
    'reader_page_pin_overlay.on_pressed_4',
    'reader_page_pin_overlay.on_pressed_5',
    'reader_page_pin_overlay.show_notebook',
    'reader_page_pin_overlay.start_editing',
    'reader_page_pin_overlay.on_pressed_6',
    'reader_page_pin_overlay.on_pressed_7',
    'reader_page_pin_overlay.on_pressed_8',
    'reader_page_pin_overlay.on_pressed_9',
    'reader_page_pin_overlay.on_changed_2',
    'reader_page_strip_sheet.on_tap',
    'reader_recording_library.save',
    'reader_recording_library.on_pressed',
    'reader_recording_library.on_pressed_2',
    'reader_recording_library.on_pressed_3',
    'reader_recording_library.on_pressed_4',
    'reader_recording_library.on_pressed_5',
    'reader_recording_library.run',
    'reader_recording_library.run_2',
    'reader_recording_library.on_pressed_6',
    'reader_recording_library.on_changed',
    'reader_recording_library.run_3',
    'reader_recording_library.delete',
    'reader_reminder_banner.on_pressed',
    'reader_reminder_settings.on_changed',
    'reader_reminder_settings.on_pressed',
    'reader_reminder_settings.on_pressed_2',
    'reader_scan_magnifier.on_pressed',
    'reader_scan_magnifier.on_changed',
    'reader_search_sheet.on_tap',
    'reader_search_sheet.on_tap_2',
    'reader_search_sheet.animate_to',
    'reader_search_sheet.on_tap_3',
    'reader_search_sheet.on_tap_4',
    'reader_searchable_dropdown.on_tap',
    'reader_searchable_dropdown.on_pressed',
    'reader_searchable_dropdown.on_changed',
    'reader_searchable_dropdown.on_tap_2',
    'reader_settings_sheet.on_changed',
    'reader_settings_sheet.on_tap',
    'reader_settings_sheet.on_tap_2',
    'reader_settings_sheet.on_selected',
    'reader_settings_sheet.on_changed_2',
    'reader_settings_sheet.on_changed_3',
    'reader_settings_sheet.on_changed_4',
    'reader_settings_sheet.on_changed_5',
    'reader_settings_sheet.on_changed_6',
    'reader_settings_sheet.on_changed_7',
    'reader_settings_sheet.on_changed_8',
    'reader_settings_sheet.on_changed_9',
    'reader_settings_sheet.on_changed_10',
    'reader_settings_sheet.on_changed_11',
    'reader_settings_sheet.on_selected_2',
    'reader_settings_sheet.on_changed_12',
    'reader_settings_sheet.on_changed_13',
    'reader_settings_sheet.on_changed_14',
    'reader_settings_sheet.on_tap_3',
    'reader_settings_sheet.on_changed_15',
    'reader_settings_sheet.on_changed_16',
    'reader_settings_sheet.on_tap_4',
    'reader_settings_sheet.on_changed_17',
    'reader_settings_sheet.on_selected_3',
    'reader_settings_sheet.set_language',
    'reader_sheet_frame.on_tap',
    'reader_translation_drawer.on_tap',
    'reader_zoom_viewport.on_changed',
    'reader_zoom_viewport.on_changed_2',
    'reader_zoom_viewport.on_changed_3',
    'reader_zoom_viewport.on_pressed',
    'reader_zoom_viewport.show_ruler',
    'reader_zoom_viewport.on_pressed_2',
    'reader_zoom_viewport.on_pressed_3',
    'reader_zoom_viewport.on_pressed_4',
  };
  static const screenIds = <String>{
    'dialog', 'home_quran', 'home_listen', 'home_prayer', 'home_more',
    'surah_index', 'juz_index',
    'ayah_audio_follow',
    'prayer_settings',
    'quran_ai_studio',
    'quran_asset_packs',
    'quran_bookmarks',
    'quran_growth_hub',
    'quran_onboarding',
    'quran_reader',
    'quran_search',
    'quran_settings',
    'quran_study',
    'quran_ustad',
    'reader_companion',
    'reader_mushaf_tools',
    'reader_personal_learning',
    'reader_practice',
    'reader_scan_match',
    'reader_together',
    'reader_utilities',
    'worship_hub',
    'worship_learning',
  };

  static const tabSources = <String>{'reader_companion_screen', 'reader_mushaf_tools_screen', 'reader_personal_learning_screen', 'reader_practice_screen', 'reader_utilities_screen', 'worship_learning_screen', 'reader_search_sheet', 'prayer_settings_screen', 'quran_growth_hub_screen', 'reader_audio_sheet', 'reader_settings_sheet'};

  bool get _canSend => supported && _enabled && !_withdrawn && !_busy && !_failed && _foreground;

  Future<void> _send(String name, Map<String, Object> parameters,
      {int? generation}) async {
    if (!_canSend || (generation != null && generation != _generation)) return;
    try {
      await _adapter.logEvent(name, parameters);
    } catch (_) {
      // Measurement must never interrupt a user action or escape unawaited.
    }
  }

  bool actionEvent(String id, {String result = 'tap', int? generation}) {
    if (!actionIds.contains(id) ||
        !const {'tap', 'returned', 'threw'}.contains(result) || !_canSend ||
        (generation != null && generation != _generation)) return false;
    final now = _now();
    if (result == 'tap') {
      final last = _lastAction[id];
      if (last != null && now.difference(last).inMilliseconds < 500) { return false; }
      _lastAction[id] = now;
    }
    unawaited(_send('ui_action', {'action': id, 'feature': id.split('.').first, 'result': result},
        generation: generation));
    return true;
  }

  R Function()? action<R>(String id, R Function()? callback) =>
      callback == null ? null : () => _invoke(id, callback);

  R Function(T)? change<T, R>(String id, R Function(T)? callback) =>
      callback == null ? null : (value) {
        final result = _invoke(id, () => callback(value));
        const tabActions = {
          'prayer_settings_screen.on_tap': 'prayer_settings_screen',
          'quran_growth_hub_screen.on_tap': 'quran_growth_hub_screen',
          'reader_audio_sheet.on_tap': 'reader_audio_sheet',
          'reader_settings_sheet.on_tap_3': 'reader_settings_sheet',
        };
        final source = tabActions[id];
        if (source != null && value is int) tabEvent(source, value);
        return result;
      };

  void tabEvent(String source, int index) {
    if (!tabSources.contains(source) || index < 0 || index >= 16) return;
    unawaited(_send('feature_tab', {'feature': source, 'tab_index': index}));
  }

  R _invoke<R>(String id, R Function() callback) {
    final generation = _generation;
    final allowed = _canSend;
    final measured = allowed && actionEvent(id, generation: generation);
    try {
      final result = callback();
      if (measured) {
        if (result is Future) {
          unawaited(result.then<void>((_) =>
              actionEvent(id, result: 'returned', generation: generation),
              onError: (Object _, StackTrace __) =>
                  actionEvent(id, result: 'threw', generation: generation)));
        } else {
          actionEvent(id, result: 'returned', generation: generation);
        }
      }
      return result;
    } catch (_) {
      if (measured) actionEvent(id, result: 'threw', generation: generation);
      rethrow;
    }
  }

  void preference(String key, String value) {
    const values = <String, Set<String>>{
      'language': {'en', 'ur', 'ar'},
      'theme': {'light', 'dark'},
      'edition': {'10_lines', '13_lines', '14_lines', '15_lines', '16_lines',
        '17_lines', 'kanzul_iman'},
    };
    if (values[key]?.contains(value) != true) { return; }
    unawaited(_send('preference_changed', {'preference': key, 'value': value}));
  }

  void technicalResult(String operation, String result) {
    if (!const {'audio_playback', 'audio_download', 'scan_download', 'startup',
          'reader_page', 'page_navigation', 'app_render'}.contains(operation) ||
        !const {'ready', 'failed', 'completed', 'started', 'paused', 'stopped'}
            .contains(result)) return;
    if (!_canSend) return;
    final key = '$operation:$result';
    final last = _lastResult[key];
    final now = _now();
    if (last != null && now.difference(last).inMilliseconds < 1000) return;
    _lastResult[key] = now;
    unawaited(_send('operation_result', {'operation': operation, 'result': result}));
  }

  void registerScreen(Route<dynamic> route, String screen) {
    if (!screenIds.contains(screen)) return;
    _routes[route] = screen;
    if (route.isCurrent) _show(screen);
  }

  void unregisterScreen(Route<dynamic> route, String screen) {
    if (_routes[route] == screen) _routes.remove(route);
  }

  void showRoute(Route<dynamic>? route) {
    _show(route == null ? null : _routes[route] ??
        (route is PopupRoute<dynamic> ? 'dialog' : null));
  }

  void _show(String? screen) {
    if (_screen == screen) return;
    _flushScreen();
    _screen = screen;
    _screenStarted = _now();
    if (screen != null) {
      unawaited(_send('screen_view', {'screen_name': screen}));
    }
  }

  void _flushScreen() {
    final started = _screenStarted;
    final screen = _screen;
    _screenStarted = null;
    if (started == null || screen == null) return;
    final seconds = _now().difference(started).inSeconds.clamp(0, 86400);
    if (seconds == 0) return;
    unawaited(_send('screen_engagement',
        {'screen': screen, 'duration_seconds': seconds}));
    if (screen == 'quran_reader') {
      unawaited(_send('reading_session', {'duration_seconds': seconds}));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    if (!foreground) _flushScreen();
    _foreground = foreground;
    _screenStarted = foreground ? _now() : null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _routes.clear();
    _lastAction.clear();
    super.dispose();
  }

  bool get hasChoice => _preferences?.containsKey(consentKey) ?? false;
  bool get enabled => _enabled;
  bool get busy => _busy;
  bool get failed => _failed;

  Future<void> initialize() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    if (!supported) return;
    WidgetsBinding.instance.addObserver(this);
    try {
      _preferences = await _loadPreferences();
      await _apply(_preferences!.getBool(consentKey) == true,
          persist: false, generation: 0);
    } catch (_) {
      await _apply(false, persist: false, generation: _generation);
      _failed = true;
      notifyListeners();
    }
  }

  Future<bool> setEnabled(bool value) {
    if (!supported) return Future<bool>.value(false);
    _withdrawn = true;
    final generation = ++_generation;
    final result = _pending.then((_) async {
      await initialize();
      return _apply(value, persist: true, generation: generation);
    });
    _pending = result.then<void>((_) {});
    return result;
  }

  Future<bool> _apply(bool value,
      {required bool persist, required int generation}) async {
    if (generation != _generation) return false;
    _busy = true;
    _failed = false;
    notifyListeners();
    try {
      if (!_sdkReady) {
        await _adapter.initialize();
        _sdkReady = true;
      }
      await _adapter.setCollectionEnabled(false);
      _enabled = false;
      _screenStarted = null;
      _lastAction.clear();
      _lastResult.clear();
      if (persist) {
        _preferences ??= await _loadPreferences();
        if (!await _preferences!.setBool(consentKey, value)) {
          throw StateError('Consent could not be saved');
        }
      }
      final allow = value && generation == _generation;
      await _adapter.setConsent(analyticsStorage: allow, adStorage: false,
          adUserData: false, adPersonalization: false);
      if (allow && generation == _generation) {
        await _adapter.setCollectionEnabled(true);
        _enabled = true;
        _withdrawn = false;
        _screenStarted = _now();
      } else {
        await _adapter.resetData();
      }
      return generation == _generation;
    } catch (_) {
      _failed = true;
      try {
        if (_sdkReady) await _adapter.setCollectionEnabled(false);
        _enabled = false;
      } catch (_) {
        // Retain the last confirmed state so the user can retry switching off.
      }
      try {
        await _preferences?.setBool(consentKey, false);
      } catch (_) {
        // Keep reading available when local storage or the SDK is unavailable.
      }
      return false;
    } finally {
      _busy = false;
      if (_enabled && _screen != null) {
        unawaited(_send('screen_view', {'screen_name': _screen!}));
      }
      notifyListeners();
    }
  }
}


class ReaderAnalyticsObserver extends NavigatorObserver {
  ReaderAnalyticsObserver({ReaderAnalyticsService? service})
      : service = service ?? ReaderAnalyticsService.instance;
  final ReaderAnalyticsService service;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      service.showRoute(route);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    service.showRoute(previousRoute);
    service._routes.remove(route);
  }
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    service._routes.remove(route);
  }
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    service.showRoute(newRoute);
    service._routes.remove(oldRoute);
  }
}

/// Metadata only: layout, gestures and route settings remain unchanged.
class ReaderAnalyticsScreen extends StatefulWidget {
  const ReaderAnalyticsScreen({super.key, required this.name,
      required this.child, this.service});
  final String name;
  final Widget child;
  final ReaderAnalyticsService? service;

  @override
  State<ReaderAnalyticsScreen> createState() => _ReaderAnalyticsScreenState();
}

class _ReaderAnalyticsScreenState extends State<ReaderAnalyticsScreen> {
  Route<dynamic>? _route;
  ReaderAnalyticsService get _service =>
      widget.service ?? ReaderAnalyticsService.instance;

  void _register() {
    final route = _route;
    if (route != null && mounted) _service.registerScreen(route, widget.name);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _register());
  }

  @override
  void didUpdateWidget(ReaderAnalyticsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.name != widget.name) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _register());
    }
  }

  @override
  void dispose() {
    final route = _route;
    if (route != null) _service.unregisterScreen(route, widget.name);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}


class ReaderAnalyticsTabs extends StatefulWidget {
  const ReaderAnalyticsTabs({super.key, required this.source, required this.child,
      this.service});
  final String source;
  final TabBarView child;
  final ReaderAnalyticsService? service;
  @override
  State<ReaderAnalyticsTabs> createState() => _ReaderAnalyticsTabsState();
}

class _ReaderAnalyticsTabsState extends State<ReaderAnalyticsTabs> {
  TabController? _controller;
  int? _lastIndex;

  void _record() {
    final controller = _controller;
    if (!mounted || controller == null || controller.indexIsChanging ||
        (ModalRoute.of(context)?.isCurrent == false) ||
        _lastIndex == controller.index) return;
    _lastIndex = controller.index;
    (widget.service ?? ReaderAnalyticsService.instance)
        .tabEvent(widget.source, controller.index);
  }

  void _bind() {
    final next = widget.child.controller ?? DefaultTabController.maybeOf(context);
    if (!identical(next, _controller)) {
      _controller?.removeListener(_record);
      _controller = next;
      _lastIndex = null;
      _controller?.addListener(_record);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _record());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bind();
  }
  @override
  void didUpdateWidget(ReaderAnalyticsTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bind();
  }
  @override
  void dispose() {
    _controller?.removeListener(_record);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => widget.child;
}
