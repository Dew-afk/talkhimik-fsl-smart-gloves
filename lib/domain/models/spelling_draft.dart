import '../../core/constants/confidence.dart';

/// One recognized letter waiting in the spelling draft.
class DraftLetter {
  const DraftLetter({
    required this.wordId,
    required this.text,
    required this.confidence,
    required this.level,
    required this.source,
  });

  final int wordId;

  /// The letter as shown ('H', 'Ñ', 'NG'); letters are the same in both
  /// languages.
  final String text;
  final int confidence;
  final ConfidenceLevel level;
  final String source;
}

/// Letters being fingerspelled into one word (FR-3 spelling mode). Lives
/// in [TranscriptState] until it is committed (after the pause, or "Send
/// now") or discarded.
class SpellingDraft {
  const SpellingDraft({
    required this.letters,
    required this.lastLetterAt,
    required this.commitAt,
  });

  final List<DraftLetter> letters;

  /// When the newest letter arrived (the pause is measured from here).
  final DateTime lastLetterAt;

  /// When the draft sends itself unless another letter arrives.
  final DateTime commitAt;

  String get word => letters.map((l) => l.text).join();

  /// The weakest letter sets the word's confidence badge.
  DraftLetter get weakest =>
      letters.reduce((a, b) => b.confidence < a.confidence ? b : a);
}
