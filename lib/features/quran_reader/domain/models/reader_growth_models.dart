import 'reader_settings.dart';

enum ReadingGoalPreset {
  steady,
  ramadan,
  khatam30,
  hifzRevision,
  custom,
}

extension ReadingGoalPresetX on ReadingGoalPreset {
  String get storageValue => switch (this) {
        ReadingGoalPreset.steady => 'steady',
        ReadingGoalPreset.ramadan => 'ramadan',
        ReadingGoalPreset.khatam30 => 'khatam30',
        ReadingGoalPreset.hifzRevision => 'hifzRevision',
        ReadingGoalPreset.custom => 'custom',
      };

  String get label => switch (this) {
        ReadingGoalPreset.steady => 'Steady flow',
        ReadingGoalPreset.ramadan => 'Ramadan khatam',
        ReadingGoalPreset.khatam30 => '30-day khatam',
        ReadingGoalPreset.hifzRevision => 'Hifz revision',
        ReadingGoalPreset.custom => 'Custom goal',
      };

  String get subtitle => switch (this) {
        ReadingGoalPreset.steady =>
          'Balanced reading pace for daily consistency.',
        ReadingGoalPreset.ramadan =>
          'Daily schedule for a Ramadan khatam rhythm.',
        ReadingGoalPreset.khatam30 =>
          'Finish the Quran in 30 days with a clear target.',
        ReadingGoalPreset.hifzRevision =>
          'Focus on memorization review and weak pages.',
        ReadingGoalPreset.custom =>
          'Set your own timeline and pages-per-day target.',
      };

  int get defaultTargetDays => switch (this) {
        ReadingGoalPreset.steady => 60,
        ReadingGoalPreset.ramadan => 30,
        ReadingGoalPreset.khatam30 => 30,
        ReadingGoalPreset.hifzRevision => 45,
        ReadingGoalPreset.custom => 21,
      };

  static ReadingGoalPreset fromStorageValue(String? value) {
    return ReadingGoalPreset.values.firstWhere(
      (preset) => preset.storageValue == value,
      orElse: () => ReadingGoalPreset.steady,
    );
  }
}

class ReaderReadingPlan {
  const ReaderReadingPlan({
    required this.preset,
    required this.targetDays,
    required this.customPagesPerDay,
    required this.createdAtIso,
    this.finishByDate = '',
  });

  const ReaderReadingPlan.defaults()
      : preset = ReadingGoalPreset.steady,
        targetDays = 60,
        customPagesPerDay = 8,
        createdAtIso = '',
        finishByDate = '';

  final ReadingGoalPreset preset;
  final int targetDays;
  final int customPagesPerDay;
  final String createdAtIso;
  final String finishByDate;

  DateTime? get finishDate {
    final date = DateTime.tryParse(finishByDate);
    if (date == null || finishByDate != '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}') return null;
    return date;
  }

  int? daysUntilFinish({DateTime? now}) {
    final finish = finishDate;
    if (finish == null) return null;
    final today = now ?? DateTime.now();
    return DateTime.utc(finish.year, finish.month, finish.day)
        .difference(DateTime.utc(today.year, today.month, today.day)).inDays + 1;
  }

  int effectiveTargetDays({required int fallbackDailyTarget, DateTime? now}) {
    final deadlineDays = daysUntilFinish(now: now);
    if (deadlineDays != null) return deadlineDays < 1 ? 1 : deadlineDays;
    if (preset == ReadingGoalPreset.custom) {
      return targetDays.clamp(1, 365).toInt();
    }
    if (preset == ReadingGoalPreset.steady) {
      return targetDays <= 0
          ? fallbackDailyTarget * 7
          : targetDays.clamp(7, 365).toInt();
    }
    return preset.defaultTargetDays;
  }

  int pagesPerDay({
    required int remainingPages,
    required int fallbackDailyTarget,
    DateTime? now,
  }) {
    if (finishDate != null) {
      if (remainingPages <= 0) return 0;
      return (remainingPages / effectiveTargetDays(fallbackDailyTarget: fallbackDailyTarget, now: now)).ceil();
    }
    if (preset == ReadingGoalPreset.custom) {
      return customPagesPerDay.clamp(1, 40);
    }
    final targetDays = effectiveTargetDays(
      fallbackDailyTarget: fallbackDailyTarget,
    );
    return ((remainingPages <= 0 ? 1 : remainingPages) / targetDays)
        .ceil()
        .clamp(1, 40)
        .toInt();
  }

  ReaderReadingPlan copyWith({
    ReadingGoalPreset? preset,
    int? targetDays,
    int? customPagesPerDay,
    String? createdAtIso,
    String? finishByDate,
  }) {
    return ReaderReadingPlan(
      preset: preset ?? this.preset,
      targetDays: (targetDays ?? this.targetDays).clamp(1, 365).toInt(),
      customPagesPerDay:
          (customPagesPerDay ?? this.customPagesPerDay).clamp(1, 40).toInt(),
      createdAtIso: createdAtIso ?? this.createdAtIso,
      finishByDate: finishByDate ?? this.finishByDate,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'preset': preset.storageValue,
      'targetDays': targetDays,
      'customPagesPerDay': customPagesPerDay,
      'createdAtIso': createdAtIso,
      if (finishDate != null) 'finishByDate': finishByDate,
    };
  }

  static ReaderReadingPlan fromJson(Map<String, dynamic> json) {
    return ReaderReadingPlan(
      preset: ReadingGoalPresetX.fromStorageValue(json['preset'] as String?),
      targetDays: (json['targetDays'] as num? ?? 60).toInt(),
      customPagesPerDay: (json['customPagesPerDay'] as num? ?? 8).toInt(),
      createdAtIso: json['createdAtIso'] as String? ?? '',
      finishByDate: json['finishByDate'] as String? ?? '',
    );
  }
}

enum HifzPageStrength {
  weak,
  steady,
  strong,
}

extension HifzPageStrengthX on HifzPageStrength {
  String get storageValue => switch (this) {
        HifzPageStrength.weak => 'weak',
        HifzPageStrength.steady => 'steady',
        HifzPageStrength.strong => 'strong',
      };

  String get label => switch (this) {
        HifzPageStrength.weak => 'Needs review',
        HifzPageStrength.steady => 'Steady',
        HifzPageStrength.strong => 'Strong',
      };

  int get priorityWeight => switch (this) {
        HifzPageStrength.weak => 3,
        HifzPageStrength.steady => 2,
        HifzPageStrength.strong => 1,
      };

  static HifzPageStrength fromStorageValue(String? value) {
    return HifzPageStrength.values.firstWhere(
      (strength) => strength.storageValue == value,
      orElse: () => HifzPageStrength.steady,
    );
  }
}

class ReaderHifzReviewEntry {
  const ReaderHifzReviewEntry({
    required this.pageNumber,
    this.edition = MushafEdition.lines16,
    this.preferImageMode = true,
    required this.strength,
    required this.updatedAtIso,
    required this.reviewCount,
  });

  final int pageNumber;
  final MushafEdition edition;
  final bool preferImageMode;
  final HifzPageStrength strength;
  final String updatedAtIso;
  final int reviewCount;

  int get reviewIntervalDays => switch (strength) {
        HifzPageStrength.weak => 1,
        HifzPageStrength.steady => 3,
        HifzPageStrength.strong => 7,
      };

  DateTime reviewDueDate({DateTime? now}) {
    final today = (now ?? DateTime.now()).toLocal();
    final parts = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2})(?:T(\d{2}):(\d{2}):(\d{2})(?:\.\d+)?(?:Z|[+-](\d{2}):?(\d{2}))?)?$',
    ).firstMatch(updatedAtIso);
    final parsed = DateTime.tryParse(updatedAtIso);
    if (parts == null || parsed == null) {
      return DateTime(today.year, today.month, today.day);
    }
    final year = int.parse(parts.group(1)!);
    final month = int.parse(parts.group(2)!);
    final day = int.parse(parts.group(3)!);
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day ||
        int.parse(parts.group(4) ?? '0') > 23 ||
        int.parse(parts.group(5) ?? '0') > 59 ||
        int.parse(parts.group(6) ?? '0') > 59 ||
        int.parse(parts.group(7) ?? '0') > 23 ||
        int.parse(parts.group(8) ?? '0') > 59) {
      return DateTime(today.year, today.month, today.day);
    }
    final reviewed = parsed.toLocal();
    return DateTime(
      reviewed.year, reviewed.month, reviewed.day + reviewIntervalDays,
    );
  }

  int daysUntilReview({DateTime? now}) {
    final today = (now ?? DateTime.now()).toLocal();
    final due = reviewDueDate(now: today);
    return DateTime.utc(due.year, due.month, due.day)
        .difference(DateTime.utc(today.year, today.month, today.day))
        .inDays;
  }

  bool isDueForReview({DateTime? now}) => daysUntilReview(now: now) <= 0;

  ReaderHifzReviewEntry copyWith({
    int? pageNumber,
    MushafEdition? edition,
    bool? preferImageMode,
    HifzPageStrength? strength,
    String? updatedAtIso,
    int? reviewCount,
  }) {
    return ReaderHifzReviewEntry(
      pageNumber: pageNumber ?? this.pageNumber,
      edition: edition ?? this.edition,
      preferImageMode: preferImageMode ?? this.preferImageMode,
      strength: strength ?? this.strength,
      updatedAtIso: updatedAtIso ?? this.updatedAtIso,
      reviewCount: reviewCount ?? this.reviewCount,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'pageNumber': pageNumber,
      'edition': edition.storageValue,
      'preferImageMode': preferImageMode,
      'strength': strength.storageValue,
      'updatedAtIso': updatedAtIso,
      'reviewCount': reviewCount,
    };
  }

  static ReaderHifzReviewEntry fromJson(Map<String, dynamic> json, {
    MushafEdition? fallbackEdition,
    bool fallbackPreferImageMode = true,
  }) {
    return ReaderHifzReviewEntry(
      pageNumber: (json['pageNumber'] as num? ?? 1).toInt(),
      edition: MushafEditionX.fromStorageValue(json['edition'] as String? ?? fallbackEdition?.storageValue),
      preferImageMode: json['preferImageMode'] as bool? ?? fallbackPreferImageMode,
      strength: HifzPageStrengthX.fromStorageValue(json['strength'] as String?),
      updatedAtIso: json['updatedAtIso'] as String? ?? '',
      reviewCount: (json['reviewCount'] as num? ?? 0).toInt(),
    );
  }
}

enum ReaderSyncMode {
  localOnly,
  backupExport,
  cloudReady,
}

extension ReaderSyncModeX on ReaderSyncMode {
  String get storageValue => switch (this) {
        ReaderSyncMode.localOnly => 'localOnly',
        ReaderSyncMode.backupExport => 'backupExport',
        ReaderSyncMode.cloudReady => 'cloudReady',
      };

  String get label => switch (this) {
        ReaderSyncMode.localOnly => 'Local only',
        ReaderSyncMode.backupExport => 'Backup export',
        ReaderSyncMode.cloudReady => 'Cloud-ready',
      };

  String get subtitle => switch (this) {
        ReaderSyncMode.localOnly =>
          'Keep bookmarks, notes, and progress only on this device.',
        ReaderSyncMode.backupExport =>
          'Use export files as a manual backup between devices.',
        ReaderSyncMode.cloudReady =>
          'Push and pull bookmarks, notes, progress, and hifz data through the admin backend.',
      };

  static ReaderSyncMode fromStorageValue(String? value) {
    return ReaderSyncMode.values.firstWhere(
      (mode) => mode.storageValue == value,
      orElse: () => ReaderSyncMode.localOnly,
    );
  }
}

class ReaderExperienceSettings {
  const ReaderExperienceSettings({
    required bool largerTextMode,
    this.easyMode = false,
    required this.highContrastMode,
    required this.reducedMotion,
    required this.tajweedMode,
    required this.recitationSyncEnabled,
    required this.syncMode,
  }) : _largerTextMode = largerTextMode;

  const ReaderExperienceSettings.defaults()
      : _largerTextMode = false,
        easyMode = false,
        highContrastMode = false,
        reducedMotion = false,
        tajweedMode = false,
        recitationSyncEnabled = true,
        syncMode = ReaderSyncMode.cloudReady;

  final bool _largerTextMode;
  final bool easyMode;
  bool get largerTextMode => _largerTextMode || easyMode;
  final bool highContrastMode;
  final bool reducedMotion;
  final bool tajweedMode;
  final bool recitationSyncEnabled;
  final ReaderSyncMode syncMode;

  ReaderExperienceSettings copyWith({
    bool? largerTextMode,
    bool? easyMode,
    bool? highContrastMode,
    bool? reducedMotion,
    bool? tajweedMode,
    bool? recitationSyncEnabled,
    ReaderSyncMode? syncMode,
  }) {
    return ReaderExperienceSettings(
      largerTextMode: largerTextMode ?? _largerTextMode,
      easyMode: easyMode ?? this.easyMode,
      highContrastMode: highContrastMode ?? this.highContrastMode,
      reducedMotion: reducedMotion ?? this.reducedMotion,
      tajweedMode: tajweedMode ?? this.tajweedMode,
      recitationSyncEnabled:
          recitationSyncEnabled ?? this.recitationSyncEnabled,
      syncMode: syncMode ?? this.syncMode,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is ReaderExperienceSettings &&
        other._largerTextMode == _largerTextMode &&
        other.easyMode == easyMode &&
        other.highContrastMode == highContrastMode &&
        other.reducedMotion == reducedMotion &&
        other.tajweedMode == tajweedMode &&
        other.recitationSyncEnabled == recitationSyncEnabled &&
        other.syncMode == syncMode;
  }

  @override
  int get hashCode => Object.hash(
        _largerTextMode,
        easyMode,
        highContrastMode,
        reducedMotion,
        tajweedMode,
        recitationSyncEnabled,
        syncMode,
      );

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'largerTextMode': _largerTextMode,
      if (easyMode) 'easyMode': true,
      'highContrastMode': highContrastMode,
      'reducedMotion': reducedMotion,
      'tajweedMode': tajweedMode,
      'recitationSyncEnabled': recitationSyncEnabled,
      'syncMode': syncMode.storageValue,
    };
  }

  static ReaderExperienceSettings fromJson(Map<String, dynamic> json) {
    return ReaderExperienceSettings(
      largerTextMode: json['largerTextMode'] as bool? ?? false,
      easyMode: json['easyMode'] as bool? ?? false,
      highContrastMode: json['highContrastMode'] as bool? ?? false,
      reducedMotion: json['reducedMotion'] as bool? ?? false,
      tajweedMode: json['tajweedMode'] as bool? ?? false,
      recitationSyncEnabled: json['recitationSyncEnabled'] as bool? ?? true,
      syncMode: ReaderSyncModeX.fromStorageValue(
        json['syncMode'] as String?,
      ),
    );
  }
}

enum OfflinePackState {
  downloaded,
  downloading,
  adminManaged,
  localOnly,
  planned,
}

extension OfflinePackStateX on OfflinePackState {
  String get label => switch (this) {
        OfflinePackState.downloaded => 'Available offline',
        OfflinePackState.downloading => 'Downloading',
        OfflinePackState.adminManaged => 'Admin-managed',
        OfflinePackState.localOnly => 'Local only',
        OfflinePackState.planned => 'Pack-ready',
      };
}

class OfflineEditionPack {
  const OfflineEditionPack({
    required this.edition,
    required this.state,
  });

  final MushafEdition edition;
  final OfflinePackState state;

  String get title => edition.label;

  String get subtitle => switch (state) {
        OfflinePackState.downloaded =>
          '${edition.bestUseLabel}. This edition pack is stored on this device for offline use.',
        OfflinePackState.downloading =>
          '${edition.bestUseLabel}. This edition pack is currently downloading to the device.',
        OfflinePackState.adminManaged =>
          '${edition.bestUseLabel}. This edition is currently controlled by the admin dashboard.',
        OfflinePackState.localOnly =>
          '${edition.bestUseLabel}. Keep this as a local-only pack on your device.',
        OfflinePackState.planned =>
          '${edition.bestUseLabel}. Best candidate for a future downloadable edition pack.',
      };
}


class ReaderSurahRevision {
  const ReaderSurahRevision({required this.chapterId, required this.intervalDays,
    required this.dueDate});
  final int chapterId;
  final int intervalDays;
  final DateTime dueDate;
  static const intervals = [1, 3, 7, 14, 30];
  bool isDue(DateTime now) => !dueDate.isAfter(DateTime(now.year, now.month, now.day));
  ReaderSurahRevision reviewed(DateTime now) => ReaderSurahRevision(
    chapterId: chapterId, intervalDays: intervalDays,
    dueDate: DateTime(now.year, now.month, now.day + intervalDays));
  Map<String, dynamic> toJson() => {'chapterId': chapterId,
    'intervalDays': intervalDays, 'dueDate': dueDate.toIso8601String().substring(0, 10)};
  factory ReaderSurahRevision.fromJson(Map<String, dynamic> json) {
    final chapter = json['chapterId'];
    final interval = json['intervalDays'];
    final raw = json['dueDate'];
    final date = raw is String ? DateTime.tryParse(raw) : null;
    if (chapter is! int || chapter < 1 || chapter > 114 || interval is! int || !intervals.contains(interval) ||
        date == null || date.toIso8601String().substring(0, 10) != raw) {
      throw const FormatException('Invalid Surah revision.');
    }
    return ReaderSurahRevision(chapterId: chapter, intervalDays: interval, dueDate: date);
  }
}

Map<String, int> readerReadingTimeByDay(DateTime startedAt, Duration elapsed) {
  if (elapsed.isNegative || elapsed > const Duration(days: 1)) {
    throw ArgumentError('Invalid reading interval.');
  }
  final result = <String, int>{};
  var cursor = startedAt.toLocal();
  var remaining = elapsed.inMilliseconds;
  while (remaining > 0) {
    final midnight = DateTime(cursor.year, cursor.month, cursor.day + 1);
    final available = midnight.difference(cursor).inMilliseconds;
    final part = remaining < available ? remaining : available;
    if (part <= 0) break;
    final key = '${cursor.year.toString().padLeft(4, '0')}-'
        '${cursor.month.toString().padLeft(2, '0')}-${cursor.day.toString().padLeft(2, '0')}';
    result[key] = (result[key] ?? 0) + part;
    remaining -= part;
    cursor = midnight;
  }
  return result;
}


class ReaderReadingToolsBackup {
  ReaderReadingToolsBackup({required Map<String, int> readingTime,
    required List<String> bookmarkFolders, required List<ReaderSurahRevision> surahRevisions})
      : readingTime = Map.unmodifiable(readingTime),
        bookmarkFolders = List.unmodifiable(bookmarkFolders),
        surahRevisions = List.unmodifiable(surahRevisions);
  final Map<String, int> readingTime;
  final List<String> bookmarkFolders;
  final List<ReaderSurahRevision> surahRevisions;

  Map<String, dynamic> toJson() => {
    'version': 1,
    'readingTimeMilliseconds': readingTime,
    'customBookmarkFolders': bookmarkFolders,
    'surahRevisions': surahRevisions.map((entry) => entry.toJson()).toList(),
  };

  factory ReaderReadingToolsBackup.fromJson(Object? source) {
    Never invalid() => throw const FormatException('Invalid reading tools backup.');
    if (source is! Map<String, dynamic> || source['version'] != 1) {
      invalid();
    }
    final times = source['readingTimeMilliseconds'];
    final folders = source['customBookmarkFolders'];
    final revisions = source['surahRevisions'];
    if (times is! Map<String, dynamic> || times.length > 366 ||
        folders is! List || folders.length > 32 || revisions is! List || revisions.length > 114) {
      invalid();
    }
    final readingTime = <String, int>{};
    for (final entry in times.entries) {
      final date = DateTime.tryParse(entry.key);
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(entry.key) || date == null ||
          date.toIso8601String().substring(0, 10) != entry.key ||
          entry.value is! int || entry.value < 0 || entry.value > 86400000) {
        invalid();
      }
      readingTime[entry.key] = entry.value as int;
    }
    final bookmarkFolders = <String>[];
    final names = <String>{};
    for (final folder in folders) {
      if (folder is! String || folder.trim().isEmpty || folder.length > 40 ||
          !names.add(folder.trim().toLowerCase())) {
        invalid();
      }
      bookmarkFolders.add(folder.trim());
    }
    final surahRevisions = <ReaderSurahRevision>[];
    final chapters = <int>{};
    for (final value in revisions) {
      if (value is! Map<String, dynamic>) invalid();
      final entry = ReaderSurahRevision.fromJson(value);
      if (!chapters.add(entry.chapterId)) invalid();
      surahRevisions.add(entry);
    }
    return ReaderReadingToolsBackup(readingTime: readingTime,
      bookmarkFolders: bookmarkFolders, surahRevisions: surahRevisions);
  }
}
