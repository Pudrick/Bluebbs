class ThreadTitleMaskRule {
  final List<String> prefixes;
  final String label;

  const ThreadTitleMaskRule({required this.prefixes, required this.label});

  bool matches(String title) {
    final normalizedTitle = title.trimLeft();
    return prefixes.any(normalizedTitle.startsWith);
  }
}

const String kSpoilerThreadTitlePrefix = '[剧透]';

bool hasSpoilerThreadTitlePrefix(String title) {
  final normalizedTitle = title.trimLeft();
  return normalizedTitle.startsWith(kSpoilerThreadTitlePrefix);
}

String removeSpoilerThreadTitlePrefix(String title) {
  final normalizedTitle = title.trimLeft();
  if (!normalizedTitle.startsWith(kSpoilerThreadTitlePrefix)) {
    return title;
  }

  return normalizedTitle.substring(kSpoilerThreadTitlePrefix.length).trimLeft();
}

String buildThreadTitleForSubmission(String title, {required bool isSpoiler}) {
  if (!isSpoiler) {
    return title;
  }

  final normalizedTitle = removeSpoilerThreadTitlePrefix(title).trimLeft();
  return '$kSpoilerThreadTitlePrefix$normalizedTitle';
}

// Add more prefix rules here when other title-based masks are needed.
const List<ThreadTitleMaskRule> kThreadTitleMaskRules = [
  ThreadTitleMaskRule(prefixes: [kSpoilerThreadTitlePrefix], label: '剧透'),
];

ThreadTitleMaskRule? matchThreadTitleMaskRule(
  String title, {
  List<ThreadTitleMaskRule> rules = kThreadTitleMaskRules,
}) {
  for (final rule in rules) {
    if (rule.matches(title)) {
      return rule;
    }
  }

  return null;
}
