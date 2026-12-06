import 'package:flutter/foundation.dart';

/// What the app remembers about its "rate the app" card.
@immutable
class RatingPromptState {
  const RatingPromptState({
    this.lastPromptAt,
    this.dismissed = false,
    this.rated = false,
  });

  /// When the most recent prompt first appeared.
  final DateTime? lastPromptAt;

  /// The reader answered "Not now" to that prompt.
  final bool dismissed;

  /// The reader tapped "Rate". They are never asked again.
  final bool rated;

  RatingPromptState copyWith({
    DateTime? lastPromptAt,
    bool? dismissed,
    bool? rated,
  }) => RatingPromptState(
    lastPromptAt: lastPromptAt ?? this.lastPromptAt,
    dismissed: dismissed ?? this.dismissed,
    rated: rated ?? this.rated,
  );
}

enum RatingPromptDecision {
  /// Nothing to show.
  hidden,

  /// A positive moment has arrived: show the card and record the time.
  start,

  /// A prompt that began recently is still unanswered: keep showing it.
  keep,
}

/// Rules for the gentle rating card on the home screen.
///
/// * It first appears after a positive moment: a [streakThreshold]-day
///   reading streak or [pagesThreshold] pages read, whichever comes first.
/// * At most one prompt every [cooldown]. An unanswered prompt stays for
///   [visibleFor], then waits out the rest of the cooldown.
/// * Never on the web, never while recitation is playing, never after the
///   reader has tapped "Rate", and only where the store page can be opened.
abstract final class RatingPrompt {
  static const Duration cooldown = Duration(days: 90);
  static const Duration visibleFor = Duration(days: 7);
  static const int streakThreshold = 7;
  static const int pagesThreshold = 30;

  static bool hasPositiveMoment({
    required int streakDays,
    required int totalPagesRead,
  }) => streakDays >= streakThreshold || totalPagesRead >= pagesThreshold;

  static RatingPromptDecision decide({
    required RatingPromptState state,
    required DateTime now,
    required int streakDays,
    required int totalPagesRead,
    required bool isWeb,
    required bool isAndroid,
    required bool canOpenStore,
    required bool audioPlaying,
  }) {
    if (isWeb || !isAndroid || !canOpenStore || audioPlaying || state.rated) {
      return RatingPromptDecision.hidden;
    }
    final last = state.lastPromptAt;
    if (last != null) {
      final since = now.difference(last);
      // A clock set backwards must not reopen the prompt.
      if (since.isNegative) return RatingPromptDecision.hidden;
      if (since < cooldown) {
        return !state.dismissed && since < visibleFor
            ? RatingPromptDecision.keep
            : RatingPromptDecision.hidden;
      }
    }
    return hasPositiveMoment(
          streakDays: streakDays,
          totalPagesRead: totalPagesRead,
        )
        ? RatingPromptDecision.start
        : RatingPromptDecision.hidden;
  }
}
