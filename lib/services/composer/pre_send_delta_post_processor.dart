import 'dart:convert';

import 'package:flutter/foundation.dart';

enum ComposerDeltaPostProcessStage { preview, submit }

@immutable
class ComposerDeltaPostProcessContext {
  final ComposerDeltaPostProcessStage stage;

  const ComposerDeltaPostProcessContext({required this.stage});
}

abstract class PreSendDeltaPostProcessor {
  const PreSendDeltaPostProcessor();

  List<Map<String, dynamic>> process(
    List<Map<String, dynamic>> deltaJson, {
    ComposerDeltaPostProcessContext context =
        const ComposerDeltaPostProcessContext(
          stage: ComposerDeltaPostProcessStage.submit,
        ),
  });
}

class PassthroughPreSendDeltaPostProcessor
    implements PreSendDeltaPostProcessor {
  const PassthroughPreSendDeltaPostProcessor();

  @override
  List<Map<String, dynamic>> process(
    List<Map<String, dynamic>> deltaJson, {
    ComposerDeltaPostProcessContext context =
        const ComposerDeltaPostProcessContext(
          stage: ComposerDeltaPostProcessStage.submit,
        ),
  }) {
    return _cloneDeltaJson(deltaJson);
  }
}

class CompositePreSendDeltaPostProcessor implements PreSendDeltaPostProcessor {
  final List<PreSendDeltaPostProcessor> processors;

  const CompositePreSendDeltaPostProcessor({required this.processors});

  @override
  List<Map<String, dynamic>> process(
    List<Map<String, dynamic>> deltaJson, {
    ComposerDeltaPostProcessContext context =
        const ComposerDeltaPostProcessContext(
          stage: ComposerDeltaPostProcessStage.submit,
        ),
  }) {
    var current = _cloneDeltaJson(deltaJson);
    for (final processor in processors) {
      current = processor.process(current, context: context);
    }
    return current;
  }
}

typedef ComposerRegexReplacementBuilder =
    String Function(RegExpMatch match, ComposerDeltaPostProcessContext context);

@immutable
class ComposerRegexTextReplacementRule {
  final RegExp pattern;
  final ComposerRegexReplacementBuilder replacementBuilder;

  const ComposerRegexTextReplacementRule({
    required this.pattern,
    required this.replacementBuilder,
  });
}

class RegexTextDeltaPostProcessor implements PreSendDeltaPostProcessor {
  final List<ComposerRegexTextReplacementRule> rules;

  const RegexTextDeltaPostProcessor({required this.rules});

  @override
  List<Map<String, dynamic>> process(
    List<Map<String, dynamic>> deltaJson, {
    ComposerDeltaPostProcessContext context =
        const ComposerDeltaPostProcessContext(
          stage: ComposerDeltaPostProcessStage.submit,
        ),
  }) {
    if (rules.isEmpty || deltaJson.isEmpty) {
      return _cloneDeltaJson(deltaJson);
    }

    final processed = _cloneDeltaJson(deltaJson);
    for (final operation in processed) {
      final insert = operation['insert'];
      if (insert is! String || insert.isEmpty) {
        continue;
      }

      var transformed = insert;
      for (final rule in rules) {
        transformed = transformed.replaceAllMapped(rule.pattern, (match) {
          if (match is RegExpMatch) {
            return rule.replacementBuilder(match, context);
          }
          return match.group(0) ?? '';
        });
      }

      operation['insert'] = transformed;
    }

    return processed;
  }
}

List<Map<String, dynamic>> _cloneDeltaJson(
  List<Map<String, dynamic>> deltaJson,
) {
  final decoded = jsonDecode(jsonEncode(deltaJson)) as List<dynamic>;
  return decoded
      .map((item) => Map<String, dynamic>.from(item as Map))
      .toList(growable: false);
}
