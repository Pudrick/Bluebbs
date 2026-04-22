import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;

const String bluefishDetailsEmbedType = 'bluefish-details';
const String bluefishDiceEmbedType = 'bluefish-dice';
const String bluefishCardLinkEmbedType = 'bluefish-card-link';
const String bluefishImagePlaceholderEmbedType = 'bluefish-image-placeholder';
const String bluefishVideoPlaceholderEmbedType = 'bluefish-video-placeholder';
const String bluefishVoteEmbedType = 'bluefish-vote-placeholder';
const String bluefishUnsupportedPlaceholderEmbedType =
    'bluefish-unsupported-placeholder';
const String bluefishDividerEmbedType = 'divider';
const String bluefishDiceProtocolTagName = 'dice';
const int bluefishDiceProtocolVersion = 1;
const int bluefishDiceMinCount = 1;
const int bluefishDiceMaxCount = 20;
const int bluefishDiceMinFaces = 2;
const int bluefishDiceMaxFaces = 1000;
const Set<String> bluefishBlockEmbedTypes = <String>{
  bluefishDetailsEmbedType,
  bluefishDiceEmbedType,
  bluefishCardLinkEmbedType,
  bluefishImagePlaceholderEmbedType,
  bluefishVideoPlaceholderEmbedType,
  bluefishVoteEmbedType,
  bluefishUnsupportedPlaceholderEmbedType,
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
class BluefishDiceEmbedData {
  final int version;
  final int count;
  final int faces;
  final List<int>? results;
  final int? sum;

  BluefishDiceEmbedData._({
    required this.version,
    required this.count,
    required this.faces,
    required List<int>? results,
    required this.sum,
  }) : results = results == null ? null : List<int>.unmodifiable(results);

  factory BluefishDiceEmbedData({
    int version = bluefishDiceProtocolVersion,
    int count = 1,
    int faces = 6,
    List<int>? results,
    int? sum,
  }) {
    return BluefishDiceEmbedData._(
      version: version <= 0 ? bluefishDiceProtocolVersion : version,
      count: count.clamp(bluefishDiceMinCount, bluefishDiceMaxCount),
      faces: faces.clamp(bluefishDiceMinFaces, bluefishDiceMaxFaces),
      results: results == null
          ? null
          : List<int>.unmodifiable(
              results.map((value) => value.toInt()).toList(growable: false),
            ),
      sum: sum,
    );
  }

  factory BluefishDiceEmbedData.initial() {
    return BluefishDiceEmbedData();
  }

  factory BluefishDiceEmbedData.fromJson(Map<String, dynamic> json) {
    return BluefishDiceEmbedData(
      version: _parseIntValue(json['version']) ?? bluefishDiceProtocolVersion,
      count: _parseIntValue(json['count']) ?? 1,
      faces: _parseIntValue(json['faces']) ?? 6,
      results: _parseDiceResultsValue(json['results']),
      sum: _parseIntValue(json['sum']),
    );
  }

  factory BluefishDiceEmbedData.fromJsonString(String jsonString) {
    return BluefishDiceEmbedData.fromJson(
      Map<String, dynamic>.from(jsonDecode(jsonString) as Map),
    );
  }

  factory BluefishDiceEmbedData.fromProtocolAttributes(
    Map<String, String> attributes,
  ) {
    final count = _parseIntValue(attributes['count']);
    final faces = _parseIntValue(attributes['faces']);
    if (count == null || faces == null) {
      throw const FormatException('Dice protocol attributes are incomplete.');
    }

    final rawResults = attributes['results']?.trim();
    final parsedResults = _parseDiceResultsValue(attributes['results']);
    if (rawResults != null && rawResults.isNotEmpty && parsedResults == null) {
      throw const FormatException('Dice protocol results are malformed.');
    }

    final rawSum = attributes['sum']?.trim();
    final parsedSum = _parseIntValue(attributes['sum']);
    if (rawSum != null && rawSum.isNotEmpty && parsedSum == null) {
      throw const FormatException('Dice protocol sum is malformed.');
    }

    return BluefishDiceEmbedData(
      version:
          _parseIntValue(attributes['version']) ?? bluefishDiceProtocolVersion,
      count: count,
      faces: faces,
      results: parsedResults,
      sum: parsedSum,
    );
  }

  static BluefishDiceEmbedData? tryFromProtocolAttributes(
    Map<String, String> attributes,
  ) {
    try {
      return BluefishDiceEmbedData.fromProtocolAttributes(attributes);
    } catch (_) {
      return null;
    }
  }

  String get notation => '${count}d$faces';

  bool get hasRolledResults {
    final currentResults = results;
    if (currentResults == null ||
        currentResults.length != count ||
        sum == null) {
      return false;
    }

    final computedSum = currentResults.fold<int>(0, (total, value) {
      return total + value;
    });
    if (computedSum != sum) {
      return false;
    }

    return currentResults.every((value) => value >= 1 && value <= faces);
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'version': version,
      'count': count,
      'faces': faces,
      if (results != null) 'results': results,
      if (sum != null) 'sum': sum,
    };
  }

  String toJsonString() => jsonEncode(toJson());

  BluefishDiceEmbedData copyWith({
    int? version,
    int? count,
    int? faces,
    Object? results = _embedFieldUnset,
    Object? sum = _embedFieldUnset,
  }) {
    return BluefishDiceEmbedData(
      version: version ?? this.version,
      count: count ?? this.count,
      faces: faces ?? this.faces,
      results: identical(results, _embedFieldUnset)
          ? this.results
          : results as List<int>?,
      sum: identical(sum, _embedFieldUnset) ? this.sum : sum as int?,
    );
  }

  Map<String, String> toProtocolAttributes() {
    return <String, String>{
      'version': '$version',
      'count': '$count',
      'faces': '$faces',
      if (results != null && results!.isNotEmpty) 'results': results!.join(','),
      if (sum != null) 'sum': '$sum',
    };
  }

  String toProtocolString() {
    final attributeHtml = toProtocolAttributes().entries
        .map((entry) => ' ${entry.key}="${entry.value}"')
        .join();
    return '<$bluefishDiceProtocolTagName$attributeHtml></$bluefishDiceProtocolTagName>';
  }
}

class BluefishDiceEmbed extends quill.Embeddable {
  BluefishDiceEmbed(BluefishDiceEmbedData data)
    : super(bluefishDiceEmbedType, data.toJsonString());

  BluefishDiceEmbedData get embedData =>
      BluefishDiceEmbedData.fromJsonString(data as String);
}

@immutable
class BluefishCardLinkEmbedData {
  final String title;
  final String href;
  final String target;

  const BluefishCardLinkEmbedData({
    required this.title,
    required this.href,
    this.target = '_blank',
  });

  factory BluefishCardLinkEmbedData.fromJson(Map<String, dynamic> json) {
    return BluefishCardLinkEmbedData(
      title: json['title']?.toString() ?? '',
      href: json['href']?.toString() ?? '',
      target: json['target']?.toString() ?? '_blank',
    );
  }

  factory BluefishCardLinkEmbedData.fromJsonString(String jsonString) {
    return BluefishCardLinkEmbedData.fromJson(
      Map<String, dynamic>.from(jsonDecode(jsonString) as Map),
    );
  }

  String get normalizedTitle {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isNotEmpty) {
      return trimmedTitle;
    }
    return href.trim();
  }

  String get normalizedHref => href.trim();

  String get normalizedTarget {
    final trimmedTarget = target.trim();
    return trimmedTarget.isEmpty ? '_blank' : trimmedTarget;
  }

  bool get hasContent => normalizedHref.isNotEmpty;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{'title': title, 'href': href, 'target': target};
  }

  String toJsonString() => jsonEncode(toJson());

  BluefishCardLinkEmbedData copyWith({
    String? title,
    String? href,
    String? target,
  }) {
    return BluefishCardLinkEmbedData(
      title: title ?? this.title,
      href: href ?? this.href,
      target: target ?? this.target,
    );
  }
}

class BluefishCardLinkEmbed extends quill.Embeddable {
  BluefishCardLinkEmbed(BluefishCardLinkEmbedData data)
    : super(bluefishCardLinkEmbedType, data.toJsonString());

  BluefishCardLinkEmbedData get embedData =>
      BluefishCardLinkEmbedData.fromJsonString(data as String);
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

@immutable
class BluefishUnsupportedPlaceholderEmbedData {
  final String originalType;
  final String title;
  final String message;
  final String? fallbackHtml;
  final String? rawPayloadJson;

  const BluefishUnsupportedPlaceholderEmbedData({
    required this.originalType,
    this.title = '暂不支持的内容块',
    this.message = '当前版本暂不支持直接编辑该内容，原始内容已保留。',
    this.fallbackHtml,
    this.rawPayloadJson,
  });

  factory BluefishUnsupportedPlaceholderEmbedData.fromJson(
    Map<String, dynamic> json,
  ) {
    return BluefishUnsupportedPlaceholderEmbedData(
      originalType: json['originalType']?.toString() ?? '',
      title: json['title']?.toString() ?? '暂不支持的内容块',
      message: json['message']?.toString() ?? '当前版本暂不支持直接编辑该内容，原始内容已保留。',
      fallbackHtml: json['fallbackHtml']?.toString(),
      rawPayloadJson: json['rawPayloadJson']?.toString(),
    );
  }

  factory BluefishUnsupportedPlaceholderEmbedData.fromJsonString(
    String jsonString,
  ) {
    return BluefishUnsupportedPlaceholderEmbedData.fromJson(
      Map<String, dynamic>.from(jsonDecode(jsonString) as Map),
    );
  }

  factory BluefishUnsupportedPlaceholderEmbedData.fromUnknownEmbed(
    String originalType,
    Object? rawData, {
    String title = '暂不支持的内容块',
    String message = '当前版本暂不支持直接编辑该内容，原始内容已保留。',
  }) {
    return BluefishUnsupportedPlaceholderEmbedData(
      originalType: originalType,
      title: title,
      message: message,
      rawPayloadJson: _encodeEmbedSnapshot(rawData),
    );
  }

  String get normalizedOriginalType {
    final normalized = originalType.trim();
    return normalized.isEmpty ? 'unknown' : normalized;
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'originalType': originalType,
      'title': title,
      'message': message,
      'fallbackHtml': fallbackHtml,
      'rawPayloadJson': rawPayloadJson,
    };
  }

  String toJsonString() => jsonEncode(toJson());

  BluefishUnsupportedPlaceholderEmbedData copyWith({
    String? originalType,
    String? title,
    String? message,
    Object? fallbackHtml = _embedFieldUnset,
    Object? rawPayloadJson = _embedFieldUnset,
  }) {
    return BluefishUnsupportedPlaceholderEmbedData(
      originalType: originalType ?? this.originalType,
      title: title ?? this.title,
      message: message ?? this.message,
      fallbackHtml: identical(fallbackHtml, _embedFieldUnset)
          ? this.fallbackHtml
          : fallbackHtml as String?,
      rawPayloadJson: identical(rawPayloadJson, _embedFieldUnset)
          ? this.rawPayloadJson
          : rawPayloadJson as String?,
    );
  }
}

class BluefishUnsupportedPlaceholderEmbed extends quill.Embeddable {
  BluefishUnsupportedPlaceholderEmbed(
    BluefishUnsupportedPlaceholderEmbedData data,
  ) : super(bluefishUnsupportedPlaceholderEmbedType, data.toJsonString());

  BluefishUnsupportedPlaceholderEmbedData get embedData =>
      BluefishUnsupportedPlaceholderEmbedData.fromJsonString(data as String);
}

enum BluefishVoteType { normal, image }

BluefishVoteType _parseBluefishVoteType(String? rawValue) {
  switch (rawValue?.trim()) {
    case 'image':
      return BluefishVoteType.image;
    case 'normal':
    default:
      return BluefishVoteType.normal;
  }
}

@immutable
class BluefishVoteOptionEmbedData {
  final String text;
  final String? imageUrl;
  final String? imageLabel;

  const BluefishVoteOptionEmbedData({
    this.text = '',
    this.imageUrl,
    this.imageLabel,
  });

  factory BluefishVoteOptionEmbedData.fromJson(Map<String, dynamic> json) {
    return BluefishVoteOptionEmbedData(
      text: json['text']?.toString() ?? '',
      imageUrl: json['imageUrl']?.toString(),
      imageLabel: json['imageLabel']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'text': text,
      'imageUrl': imageUrl,
      'imageLabel': imageLabel,
    };
  }

  bool get hasText => text.trim().isNotEmpty;
  bool get hasImage => imageUrl?.trim().isNotEmpty == true;

  BluefishVoteOptionEmbedData copyWith({
    String? text,
    Object? imageUrl = _embedFieldUnset,
    Object? imageLabel = _embedFieldUnset,
  }) {
    return BluefishVoteOptionEmbedData(
      text: text ?? this.text,
      imageUrl: identical(imageUrl, _embedFieldUnset)
          ? this.imageUrl
          : imageUrl as String?,
      imageLabel: identical(imageLabel, _embedFieldUnset)
          ? this.imageLabel
          : imageLabel as String?,
    );
  }
}

@immutable
class BluefishVoteEmbedData {
  final BluefishVoteType type;
  final String title;
  final int userOptionLimit;
  final int? deadlineDays;
  final List<BluefishVoteOptionEmbedData> options;

  const BluefishVoteEmbedData({
    required this.type,
    required this.title,
    required this.userOptionLimit,
    required this.options,
    this.deadlineDays,
  });

  factory BluefishVoteEmbedData.normal() {
    return const BluefishVoteEmbedData(
      type: BluefishVoteType.normal,
      title: '',
      userOptionLimit: 1,
      options: <BluefishVoteOptionEmbedData>[
        BluefishVoteOptionEmbedData(),
        BluefishVoteOptionEmbedData(),
      ],
    );
  }

  factory BluefishVoteEmbedData.image() {
    return const BluefishVoteEmbedData(
      type: BluefishVoteType.image,
      title: '',
      userOptionLimit: 1,
      options: <BluefishVoteOptionEmbedData>[
        BluefishVoteOptionEmbedData(),
        BluefishVoteOptionEmbedData(),
      ],
    );
  }

  factory BluefishVoteEmbedData.fromJson(Map<String, dynamic> json) {
    final rawOptions = json['options'];
    final options = rawOptions is List
        ? rawOptions
              .whereType<Map>()
              .map(
                (item) => BluefishVoteOptionEmbedData.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList(growable: false)
        : const <BluefishVoteOptionEmbedData>[];

    return BluefishVoteEmbedData(
      type: _parseBluefishVoteType(json['type']?.toString()),
      title: json['title']?.toString() ?? '',
      userOptionLimit: json['userOptionLimit'] as int? ?? 1,
      deadlineDays: json['deadlineDays'] as int?,
      options: options.isEmpty
          ? const <BluefishVoteOptionEmbedData>[
              BluefishVoteOptionEmbedData(),
              BluefishVoteOptionEmbedData(),
            ]
          : options,
    );
  }

  factory BluefishVoteEmbedData.fromJsonString(String jsonString) {
    return BluefishVoteEmbedData.fromJson(
      Map<String, dynamic>.from(jsonDecode(jsonString) as Map),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'type': type.name,
      'title': title,
      'userOptionLimit': userOptionLimit,
      'deadlineDays': deadlineDays,
      'options': options
          .map((option) => option.toJson())
          .toList(growable: false),
    };
  }

  String toJsonString() => jsonEncode(toJson());

  bool get requiresImages => type == BluefishVoteType.image;

  int get maxSelectableOptions {
    if (type == BluefishVoteType.image) {
      return 1;
    }
    if (options.length <= 2) {
      return 1;
    }
    return options.length - 1;
  }

  int get normalizedUserOptionLimit {
    if (options.isEmpty) {
      return 1;
    }
    return userOptionLimit.clamp(1, maxSelectableOptions);
  }

  bool get isReadyForInsert {
    if (title.trim().isEmpty) {
      return false;
    }
    if (options.length < 2) {
      return false;
    }
    if (userOptionLimit < 1 || userOptionLimit > maxSelectableOptions) {
      return false;
    }
    if (deadlineDays != null && (deadlineDays! < 1 || deadlineDays! > 7)) {
      return false;
    }
    return options.every(
      (option) => option.hasText && (!requiresImages || option.hasImage),
    );
  }

  String get typeLabel => switch (type) {
    BluefishVoteType.normal => '普通投票',
    BluefishVoteType.image => '图片投票',
  };

  BluefishVoteEmbedData copyWith({
    BluefishVoteType? type,
    String? title,
    int? userOptionLimit,
    List<BluefishVoteOptionEmbedData>? options,
    int? deadlineDays,
    bool clearDeadlineDays = false,
  }) {
    final nextOptions = options ?? this.options;
    final nextMaxSelectableOptions = switch (type ?? this.type) {
      BluefishVoteType.image => 1,
      BluefishVoteType.normal =>
        nextOptions.length <= 2 ? 1 : nextOptions.length - 1,
    };
    final nextUserOptionLimit = (userOptionLimit ?? this.userOptionLimit).clamp(
      1,
      nextMaxSelectableOptions,
    );

    return BluefishVoteEmbedData(
      type: type ?? this.type,
      title: title ?? this.title,
      userOptionLimit: nextUserOptionLimit,
      options: nextOptions,
      deadlineDays: clearDeadlineDays
          ? null
          : deadlineDays ?? this.deadlineDays,
    );
  }

  BluefishVoteEmbedData copyOption(
    int index,
    BluefishVoteOptionEmbedData option,
  ) {
    if (index < 0 || index >= options.length) {
      return this;
    }

    final nextOptions = List<BluefishVoteOptionEmbedData>.from(
      options,
      growable: false,
    );
    nextOptions[index] = option;
    return copyWith(options: nextOptions);
  }

  BluefishVoteEmbedData removeOption(int index) {
    if (index < 0 || index >= options.length || options.length <= 2) {
      return this;
    }

    final nextOptions = List<BluefishVoteOptionEmbedData>.from(options)
      ..removeAt(index);
    return copyWith(
      options: List<BluefishVoteOptionEmbedData>.unmodifiable(nextOptions),
    );
  }
}

class BluefishVotePlaceholderEmbed extends quill.Embeddable {
  BluefishVotePlaceholderEmbed(BluefishVoteEmbedData data)
    : super(bluefishVoteEmbedType, data.toJsonString());

  BluefishVoteEmbedData get embedData =>
      BluefishVoteEmbedData.fromJsonString(data as String);
}

class BluefishDividerEmbed extends quill.Embeddable {
  const BluefishDividerEmbed() : super(bluefishDividerEmbedType, 'hr');
}

int? _parseIntValue(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  return int.tryParse(value?.toString().trim() ?? '');
}

List<int>? _parseDiceResultsValue(Object? value) {
  if (value is List) {
    final results = value
        .map(_parseIntValue)
        .whereType<int>()
        .toList(growable: false);
    return results.isEmpty ? null : results;
  }

  final rawText = value?.toString().trim();
  if (rawText == null || rawText.isEmpty) {
    return null;
  }

  final results = rawText
      .split(',')
      .map((segment) => int.tryParse(segment.trim()))
      .whereType<int>()
      .toList(growable: false);
  return results.isEmpty ? null : results;
}

String? _encodeEmbedSnapshot(Object? value) {
  if (value == null) {
    return null;
  }
  if (value is String) {
    return value.trim().isEmpty ? null : value;
  }
  try {
    return jsonEncode(value);
  } catch (_) {
    final fallback = value.toString();
    return fallback.trim().isEmpty ? null : fallback;
  }
}
