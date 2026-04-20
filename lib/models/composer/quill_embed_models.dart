import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;

const String bluefishDetailsEmbedType = 'bluefish-details';
const String bluefishImagePlaceholderEmbedType = 'bluefish-image-placeholder';
const String bluefishVideoPlaceholderEmbedType = 'bluefish-video-placeholder';
const String bluefishDividerEmbedType = 'divider';
const Set<String> bluefishBlockEmbedTypes = <String>{
  bluefishDetailsEmbedType,
  bluefishImagePlaceholderEmbedType,
  bluefishVideoPlaceholderEmbedType,
  bluefishDividerEmbedType,
};
const Object _embedFieldUnset = Object();

@immutable
class BluefishDetailsEmbedData {
  final String summary;
  final List<Map<String, dynamic>> bodyDeltaJson;
  final bool initiallyExpanded;

  const BluefishDetailsEmbedData({
    required this.summary,
    required this.bodyDeltaJson,
    this.initiallyExpanded = false,
  });

  factory BluefishDetailsEmbedData.initial() {
    return BluefishDetailsEmbedData(
      summary: '补充说明',
      bodyDeltaJson: _textToDeltaJson('这里可以填写需要折叠展示的补充内容。'),
    );
  }

  factory BluefishDetailsEmbedData.fromJson(Map<String, dynamic> json) {
    return BluefishDetailsEmbedData(
      summary: json['summary']?.toString() ?? '',
      bodyDeltaJson: _parseBodyDeltaJson(json['bodyDeltaJson'] ?? json['body']),
      initiallyExpanded: json['initiallyExpanded'] as bool? ?? false,
    );
  }

  factory BluefishDetailsEmbedData.fromJsonString(String jsonString) {
    return BluefishDetailsEmbedData.fromJson(
      Map<String, dynamic>.from(jsonDecode(jsonString) as Map),
    );
  }

  bool get hasContent =>
      summary.trim().isNotEmpty || !_isDeltaMeaningfullyEmpty(bodyDeltaJson);

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'summary': summary,
      'bodyDeltaJson': _cloneDeltaJson(bodyDeltaJson),
      'initiallyExpanded': initiallyExpanded,
    };
  }

  String toJsonString() => jsonEncode(toJson());

  BluefishDetailsEmbedData copyWith({
    String? summary,
    List<Map<String, dynamic>>? bodyDeltaJson,
    bool? initiallyExpanded,
  }) {
    return BluefishDetailsEmbedData(
      summary: summary ?? this.summary,
      bodyDeltaJson: bodyDeltaJson ?? this.bodyDeltaJson,
      initiallyExpanded: initiallyExpanded ?? this.initiallyExpanded,
    );
  }
}

List<Map<String, dynamic>> _parseBodyDeltaJson(dynamic value) {
  if (value is List) {
    final parsed = value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
    if (parsed.isNotEmpty) {
      return _cloneDeltaJson(parsed);
    }
  }

  if (value is String) {
    return _textToDeltaJson(value);
  }

  return const <Map<String, dynamic>>[
    <String, dynamic>{'insert': '\n'},
  ];
}

List<Map<String, dynamic>> _textToDeltaJson(String text) {
  final normalized = text.trimRight();
  if (normalized.isEmpty) {
    return const <Map<String, dynamic>>[
      <String, dynamic>{'insert': '\n'},
    ];
  }

  final lines = normalized.split('\n');
  final output = <Map<String, dynamic>>[];
  for (final line in lines) {
    if (line.isNotEmpty) {
      output.add(<String, dynamic>{'insert': line});
    }
    output.add(<String, dynamic>{'insert': '\n'});
  }
  return output;
}

List<Map<String, dynamic>> _cloneDeltaJson(
  List<Map<String, dynamic>> deltaJson,
) {
  final decoded = jsonDecode(jsonEncode(deltaJson)) as List<dynamic>;
  return decoded
      .map((item) => Map<String, dynamic>.from(item as Map))
      .toList(growable: false);
}

bool _isDeltaMeaningfullyEmpty(List<Map<String, dynamic>> deltaJson) {
  for (final operation in deltaJson) {
    final insert = operation['insert'];
    if (insert is String) {
      final normalized = insert.replaceAll('\n', '').trim();
      if (normalized.isNotEmpty) {
        return false;
      }
      continue;
    }

    if (insert is Map && insert.isNotEmpty) {
      return false;
    }
  }

  return true;
}

class BluefishDetailsEmbed extends quill.Embeddable {
  BluefishDetailsEmbed(BluefishDetailsEmbedData data)
    : super(bluefishDetailsEmbedType, data.toJsonString());

  BluefishDetailsEmbedData get embedData =>
      BluefishDetailsEmbedData.fromJsonString(data as String);
}

@immutable
class BluefishImagePlaceholderEmbedData {
  final String attachmentId;
  final String label;
  final String? caption;
  final String? sourceUrl;

  const BluefishImagePlaceholderEmbedData({
    required this.attachmentId,
    required this.label,
    this.caption,
    this.sourceUrl,
  });

  factory BluefishImagePlaceholderEmbedData.fromJson(
    Map<String, dynamic> json,
  ) {
    return BluefishImagePlaceholderEmbedData(
      attachmentId: json['attachmentId']?.toString() ?? '',
      label: json['label']?.toString() ?? '图片',
      caption: json['caption']?.toString(),
      sourceUrl: json['sourceUrl']?.toString(),
    );
  }

  factory BluefishImagePlaceholderEmbedData.fromJsonString(String jsonString) {
    return BluefishImagePlaceholderEmbedData.fromJson(
      Map<String, dynamic>.from(jsonDecode(jsonString) as Map),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'attachmentId': attachmentId,
      'label': label,
      'caption': caption,
      'sourceUrl': sourceUrl,
    };
  }

  String toJsonString() => jsonEncode(toJson());

  BluefishImagePlaceholderEmbedData copyWith({
    String? label,
    String? caption,
    String? sourceUrl,
  }) {
    return BluefishImagePlaceholderEmbedData(
      attachmentId: attachmentId,
      label: label ?? this.label,
      caption: caption ?? this.caption,
      sourceUrl: sourceUrl ?? this.sourceUrl,
    );
  }
}

class BluefishImagePlaceholderEmbed extends quill.Embeddable {
  BluefishImagePlaceholderEmbed(BluefishImagePlaceholderEmbedData data)
    : super(bluefishImagePlaceholderEmbedType, data.toJsonString());

  BluefishImagePlaceholderEmbedData get embedData =>
      BluefishImagePlaceholderEmbedData.fromJsonString(data as String);
}

@immutable
class BluefishVideoPlaceholderEmbedData {
  final String attachmentId;
  final String label;
  final String? sourceUrl;
  final String? posterUrl;

  const BluefishVideoPlaceholderEmbedData({
    required this.attachmentId,
    required this.label,
    this.sourceUrl,
    this.posterUrl,
  });

  factory BluefishVideoPlaceholderEmbedData.fromJson(
    Map<String, dynamic> json,
  ) {
    return BluefishVideoPlaceholderEmbedData(
      attachmentId: json['attachmentId']?.toString() ?? '',
      label: json['label']?.toString() ?? '视频',
      sourceUrl: json['sourceUrl']?.toString(),
      posterUrl: json['posterUrl']?.toString(),
    );
  }

  factory BluefishVideoPlaceholderEmbedData.fromJsonString(String jsonString) {
    return BluefishVideoPlaceholderEmbedData.fromJson(
      Map<String, dynamic>.from(jsonDecode(jsonString) as Map),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'attachmentId': attachmentId,
      'label': label,
      'sourceUrl': sourceUrl,
      'posterUrl': posterUrl,
    };
  }

  String toJsonString() => jsonEncode(toJson());

  BluefishVideoPlaceholderEmbedData copyWith({
    String? label,
    Object? sourceUrl = _embedFieldUnset,
    Object? posterUrl = _embedFieldUnset,
  }) {
    return BluefishVideoPlaceholderEmbedData(
      attachmentId: attachmentId,
      label: label ?? this.label,
      sourceUrl: identical(sourceUrl, _embedFieldUnset)
          ? this.sourceUrl
          : sourceUrl as String?,
      posterUrl: identical(posterUrl, _embedFieldUnset)
          ? this.posterUrl
          : posterUrl as String?,
    );
  }
}

class BluefishVideoPlaceholderEmbed extends quill.Embeddable {
  BluefishVideoPlaceholderEmbed(BluefishVideoPlaceholderEmbedData data)
    : super(bluefishVideoPlaceholderEmbedType, data.toJsonString());

  BluefishVideoPlaceholderEmbedData get embedData =>
      BluefishVideoPlaceholderEmbedData.fromJsonString(data as String);
}

class BluefishDividerEmbed extends quill.Embeddable {
  const BluefishDividerEmbed() : super(bluefishDividerEmbedType, 'hr');
}
