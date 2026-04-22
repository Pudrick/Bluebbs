import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'quill_embed_models.dart';

const Set<String> _composerHtmlVoidTags = <String>{
  'area',
  'base',
  'br',
  'col',
  'embed',
  'hr',
  'img',
  'input',
  'link',
  'meta',
  'param',
  'source',
  'track',
  'wbr',
};

@immutable
class ComposerNormalizedRichTextDocument {
  final List<ComposerNormalizedRichTextNode> nodes;

  ComposerNormalizedRichTextDocument({
    required List<ComposerNormalizedRichTextNode> nodes,
  }) : nodes = List<ComposerNormalizedRichTextNode>.unmodifiable(nodes);

  factory ComposerNormalizedRichTextDocument.empty() {
    return ComposerNormalizedRichTextDocument(
      nodes: const <ComposerNormalizedRichTextNode>[],
    );
  }

  bool get isEmpty => nodes.isEmpty;

  Iterable<ComposerNormalizedRichTextElementNode> get elementsDepthFirst sync* {
    for (final node in nodes) {
      yield* node.elementsDepthFirst;
    }
  }

  String toHtml() {
    return nodes.map((node) => node.toHtml()).join();
  }
}

sealed class ComposerNormalizedRichTextNode {
  const ComposerNormalizedRichTextNode();

  Iterable<ComposerNormalizedRichTextElementNode> get elementsDepthFirst;

  String toHtml();
}

@immutable
class ComposerNormalizedRichTextCommentNode
    extends ComposerNormalizedRichTextNode {
  final String comment;

  const ComposerNormalizedRichTextCommentNode(this.comment);

  @override
  Iterable<ComposerNormalizedRichTextElementNode> get elementsDepthFirst =>
      const <ComposerNormalizedRichTextElementNode>[];

  @override
  String toHtml() {
    final sanitized = comment.replaceAll('--', '- -');
    return '<!-- $sanitized -->';
  }
}

@immutable
class ComposerNormalizedRichTextTextNode
    extends ComposerNormalizedRichTextNode {
  final String text;

  const ComposerNormalizedRichTextTextNode(this.text);

  @override
  Iterable<ComposerNormalizedRichTextElementNode> get elementsDepthFirst =>
      const <ComposerNormalizedRichTextElementNode>[];

  @override
  String toHtml() {
    return _escapeHtmlText(text);
  }
}

@immutable
class ComposerNormalizedVoteNode extends ComposerNormalizedRichTextNode {
  final int voteId;
  final String title;
  final int limit;
  final String type;
  final List<String> choices;

  ComposerNormalizedVoteNode({
    required this.voteId,
    required this.title,
    required this.limit,
    required String type,
    required List<String> choices,
  }) : type = type.trim().isEmpty ? 'radio' : type.trim(),
       choices = List<String>.unmodifiable(
         choices.map((choice) => choice.trim()).toList(growable: false),
       );

  String get dataHupuDataJson => jsonEncode(<String, Object?>{
    'choices': choices,
    'limit': limit,
    'title': title,
    'type': type,
  });

  @override
  Iterable<ComposerNormalizedRichTextElementNode> get elementsDepthFirst =>
      const <ComposerNormalizedRichTextElementNode>[];

  @override
  String toHtml() {
    final escapedVoteId = _escapeHtmlAttributeValue('$voteId');
    final escapedData = _escapeHtmlAttributeValue(dataHupuDataJson);
    return '<div data-hupu-node="vote" data-vote-id="$escapedVoteId" data-hupu-data="$escapedData"></div>';
  }
}

@immutable
class ComposerNormalizedDiceNode extends ComposerNormalizedRichTextNode {
  final BluefishDiceEmbedData data;

  ComposerNormalizedDiceNode({required BluefishDiceEmbedData data})
    : data = data.copyWith();

  @override
  Iterable<ComposerNormalizedRichTextElementNode> get elementsDepthFirst =>
      const <ComposerNormalizedRichTextElementNode>[];

  @override
  String toHtml() {
    return data.toProtocolString();
  }
}

@immutable
class ComposerNormalizedRichTextElementNode
    extends ComposerNormalizedRichTextNode {
  final String tagName;
  final Map<String, String> attributes;
  final List<ComposerNormalizedRichTextNode> children;

  ComposerNormalizedRichTextElementNode({
    required this.tagName,
    Map<String, String> attributes = const <String, String>{},
    List<ComposerNormalizedRichTextNode> children =
        const <ComposerNormalizedRichTextNode>[],
  }) : attributes = Map<String, String>.unmodifiable(attributes),
       children = List<ComposerNormalizedRichTextNode>.unmodifiable(children);

  bool get isVoidElement => _composerHtmlVoidTags.contains(tagName);

  @override
  Iterable<ComposerNormalizedRichTextElementNode> get elementsDepthFirst sync* {
    yield this;
    for (final child in children) {
      yield* child.elementsDepthFirst;
    }
  }

  @override
  String toHtml() {
    final attributeHtml = attributes.entries
        .map(
          (entry) =>
              ' ${entry.key}="${_escapeHtmlAttributeValue(entry.value)}"',
        )
        .join();

    if (isVoidElement) {
      return '<$tagName$attributeHtml>';
    }

    final childHtml = children.map((child) => child.toHtml()).join();
    return '<$tagName$attributeHtml>$childHtml</$tagName>';
  }
}

String _escapeHtmlText(String input) {
  return input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}

String _escapeHtmlAttributeValue(String input) {
  return _escapeHtmlText(
    input,
  ).replaceAll('"', '&quot;').replaceAll("'", '&#39;');
}
