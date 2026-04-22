import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../models/composer/composer_attachment.dart';
import '../../models/composer/quill_embed_models.dart';

enum ComposerDeltaPostProcessStage { preview, submit }

@immutable
class ComposerDeltaPostProcessContext {
  final ComposerDeltaPostProcessStage stage;
  final List<ComposerAttachment> attachments;

  const ComposerDeltaPostProcessContext({
    required this.stage,
    this.attachments = const <ComposerAttachment>[],
  });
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

typedef DiceFaceRoller = int Function(int faces);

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

class DiceRollDeltaPostProcessor implements PreSendDeltaPostProcessor {
  final DiceFaceRoller roller;

  DiceRollDeltaPostProcessor({DiceFaceRoller? roller})
    : roller = roller ?? _defaultDiceFaceRoller;

  @override
  List<Map<String, dynamic>> process(
    List<Map<String, dynamic>> deltaJson, {
    ComposerDeltaPostProcessContext context =
        const ComposerDeltaPostProcessContext(
          stage: ComposerDeltaPostProcessStage.submit,
        ),
  }) {
    final processed = _cloneDeltaJson(deltaJson);
    if (context.stage != ComposerDeltaPostProcessStage.submit ||
        processed.isEmpty) {
      return processed;
    }

    return _processOperations(processed);
  }

  List<Map<String, dynamic>> _processOperations(
    List<Map<String, dynamic>> deltaJson,
  ) {
    for (final operation in deltaJson) {
      final insert = operation['insert'];
      if (insert is! Map) {
        continue;
      }

      final insertMap = Map<String, dynamic>.from(insert);
      final dicePayload = insertMap[bluefishDiceEmbedType];
      if (dicePayload != null) {
        try {
          final diceData = BluefishDiceEmbedData.fromJsonString(
            dicePayload.toString(),
          );
          final rolledResults = List<int>.generate(diceData.count, (_) {
            return roller(diceData.faces);
          });
          final rolledSum = rolledResults.fold<int>(0, (sum, value) {
            return sum + value;
          });
          operation['insert'] = <String, dynamic>{
            ...insertMap,
            bluefishDiceEmbedType: diceData
                .copyWith(results: rolledResults, sum: rolledSum)
                .toJsonString(),
          };
        } catch (_) {
          // Preserve malformed dice embeds as-is.
        }
      }

      final detailsPayload = insertMap[bluefishDetailsEmbedType];
      if (detailsPayload == null) {
        continue;
      }

      try {
        final detailsData = BluefishDetailsEmbedData.fromJsonString(
          detailsPayload.toString(),
        );
        final processedBodyDeltaJson = _processOperations(
          _cloneDeltaJson(detailsData.bodyDeltaJson),
        );
        operation['insert'] = <String, dynamic>{
          ...insertMap,
          bluefishDetailsEmbedType: detailsData
              .copyWith(bodyDeltaJson: processedBodyDeltaJson)
              .toJsonString(),
        };
      } catch (_) {
        // Preserve malformed details embeds as-is.
      }
    }

    return deltaJson;
  }
}

class ImageSourceDeltaPostProcessor implements PreSendDeltaPostProcessor {
  const ImageSourceDeltaPostProcessor();

  @override
  List<Map<String, dynamic>> process(
    List<Map<String, dynamic>> deltaJson, {
    ComposerDeltaPostProcessContext context =
        const ComposerDeltaPostProcessContext(
          stage: ComposerDeltaPostProcessStage.submit,
        ),
  }) {
    final processed = _cloneDeltaJson(deltaJson);
    if (context.stage != ComposerDeltaPostProcessStage.submit ||
        processed.isEmpty) {
      return processed;
    }

    final attachmentsById = <String, ComposerAttachment>{
      for (final attachment in context.attachments)
        if (attachment.id.trim().isNotEmpty) attachment.id: attachment,
    };

    return _processOperations(processed, attachmentsById: attachmentsById);
  }

  List<Map<String, dynamic>> _processOperations(
    List<Map<String, dynamic>> deltaJson, {
    required Map<String, ComposerAttachment> attachmentsById,
  }) {
    for (final operation in deltaJson) {
      final insert = operation['insert'];
      if (insert is! Map) {
        continue;
      }
      final insertMap = Map<String, dynamic>.from(insert);

      final imagePayload = insertMap[bluefishImagePlaceholderEmbedType];
      if (imagePayload != null) {
        try {
          final imageData = BluefishImagePlaceholderEmbedData.fromJsonString(
            imagePayload.toString(),
          );
          final resolvedSourceUrl = _resolveImageSourceUrl(
            imageData,
            attachmentsById: attachmentsById,
          );
          if (resolvedSourceUrl != imageData.sourceUrl) {
            operation['insert'] = <String, dynamic>{
              ...insertMap,
              bluefishImagePlaceholderEmbedType: imageData
                  .copyWith(sourceUrl: resolvedSourceUrl)
                  .toJsonString(),
            };
          }
        } catch (_) {
          // Preserve malformed image embeds as-is.
        }
      }

      final videoPayload = insertMap[bluefishVideoPlaceholderEmbedType];
      if (videoPayload != null) {
        try {
          final videoData = BluefishVideoPlaceholderEmbedData.fromJsonString(
            videoPayload.toString(),
          );
          final resolvedVideoSourceUrl = _resolveVideoSourceUrl(
            videoData,
            attachmentsById: attachmentsById,
          );
          final resolvedPosterUrl = _resolveVideoPosterUrl(
            videoData,
            attachmentsById: attachmentsById,
          );
          if (resolvedVideoSourceUrl != videoData.sourceUrl ||
              resolvedPosterUrl != videoData.posterUrl) {
            operation['insert'] = <String, dynamic>{
              ...insertMap,
              bluefishVideoPlaceholderEmbedType: videoData
                  .copyWith(
                    sourceUrl: resolvedVideoSourceUrl,
                    posterUrl: resolvedPosterUrl,
                  )
                  .toJsonString(),
            };
          }
        } catch (_) {
          // Preserve malformed video embeds as-is.
        }
      }

      final detailsPayload = insertMap[bluefishDetailsEmbedType];
      if (detailsPayload == null) {
        continue;
      }

      try {
        final detailsData = BluefishDetailsEmbedData.fromJsonString(
          detailsPayload.toString(),
        );
        final processedBodyDeltaJson = _processOperations(
          _cloneDeltaJson(detailsData.bodyDeltaJson),
          attachmentsById: attachmentsById,
        );
        operation['insert'] = <String, dynamic>{
          ...insertMap,
          bluefishDetailsEmbedType: detailsData
              .copyWith(bodyDeltaJson: processedBodyDeltaJson)
              .toJsonString(),
        };
      } catch (_) {
        // Preserve malformed details embeds as-is.
      }
    }

    return deltaJson;
  }

  String? _resolveImageSourceUrl(
    BluefishImagePlaceholderEmbedData imageData, {
    required Map<String, ComposerAttachment> attachmentsById,
  }) {
    final attachment = attachmentsById[imageData.attachmentId];
    final remoteUrl = attachment?.remoteUrl?.trim();
    if (remoteUrl != null && remoteUrl.isNotEmpty) {
      return remoteUrl;
    }

    final currentSourceUrl = imageData.sourceUrl?.trim();
    if (currentSourceUrl != null && currentSourceUrl.isNotEmpty) {
      return currentSourceUrl;
    }

    final thumbnailUrl = attachment?.thumbnailUrl?.trim();
    if (thumbnailUrl != null && thumbnailUrl.isNotEmpty) {
      return thumbnailUrl;
    }

    final localPath = attachment?.localPath?.trim();
    if (localPath != null && localPath.isNotEmpty) {
      return localPath;
    }

    return imageData.sourceUrl;
  }

  String? _resolveVideoSourceUrl(
    BluefishVideoPlaceholderEmbedData videoData, {
    required Map<String, ComposerAttachment> attachmentsById,
  }) {
    final attachment = attachmentsById[videoData.attachmentId];
    final signedRemoteUrl = attachment?.signedRemoteUrl?.trim();
    if (signedRemoteUrl != null && signedRemoteUrl.isNotEmpty) {
      return signedRemoteUrl;
    }

    final remoteUrl = attachment?.remoteUrl?.trim();
    if (remoteUrl != null && remoteUrl.isNotEmpty) {
      return remoteUrl;
    }

    final currentSourceUrl = videoData.sourceUrl?.trim();
    if (currentSourceUrl != null && currentSourceUrl.isNotEmpty) {
      return currentSourceUrl;
    }

    final localPath = attachment?.localPath?.trim();
    if (localPath != null && localPath.isNotEmpty) {
      return localPath;
    }

    return videoData.sourceUrl;
  }

  String? _resolveVideoPosterUrl(
    BluefishVideoPlaceholderEmbedData videoData, {
    required Map<String, ComposerAttachment> attachmentsById,
  }) {
    final attachment = attachmentsById[videoData.attachmentId];
    final thumbnailUrl = attachment?.thumbnailUrl?.trim();
    if (thumbnailUrl != null && thumbnailUrl.isNotEmpty) {
      return thumbnailUrl;
    }

    final currentPosterUrl = videoData.posterUrl?.trim();
    if (currentPosterUrl != null && currentPosterUrl.isNotEmpty) {
      return currentPosterUrl;
    }

    return videoData.posterUrl;
  }
}

int _defaultDiceFaceRoller(int faces) {
  final effectiveFaces = faces <= 0 ? 1 : faces;
  return _diceRandom.nextInt(effectiveFaces) + 1;
}

final Random _diceRandom = Random();

List<Map<String, dynamic>> _cloneDeltaJson(
  List<Map<String, dynamic>> deltaJson,
) {
  final decoded = jsonDecode(jsonEncode(deltaJson)) as List<dynamic>;
  return decoded
      .map((item) => Map<String, dynamic>.from(item as Map))
      .toList(growable: false);
}
