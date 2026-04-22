import 'dart:convert';

import 'package:bluefish/models/composer/composer_attachment.dart';
import 'package:bluefish/models/composer/quill_embed_models.dart';
import 'package:bluefish/models/composer/rich_text_composer_content.dart';
import 'package:bluefish/models/composer/thread_draft.dart';
import 'package:bluefish/models/composer/thread_edit_restore_result.dart';
import 'package:bluefish/models/model_parsing.dart';
import 'package:flutter_quill_delta_from_html/flutter_quill_delta_from_html.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

class ThreadEditRestoreException implements Exception {
  final String message;

  const ThreadEditRestoreException(this.message);

  @override
  String toString() => message;
}

class ThreadEditRestoreService {
  static const String _embedTokenPrefix = '[[bluefish-edit-embed:';
  static const String _embedTokenSuffix = ']]';
  static const String _dividerSentinelImageSource =
      'https://bluefish.invalid/__divider__';

  const ThreadEditRestoreService();

  ThreadEditRestoreResult restore(ThreadEditPostData postData) {
    final preferredHtml = postData.htmlV3.trim().isNotEmpty
        ? postData.htmlV3
        : postData.content;
    if (preferredHtml.trim().isEmpty && postData.jsonV3.isEmpty) {
      throw const ThreadEditRestoreException('编辑页缺少正文内容，暂时无法恢复。');
    }

    final voteData = _extractVoteData(postData);
    final transformed = _restorePrimaryBodyToDelta(
      postData,
      fallbackHtml: preferredHtml,
    );
    final deltaJson = _patchVoteEmbedData(
      _ensureTrailingNewline(transformed.deltaJson),
      voteData?.embedData,
    );

    return ThreadEditRestoreResult(
      tid: postData.tid,
      topicId: postData.topicId,
      title: postData.title,
      composerContent: RichTextComposerContent(
        deltaJson: deltaJson,
        attachments: transformed.attachments,
      ),
      createdVoteId: voteData?.voteId,
      publishOptions: ThreadPublishOptions.fromServerState(
        zoneId: postData.zoneId,
        visibleRange: postData.visibleRange,
        tagIdList: _normalizeTagIdList(postData.tagList),
      ),
    );
  }

  _DeltaTransformResult _restorePrimaryBodyToDelta(
    ThreadEditPostData postData, {
    required String fallbackHtml,
  }) {
    if (fallbackHtml.trim().isNotEmpty) {
      final restoredFromHtml = _restoreHtmlToDelta(
        fallbackHtml,
        context: _RestoreProcessingContext(),
      );
      if (restoredFromHtml.deltaJson.isNotEmpty) {
        return restoredFromHtml;
      }
    }

    final restoredFromJsonV3 = _restoreJsonV3ToDelta(
      postData.jsonV3,
      context: _RestoreProcessingContext(),
    );
    if (restoredFromJsonV3 != null) {
      return restoredFromJsonV3;
    }
    if (fallbackHtml.trim().isEmpty) {
      throw const ThreadEditRestoreException('编辑页缺少可恢复的正文结构，暂时无法恢复。');
    }
    return _restoreHtmlToDelta(
      fallbackHtml,
      context: _RestoreProcessingContext(),
    );
  }

  _DeltaTransformResult? _restoreJsonV3ToDelta(
    Map<String, dynamic> jsonV3, {
    required _RestoreProcessingContext context,
  }) {
    if (jsonV3.isEmpty) {
      return null;
    }
    if (jsonV3['type']?.toString().trim() != 'doc') {
      return null;
    }

    final content = jsonV3['content'];
    if (content is! List || content.isEmpty) {
      return null;
    }

    return _restoreJsonV3BlockNodes(content, context: context);
  }

  _DeltaTransformResult? _restoreJsonV3BlockNodes(
    List<dynamic> nodes, {
    required _RestoreProcessingContext context,
  }) {
    final output = <Map<String, dynamic>>[];
    final attachments = <ComposerAttachment>[];

    for (final rawNode in nodes) {
      if (rawNode is! Map) {
        return null;
      }

      final transformed = _restoreJsonV3BlockNode(
        Map<String, dynamic>.from(rawNode),
        context: context,
      );
      if (transformed == null) {
        return null;
      }

      output.addAll(transformed.deltaJson);
      attachments.addAll(transformed.attachments);
    }

    return _DeltaTransformResult(
      deltaJson: _ensureBlockEmbedsStandalone(output),
      attachments: attachments,
    );
  }

  _DeltaTransformResult? _restoreJsonV3BlockNode(
    Map<String, dynamic> node, {
    required _RestoreProcessingContext context,
  }) {
    final type = node['type']?.toString().trim() ?? '';
    switch (type) {
      case 'paragraph':
        return _restoreJsonV3ParagraphNode(node);
      case 'heading':
        return _restoreJsonV3HeadingNode(node);
      case 'image':
        return _restoreJsonV3ImageNode(node, context: context);
      case 'video':
        return _restoreJsonV3VideoNode(node, context: context);
      case 'vote':
        return _restoreJsonV3VoteNode(node, context: context);
      case 'hr':
        return _restoreJsonV3DividerNode(context: context);
      case 'cardLink':
        return _restoreJsonV3CardLinkNode(node, context: context);
      case 'details':
        return _restoreJsonV3DetailsNode(node, context: context);
      case 'ol':
        return _restoreJsonV3ListNode(
          node,
          context: context,
          listType: 'ordered',
          indent: 0,
        );
      case 'ul':
        return _restoreJsonV3ListNode(
          node,
          context: context,
          listType: 'bullet',
          indent: 0,
        );
      case 'link':
        return _restoreJsonV3StandaloneLinkNode(node);
      default:
        return null;
    }
  }

  _DeltaTransformResult? _restoreJsonV3ParagraphNode(
    Map<String, dynamic> node,
  ) {
    final inlineContent = node['content'];
    if (inlineContent != null && inlineContent is! List) {
      return null;
    }

    final inlineOperations = _restoreJsonV3InlineNodes(
      (inlineContent as List?) ?? const <dynamic>[],
    );
    if (inlineOperations == null) {
      return null;
    }

    final lineAttributes = _restoreJsonV3ParagraphLineAttributes(node);
    return _DeltaTransformResult(
      deltaJson: <Map<String, dynamic>>[
        ...inlineOperations,
        <String, dynamic>{
          'insert': '\n',
          if (lineAttributes != null) 'attributes': lineAttributes,
        },
      ],
      attachments: const <ComposerAttachment>[],
    );
  }

  _DeltaTransformResult? _restoreJsonV3HeadingNode(Map<String, dynamic> node) {
    final attrs = _asMap(node['attrs']);
    final level = parseInt(attrs['level']);
    if (level < 1 || level > 6) {
      return null;
    }

    final paragraphResult = _restoreJsonV3ParagraphNode(node);
    if (paragraphResult == null || paragraphResult.deltaJson.isEmpty) {
      return null;
    }

    final output = paragraphResult.deltaJson
        .map(_normalizeOperation)
        .toList(growable: false);
    final trailing = Map<String, dynamic>.from(output.removeLast());
    final existingAttributes = _asMap(trailing['attributes']);
    trailing['attributes'] = <String, dynamic>{
      ...existingAttributes,
      'header': level,
    };

    return _DeltaTransformResult(
      deltaJson: <Map<String, dynamic>>[...output, trailing],
      attachments: paragraphResult.attachments,
    );
  }

  _DeltaTransformResult? _restoreJsonV3ImageNode(
    Map<String, dynamic> node, {
    required _RestoreProcessingContext context,
  }) {
    final attrs = _asMap(node['attrs']);
    return _buildEmbedTransformFromPayload(<String, dynamic>{
      'type': 'image',
      'src': attrs['src'],
    }, context: context);
  }

  _DeltaTransformResult? _restoreJsonV3VideoNode(
    Map<String, dynamic> node, {
    required _RestoreProcessingContext context,
  }) {
    final attrs = _asMap(node['attrs']);
    return _buildEmbedTransformFromPayload(<String, dynamic>{
      'type': 'video',
      'src': attrs['src'],
      'poster': attrs['poster'],
    }, context: context);
  }

  _DeltaTransformResult? _restoreJsonV3VoteNode(
    Map<String, dynamic> node, {
    required _RestoreProcessingContext context,
  }) {
    return _buildEmbedTransformFromPayload(<String, dynamic>{
      'type': 'vote',
      'payload': _asMap(node['attrs']),
    }, context: context);
  }

  _DeltaTransformResult? _restoreJsonV3DividerNode({
    required _RestoreProcessingContext context,
  }) {
    return _buildEmbedTransformFromPayload(<String, dynamic>{
      'type': 'divider',
    }, context: context);
  }

  _DeltaTransformResult? _restoreJsonV3CardLinkNode(
    Map<String, dynamic> node, {
    required _RestoreProcessingContext context,
  }) {
    final attrs = _asMap(node['attrs']);
    return _buildEmbedTransformFromPayload(<String, dynamic>{
      'type': 'cardLink',
      'href': attrs['href'],
      'title': attrs['title'],
      'target': attrs['target'],
    }, context: context);
  }

  _DeltaTransformResult? _restoreJsonV3DetailsNode(
    Map<String, dynamic> node, {
    required _RestoreProcessingContext context,
  }) {
    final attrs = _asMap(node['attrs']);
    final rawContent = node['content'];
    if (rawContent != null && rawContent is! List) {
      return null;
    }

    final bodyResult = rawContent is List && rawContent.isNotEmpty
        ? _restoreJsonV3BlockNodes(rawContent, context: context)
        : const _DeltaTransformResult(
            deltaJson: <Map<String, dynamic>>[
              <String, dynamic>{'insert': '\n'},
            ],
            attachments: <ComposerAttachment>[],
          );
    if (bodyResult == null) {
      return null;
    }

    return _DeltaTransformResult(
      deltaJson: <Map<String, dynamic>>[
        _buildEmbedOperation(
          BluefishDetailsEmbedData(
            summary: parseString(attrs['summary'], fallback: '补充说明'),
            bodyDeltaJson: _ensureTrailingNewline(bodyResult.deltaJson),
            initiallyExpanded: parseBool(attrs['open']),
          ),
        ),
      ],
      attachments: bodyResult.attachments,
    );
  }

  _DeltaTransformResult? _restoreJsonV3ListNode(
    Map<String, dynamic> node, {
    required _RestoreProcessingContext context,
    required String listType,
    required int indent,
  }) {
    final content = node['content'];
    if (content is! List) {
      return null;
    }

    final output = <Map<String, dynamic>>[];
    final attachments = <ComposerAttachment>[];

    for (final rawItem in content) {
      if (rawItem is! Map) {
        return null;
      }
      final item = Map<String, dynamic>.from(rawItem);
      if (item['type']?.toString().trim() != 'li') {
        return null;
      }

      final transformed = _restoreJsonV3ListItemNode(
        item,
        context: context,
        listType: listType,
        indent: indent,
      );
      if (transformed == null) {
        return null;
      }

      output.addAll(transformed.deltaJson);
      attachments.addAll(transformed.attachments);
    }

    return _DeltaTransformResult(deltaJson: output, attachments: attachments);
  }

  _DeltaTransformResult? _restoreJsonV3ListItemNode(
    Map<String, dynamic> node, {
    required _RestoreProcessingContext context,
    required String listType,
    required int indent,
  }) {
    final content = node['content'];
    if (content is! List) {
      return null;
    }

    final output = <Map<String, dynamic>>[];
    final attachments = <ComposerAttachment>[];
    var emittedListLine = false;

    for (final rawChild in content) {
      if (rawChild is! Map) {
        return null;
      }

      final child = Map<String, dynamic>.from(rawChild);
      final type = child['type']?.toString().trim() ?? '';
      switch (type) {
        case 'paragraph':
          final paragraphResult = _restoreJsonV3ParagraphNode(child);
          if (paragraphResult == null) {
            return null;
          }
          output.addAll(
            _applyListAttributesToNewlines(
              paragraphResult.deltaJson,
              listType: listType,
              indent: indent,
            ),
          );
          attachments.addAll(paragraphResult.attachments);
          emittedListLine = true;
          continue;
        case 'ol':
          final nested = _restoreJsonV3ListNode(
            child,
            context: context,
            listType: 'ordered',
            indent: indent + 1,
          );
          if (nested == null) {
            return null;
          }
          output.addAll(nested.deltaJson);
          attachments.addAll(nested.attachments);
          continue;
        case 'ul':
          final nested = _restoreJsonV3ListNode(
            child,
            context: context,
            listType: 'bullet',
            indent: indent + 1,
          );
          if (nested == null) {
            return null;
          }
          output.addAll(nested.deltaJson);
          attachments.addAll(nested.attachments);
          continue;
        default:
          return null;
      }
    }

    if (!emittedListLine) {
      output.add(<String, dynamic>{
        'insert': '\n',
        'attributes': <String, dynamic>{
          'list': listType,
          if (indent > 0) 'indent': indent,
        },
      });
    }

    return _DeltaTransformResult(deltaJson: output, attachments: attachments);
  }

  _DeltaTransformResult? _restoreJsonV3StandaloneLinkNode(
    Map<String, dynamic> node,
  ) {
    final inlineOperations = _restoreJsonV3InlineNodes(<dynamic>[node]);
    if (inlineOperations == null) {
      return null;
    }

    return _DeltaTransformResult(
      deltaJson: <Map<String, dynamic>>[
        ...inlineOperations,
        const <String, dynamic>{'insert': '\n'},
      ],
      attachments: const <ComposerAttachment>[],
    );
  }

  List<Map<String, dynamic>>? _restoreJsonV3InlineNodes(List<dynamic> nodes) {
    final output = <Map<String, dynamic>>[];
    for (final rawNode in nodes) {
      if (rawNode is! Map) {
        return null;
      }

      final node = Map<String, dynamic>.from(rawNode);
      final type = node['type']?.toString().trim() ?? '';
      switch (type) {
        case 'text':
          final text = node['text']?.toString() ?? '';
          if (text.isEmpty) {
            continue;
          }
          final rawMarks = node['marks'];
          final attributes = _restoreJsonV3InlineAttributes(rawMarks);
          final hasInvalidMarks = rawMarks != null && rawMarks is! List;
          final hasUnsupportedMarks =
              rawMarks is List && rawMarks.isNotEmpty && attributes == null;
          if (hasInvalidMarks || hasUnsupportedMarks) {
            return null;
          }
          output.add(<String, dynamic>{
            'insert': text,
            if (attributes != null && attributes.isNotEmpty)
              'attributes': attributes,
          });
          continue;
        case 'hardBreak':
          output.add(const <String, dynamic>{'insert': '\n'});
          continue;
        case 'link':
          final attrs = _asMap(node['attrs']);
          final href = _normalizeOptionalString(attrs['href']);
          final title = parseString(
            attrs['title'],
            fallback: href ?? '',
          ).trim();
          if (href == null || href.isEmpty || title.isEmpty) {
            return null;
          }
          output.add(<String, dynamic>{
            'insert': title,
            'attributes': <String, dynamic>{'link': href},
          });
          continue;
        default:
          return null;
      }
    }
    return output;
  }

  Map<String, dynamic>? _restoreJsonV3InlineAttributes(Object? rawMarks) {
    if (rawMarks == null) {
      return null;
    }
    if (rawMarks is! List) {
      return null;
    }

    final attributes = <String, dynamic>{};
    for (final rawMark in rawMarks) {
      if (rawMark is! Map) {
        return null;
      }

      final mark = Map<String, dynamic>.from(rawMark);
      final type = mark['type']?.toString().trim() ?? '';
      switch (type) {
        case 'bold':
          attributes['bold'] = true;
          continue;
        case 'italic':
          attributes['italic'] = true;
          continue;
        case 'underline':
          attributes['underline'] = true;
          continue;
        case 'strike':
          attributes['strike'] = true;
          continue;
        case 'textStyle':
          final styleAttrs = _asMap(mark['attrs']);
          final color = _normalizeOptionalString(styleAttrs['fontColor']);
          final background = _normalizeOptionalString(
            styleAttrs['backgroundColor'],
          );
          if (color != null) {
            attributes['color'] = color;
          }
          if (background != null) {
            attributes['background'] = background;
          }
          continue;
        default:
          return null;
      }
    }

    return attributes.isEmpty ? null : attributes;
  }

  Map<String, dynamic>? _restoreJsonV3ParagraphLineAttributes(
    Map<String, dynamic> node,
  ) {
    final attrs = _asMap(node['attrs']);
    final textAlign = _normalizeOptionalString(attrs['textAlign']);
    if (textAlign == null) {
      return null;
    }
    return <String, dynamic>{'align': textAlign};
  }

  List<Map<String, dynamic>> _applyListAttributesToNewlines(
    List<Map<String, dynamic>> deltaJson, {
    required String listType,
    required int indent,
  }) {
    return deltaJson
        .map((operation) {
          final normalized = _normalizeOperation(operation);
          final insert = normalized['insert'];
          if (insert is! String || !insert.contains('\n')) {
            return normalized;
          }

          final attributes = _asMap(normalized['attributes']);
          normalized['attributes'] = <String, dynamic>{
            ...attributes,
            'list': listType,
            if (indent > 0) 'indent': indent,
          };
          return normalized;
        })
        .toList(growable: false);
  }

  _DeltaTransformResult? _buildEmbedTransformFromPayload(
    Map<String, dynamic> payload, {
    required _RestoreProcessingContext context,
  }) {
    final transform = _buildEmbedOperationFromPayload(
      payload,
      context: context,
    );
    if (transform == null) {
      return null;
    }
    return _DeltaTransformResult(
      deltaJson: <Map<String, dynamic>>[transform.operation],
      attachments: transform.attachments,
    );
  }

  List<Map<String, dynamic>> _buildRawDeltaJson(String html) {
    final preprocessedHtml = _preprocessHtml(html);
    final converter = HtmlToDelta(
      isBlockValidator: _isBlockLikeForHtmlToDelta,
      shouldInsertANewLine: _shouldInsertTrailingNewLine,
    );
    final delta = converter.convert(preprocessedHtml);
    return delta.toJson().map(_normalizeOperation).toList(growable: false);
  }

  _DeltaTransformResult _restoreHtmlToDelta(
    String html, {
    required _RestoreProcessingContext context,
  }) {
    final wrapperDocument = html_parser.parseFragment(
      '<div data-bluefish-edit-root="true">$html</div>',
    );
    if (wrapperDocument.children.isEmpty) {
      return const _DeltaTransformResult(
        deltaJson: <Map<String, dynamic>>[],
        attachments: <ComposerAttachment>[],
      );
    }

    final wrapper = wrapperDocument.children.first;
    final output = <Map<String, dynamic>>[];
    final attachments = <ComposerAttachment>[];
    final pendingHtmlSegments = <String>[];

    void flushPendingHtml() {
      if (pendingHtmlSegments.isEmpty) {
        return;
      }

      final transformed = _transformDeltaJson(
        _buildRawDeltaJson(pendingHtmlSegments.join()),
        context: context,
      );
      output.addAll(transformed.deltaJson);
      attachments.addAll(transformed.attachments);
      pendingHtmlSegments.clear();
    }

    for (final node in wrapper.nodes.toList(growable: false)) {
      if (node is dom.Element && _isDividerNode(node)) {
        flushPendingHtml();
        output.add(const <String, dynamic>{
          'insert': <String, dynamic>{bluefishDividerEmbedType: 'hr'},
        });
        continue;
      }

      switch (node) {
        case dom.Text value:
          pendingHtmlSegments.add(value.text);
        case dom.Element value:
          pendingHtmlSegments.add(value.outerHtml);
        default:
          break;
      }
    }

    flushPendingHtml();

    return _DeltaTransformResult(
      deltaJson: _ensureBlockEmbedsStandalone(output),
      attachments: attachments,
    );
  }

  bool _shouldInsertTrailingNewLine(String localName) {
    switch (localName) {
      case 'a':
      case 'div':
      case 'video':
        return true;
      default:
        return false;
    }
  }

  bool _isBlockLikeForHtmlToDelta(String localName) {
    switch (localName.toLowerCase()) {
      case 'p':
      case 'div':
      case 'blockquote':
      case 'pre':
      case 'code':
      case 'li':
      case 'ul':
      case 'ol':
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        return true;
      default:
        return false;
    }
  }

  String _preprocessHtml(String html) {
    final wrapperDocument = html_parser.parseFragment(
      '<div data-bluefish-edit-root="true">$html</div>',
    );
    final wrapper = wrapperDocument.children.isEmpty
        ? null
        : wrapperDocument.children.first;
    if (wrapper == null) {
      return html;
    }
    _rewriteDomForRestore(wrapper);
    return wrapper.innerHtml;
  }

  void _rewriteDomForRestore(dom.Node node) {
    if (node is! dom.Element) {
      final children = node.nodes.toList(growable: false);
      for (final child in children) {
        _rewriteDomForRestore(child);
      }
      return;
    }

    if (_isCardLinkNode(node)) {
      _replaceWithEmbedToken(node, <String, Object?>{
        'type': 'cardLink',
        'href': node.attributes['href']?.trim(),
        'title':
            node.attributes['title']?.trim() ??
            node.attributes['data-name']?.trim() ??
            node.text.trim(),
        'target': node.attributes['target']?.trim() ?? '_blank',
        'rawHtml': node.outerHtml,
      });
      return;
    }

    if (_isImageContainer(node)) {
      final imageElement = node.localName?.toLowerCase() == 'img'
          ? node
          : node.querySelector('img');
      final sourceUrl =
          imageElement?.attributes['src']?.trim() ??
          imageElement?.attributes['data-origin']?.trim();
      _replaceWithEmbedToken(node, <String, Object?>{
        'type': 'image',
        'src': sourceUrl,
      });
      return;
    }

    if (_isVideoContainer(node)) {
      final videoElement = node.localName?.toLowerCase() == 'video'
          ? node
          : node.querySelector('video');
      final sourceUrl =
          videoElement?.attributes['src']?.trim() ??
          videoElement?.attributes['data-origin']?.trim() ??
          videoElement?.querySelector('source')?.attributes['src']?.trim();
      final posterUrl =
          videoElement?.attributes['poster']?.trim() ??
          videoElement?.attributes['data-cover']?.trim();
      _replaceWithEmbedToken(node, <String, Object?>{
        'type': 'video',
        'src': sourceUrl,
        'poster': posterUrl,
      });
      return;
    }

    if (_isVoteNode(node)) {
      _replaceWithEmbedToken(node, <String, Object?>{
        'type': 'vote',
        'payload': _parseVotePayload(node.attributes['data-hupu-data']?.trim()),
      });
      return;
    }

    if (_isDividerNode(node)) {
      _replaceWithDividerPlaceholder(node);
      return;
    }

    if (node.localName?.toLowerCase() == bluefishDiceProtocolTagName) {
      _replaceWithEmbedToken(node, <String, Object?>{
        'type': 'dice',
        'attrs': Map<String, String>.from(node.attributes),
      });
      return;
    }

    if (node.localName?.toLowerCase() == 'details') {
      final summary = node.children.firstWhere(
        (child) => child.localName?.toLowerCase() == 'summary',
        orElse: () => dom.Element.tag('summary'),
      );
      final bodyHtml = node.nodes
          .where(
            (child) =>
                child is! dom.Element ||
                child.localName?.toLowerCase() != 'summary',
          )
          .map(
            (child) => switch (child) {
              dom.Text value => value.text,
              dom.Element value => value.outerHtml,
              _ => '',
            },
          )
          .join();
      _replaceWithEmbedToken(node, <String, Object?>{
        'type': 'details',
        'summary': summary.text.trim(),
        'open': node.attributes.containsKey('open'),
        'bodyHtml': bodyHtml,
      });
      return;
    }

    if (_isVisuallyEmptyParagraph(node)) {
      node.append(dom.Element.tag('br'));
    }

    final children = node.nodes.toList(growable: false);
    for (final child in children) {
      _rewriteDomForRestore(child);
    }
  }

  void _replaceWithEmbedToken(
    dom.Element element,
    Map<String, Object?> payload,
  ) {
    final parent = element.parent;
    if (parent == null) {
      return;
    }

    final token = _encodeEmbedToken(payload);
    final parentTagName = parent.localName?.toLowerCase();
    final useInlineHolder =
        parentTagName == 'p' ||
        parentTagName == 'span' ||
        parentTagName == 'a' ||
        parentTagName == 'summary';
    final tokenHolder = dom.Element.tag(useInlineHolder ? 'span' : 'p')
      ..text = token;
    parent.insertBefore(tokenHolder, element);
    element.remove();
  }

  void _replaceWithDividerPlaceholder(dom.Element element) {
    final parent = element.parent;
    if (parent == null) {
      return;
    }

    final imageElement = dom.Element.tag('img')
      ..attributes['src'] = _dividerSentinelImageSource
      ..attributes['alt'] = 'bluefish-divider-placeholder';
    final container = dom.Element.tag('div')
      ..attributes['data-hupu-node'] = 'image'
      ..append(imageElement);

    parent.insertBefore(container, element);
    element.remove();
  }

  String _encodeEmbedToken(Map<String, Object?> payload) {
    final encoded = base64Url.encode(utf8.encode(jsonEncode(payload)));
    return '$_embedTokenPrefix$encoded$_embedTokenSuffix';
  }

  List<_EmbeddedTextSegment> _splitEmbeddedText(String text) {
    const tokenPattern = '([A-Za-z0-9_-]+=*)';
    final regex = RegExp(
      '\\[\\[bluefish-edit-embed:$tokenPattern\\]\\]',
      multiLine: true,
    );
    final segments = <_EmbeddedTextSegment>[];
    var currentOffset = 0;
    for (final match in regex.allMatches(text)) {
      if (match.start > currentOffset) {
        segments.add(
          _EmbeddedTextSegment.text(text.substring(currentOffset, match.start)),
        );
      }

      final encoded = match.group(1);
      if (encoded != null && encoded.isNotEmpty) {
        try {
          final decoded = utf8.decode(base64Url.decode(encoded));
          final payload = jsonDecode(decoded);
          if (payload is Map) {
            segments.add(
              _EmbeddedTextSegment.embed(Map<String, dynamic>.from(payload)),
            );
          }
        } catch (_) {
          segments.add(_EmbeddedTextSegment.text(match.group(0) ?? ''));
        }
      }

      currentOffset = match.end;
    }

    if (currentOffset < text.length) {
      segments.add(_EmbeddedTextSegment.text(text.substring(currentOffset)));
    }

    return segments;
  }

  _DeltaTransformResult _transformDeltaJson(
    List<Map<String, dynamic>> deltaJson, {
    required _RestoreProcessingContext context,
  }) {
    final output = <Map<String, dynamic>>[];
    final attachments = <ComposerAttachment>[];

    for (final rawOperation in deltaJson) {
      final operation = _normalizeOperation(rawOperation);
      final insert = operation['insert'];
      if (insert is Map) {
        final transform = _normalizeExistingEmbedOperation(
          operation,
          context: context,
        );
        if (transform == null) {
          output.add(operation);
          continue;
        }

        output.add(transform.operation);
        attachments.addAll(transform.attachments);
        continue;
      }

      if (insert is! String) {
        output.add(operation);
        continue;
      }

      final attributes = operation['attributes'];
      final textSegments = _splitEmbeddedText(insert);
      if (textSegments.length == 1 && textSegments.first.text != null) {
        output.add(operation);
        continue;
      }

      for (final segment in textSegments) {
        final text = segment.text;
        if (text != null) {
          if (text.isEmpty) {
            continue;
          }
          output.add(<String, dynamic>{
            'insert': text,
            if (attributes != null) 'attributes': attributes,
          });
          continue;
        }

        final embedPayload = segment.embedPayload;
        if (embedPayload == null) {
          continue;
        }

        final transform = _buildEmbedOperationFromPayload(
          embedPayload,
          context: context,
        );
        if (transform == null) {
          continue;
        }

        output.add(transform.operation);
        attachments.addAll(transform.attachments);
      }
    }

    return _DeltaTransformResult(
      deltaJson: _ensureBlockEmbedsStandalone(output),
      attachments: attachments,
    );
  }

  _EmbedTransformResult? _normalizeExistingEmbedOperation(
    Map<String, dynamic> operation, {
    required _RestoreProcessingContext context,
  }) {
    final insert = _asMap(operation['insert']);
    if (insert.isEmpty) {
      return null;
    }

    if (insert.keys.whereType<String>().any(bluefishBlockEmbedTypes.contains)) {
      if (insert.containsKey(bluefishDividerEmbedType)) {
        return const _EmbedTransformResult(
          operation: <String, dynamic>{
            'insert': <String, dynamic>{bluefishDividerEmbedType: 'hr'},
          },
        );
      }
      return _EmbedTransformResult(operation: operation);
    }

    final imageSourceUrl = _normalizeOptionalString(insert['image']);
    if (imageSourceUrl != null) {
      if (imageSourceUrl == _dividerSentinelImageSource) {
        return const _EmbedTransformResult(
          operation: <String, dynamic>{
            'insert': <String, dynamic>{bluefishDividerEmbedType: 'hr'},
          },
        );
      }
      return _buildEmbedOperationFromPayload(<String, dynamic>{
        'type': 'image',
        'src': imageSourceUrl,
      }, context: context);
    }

    final videoSourceUrl = _normalizeOptionalString(insert['video']);
    if (videoSourceUrl != null) {
      return _buildEmbedOperationFromPayload(<String, dynamic>{
        'type': 'video',
        'src': videoSourceUrl,
      }, context: context);
    }

    return null;
  }

  _EmbedTransformResult? _buildEmbedOperationFromPayload(
    Map<String, dynamic> payload, {
    required _RestoreProcessingContext context,
  }) {
    final type = payload['type']?.toString().trim() ?? '';
    switch (type) {
      case 'image':
        final sourceUrl = payload['src']?.toString().trim();
        if (sourceUrl == null || sourceUrl.isEmpty) {
          return _buildUnsupportedEmbedResult(
            payload,
            message: '恢复后的图片块缺少地址，已按占位内容保留。',
          );
        }
        context.imageCount += 1;
        final attachmentId = 'edit-image-${context.imageCount}';
        final label = '图片 ${context.imageCount}';
        return _EmbedTransformResult(
          operation: _buildEmbedOperation(
            BluefishImagePlaceholderEmbedData(
              attachmentId: attachmentId,
              label: label,
              sourceUrl: sourceUrl,
            ),
          ),
          attachments: <ComposerAttachment>[
            ComposerAttachment(
              id: attachmentId,
              type: ComposerAttachmentType.image,
              uploadState: ComposerUploadState.uploaded,
              label: label,
              remoteUrl: sourceUrl,
              thumbnailUrl: sourceUrl,
              progress: 1,
            ),
          ],
        );
      case 'cardLink':
        final href = payload['href']?.toString().trim();
        if (href == null || href.isEmpty) {
          return _buildUnsupportedEmbedResult(
            payload,
            message: '恢复后的卡片链接缺少地址，已按占位内容保留。',
          );
        }
        final title = parseString(payload['title'], fallback: href);
        return _EmbedTransformResult(
          operation: _buildEmbedOperation(
            BluefishCardLinkEmbedData(
              title: title,
              href: href,
              target: parseString(payload['target'], fallback: '_blank'),
            ),
          ),
        );
      case 'video':
        final sourceUrl = payload['src']?.toString().trim();
        if (sourceUrl == null || sourceUrl.isEmpty) {
          return _buildUnsupportedEmbedResult(
            payload,
            message: '恢复后的视频块缺少地址，已按占位内容保留。',
          );
        }
        context.videoCount += 1;
        final attachmentId = 'edit-video-${context.videoCount}';
        final label = '视频 ${context.videoCount}';
        final posterUrl = payload['poster']?.toString().trim();
        return _EmbedTransformResult(
          operation: _buildEmbedOperation(
            BluefishVideoPlaceholderEmbedData(
              attachmentId: attachmentId,
              label: label,
              sourceUrl: sourceUrl,
              posterUrl: posterUrl?.isEmpty == true ? null : posterUrl,
            ),
          ),
          attachments: <ComposerAttachment>[
            ComposerAttachment(
              id: attachmentId,
              type: ComposerAttachmentType.video,
              uploadState: ComposerUploadState.uploaded,
              label: label,
              remoteUrl: sourceUrl,
              signedRemoteUrl: sourceUrl,
              thumbnailUrl: posterUrl?.isEmpty == true ? null : posterUrl,
              progress: 1,
            ),
          ],
        );
      case 'vote':
        final parsedPayload = _asMap(payload['payload']);
        final title = parseString(parsedPayload['title']);
        final limit = parseInt(parsedPayload['limit'], fallback: 1);
        final options = (parsedPayload['choices'] as List?)
            ?.map((item) => BluefishVoteOptionEmbedData(text: '$item'))
            .toList(growable: false);
        return _EmbedTransformResult(
          operation: _buildEmbedOperation(
            BluefishVoteEmbedData(
              type: BluefishVoteType.normal,
              title: title,
              userOptionLimit: limit <= 0 ? 1 : limit,
              options: options == null || options.length < 2
                  ? const <BluefishVoteOptionEmbedData>[
                      BluefishVoteOptionEmbedData(),
                      BluefishVoteOptionEmbedData(),
                    ]
                  : options,
            ),
          ),
        );
      case 'divider':
        return const _EmbedTransformResult(
          operation: <String, dynamic>{
            'insert': <String, dynamic>{bluefishDividerEmbedType: 'hr'},
          },
        );
      case 'dice':
        final attrs = _asStringMap(payload['attrs']);
        final diceData = BluefishDiceEmbedData.tryFromProtocolAttributes(attrs);
        if (diceData == null) {
          return _buildUnsupportedEmbedResult(
            payload,
            message: '恢复后的骰子块数据无法识别，已按占位内容保留。',
          );
        }
        return _EmbedTransformResult(operation: _buildEmbedOperation(diceData));
      case 'details':
        final bodyHtml = payload['bodyHtml']?.toString() ?? '';
        final bodyResult = _restoreHtmlToDelta(bodyHtml, context: context);
        return _EmbedTransformResult(
          operation: _buildEmbedOperation(
            BluefishDetailsEmbedData(
              summary: parseString(payload['summary'], fallback: '补充说明'),
              bodyDeltaJson: _ensureTrailingNewline(bodyResult.deltaJson),
              initiallyExpanded: parseBool(payload['open']),
            ),
          ),
          attachments: bodyResult.attachments,
        );
      default:
        return _buildUnsupportedEmbedResult(payload);
    }
  }

  _EmbedTransformResult _buildUnsupportedEmbedResult(
    Map<String, dynamic> payload, {
    String? title,
    String? message,
  }) {
    return _EmbedTransformResult(
      operation: _buildEmbedOperation(
        BluefishUnsupportedPlaceholderEmbedData(
          originalType: _normalizeOptionalString(payload['type']) ?? 'unknown',
          title: title ?? '暂不支持的内容块',
          message: message ?? '当前版本暂不支持直接编辑该内容，原始内容已保留。',
          fallbackHtml:
              _normalizeOptionalString(payload['rawHtml']) ??
              _normalizeOptionalString(payload['fallbackHtml']),
          rawPayloadJson: _safeJsonEncode(payload),
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _patchVoteEmbedData(
    List<Map<String, dynamic>> deltaJson,
    BluefishVoteEmbedData? voteEmbedData,
  ) {
    if (voteEmbedData == null) {
      return deltaJson;
    }

    var patched = false;
    final output = deltaJson
        .map((operation) {
          if (patched) {
            return operation;
          }

          final insert = operation['insert'];
          if (insert is! Map || !insert.containsKey(bluefishVoteEmbedType)) {
            return operation;
          }

          patched = true;
          return _buildEmbedOperation(voteEmbedData);
        })
        .toList(growable: false);

    if (patched) {
      return output;
    }

    return _ensureTrailingNewline(<Map<String, dynamic>>[
      ...output,
      _buildEmbedOperation(voteEmbedData),
    ]);
  }

  List<Map<String, dynamic>> _ensureBlockEmbedsStandalone(
    List<Map<String, dynamic>> deltaJson,
  ) {
    final output = <Map<String, dynamic>>[];
    for (var index = 0; index < deltaJson.length; index += 1) {
      final operation = _normalizeOperation(deltaJson[index]);
      final insert = operation['insert'];
      final isBlockEmbed =
          insert is Map &&
          insert.keys.whereType<String>().any(bluefishBlockEmbedTypes.contains);
      if (!isBlockEmbed) {
        output.add(operation);
        continue;
      }

      if (output.isNotEmpty && !_endsWithNewLine(output.last)) {
        output.add(const <String, dynamic>{'insert': '\n'});
      }

      output.add(operation);
      final nextOperation = index + 1 < deltaJson.length
          ? _normalizeOperation(deltaJson[index + 1])
          : null;
      if (nextOperation == null || !_startsWithNewLine(nextOperation)) {
        output.add(const <String, dynamic>{'insert': '\n'});
      }
    }
    return output;
  }

  List<Map<String, dynamic>> _ensureTrailingNewline(
    List<Map<String, dynamic>> deltaJson,
  ) {
    if (deltaJson.isEmpty) {
      return const <Map<String, dynamic>>[
        <String, dynamic>{'insert': '\n'},
      ];
    }
    if (_endsWithNewLine(deltaJson.last)) {
      return deltaJson;
    }
    return <Map<String, dynamic>>[
      ...deltaJson,
      const <String, dynamic>{'insert': '\n'},
    ];
  }

  _RestoredVoteData? _extractVoteData(ThreadEditPostData postData) {
    final fromJsonV3 = _extractVoteDataFromJsonV3(postData.jsonV3);
    final fromAppJson = _extractVoteDataFromAppJson(postData.appJsonV3);
    if (fromJsonV3 == null) {
      return fromAppJson;
    }
    if (fromAppJson == null) {
      return fromJsonV3;
    }

    return fromAppJson.embedData.requiresImages &&
            !fromJsonV3.embedData.requiresImages
        ? fromAppJson
        : fromJsonV3;
  }

  _RestoredVoteData? _extractVoteDataFromJsonV3(Map<String, dynamic> jsonV3) {
    final content = jsonV3['content'];
    if (content is! List) {
      return null;
    }

    for (final item in content.whereType<Map>()) {
      final node = Map<String, dynamic>.from(item);
      if (node['type']?.toString() != 'vote') {
        continue;
      }
      return _buildVoteDataFromPayload(
        payload: _asMap(node['attrs']),
        fallbackTitle: '',
      );
    }
    return null;
  }

  _RestoredVoteData? _extractVoteDataFromAppJson(
    Map<String, dynamic>? appJsonV3,
  ) {
    if (appJsonV3 == null || appJsonV3.isEmpty) {
      return null;
    }
    final data = _asMap(appJsonV3['data']);
    final voteInfo = _asMap(data['voteInfo']);
    if (voteInfo.isEmpty) {
      return null;
    }
    return _buildVoteDataFromPayload(
      payload: voteInfo,
      fallbackTitle: parseString(data['title']),
    );
  }

  _RestoredVoteData? _buildVoteDataFromPayload({
    required Map<String, dynamic> payload,
    required String fallbackTitle,
  }) {
    if (payload.isEmpty) {
      return null;
    }

    final voteTypeRaw =
        payload['voteType']?.toString().trim() ??
        payload['type']?.toString().trim() ??
        '';
    final voteType = voteTypeRaw == 'image'
        ? BluefishVoteType.image
        : BluefishVoteType.normal;
    final title = parseString(payload['title'], fallback: fallbackTitle);
    final limit = parseInt(payload['limit'], fallback: 1);
    final duration = parseNullableInt(payload['duration']);
    final options = <BluefishVoteOptionEmbedData>[];

    final originChoices = payload['originChoices'];
    if (originChoices is List && originChoices.isNotEmpty) {
      for (final item in originChoices.whereType<Map>()) {
        final choice = Map<String, dynamic>.from(item);
        final image = _asMap(choice['image']);
        final label = parseString(choice['name'] ?? choice['content']);
        final imageUrl = parseNullableString(image['remoteUrl']);
        options.add(
          BluefishVoteOptionEmbedData(
            text: label,
            imageUrl: imageUrl,
            imageLabel: label,
          ),
        );
      }
    } else {
      final choices = payload['choices'];
      if (choices is List) {
        for (final item in choices) {
          if (item is Map) {
            final choice = Map<String, dynamic>.from(item);
            final image = _asMap(choice['image']);
            final label = parseString(choice['name'] ?? choice['content']);
            final imageUrl = parseNullableString(image['remoteUrl']);
            options.add(
              BluefishVoteOptionEmbedData(
                text: label,
                imageUrl: imageUrl,
                imageLabel: label,
              ),
            );
            continue;
          }
          options.add(BluefishVoteOptionEmbedData(text: '$item'));
        }
      }
    }

    if (options.length < 2) {
      return null;
    }

    return _RestoredVoteData(
      voteId: parseNullableInt(payload['voteId']),
      embedData: BluefishVoteEmbedData(
        type: voteType,
        title: title,
        userOptionLimit: limit <= 0 ? 1 : limit,
        deadlineDays: duration == null || duration <= 0 || duration > 7
            ? null
            : duration,
        options: options,
      ),
    );
  }

  Map<String, dynamic> _parseVotePayload(String? rawValue) {
    final normalized = rawValue?.trim();
    if (normalized == null || normalized.isEmpty) {
      return const <String, dynamic>{};
    }

    try {
      final fragment = html_parser.parseFragment(
        '<div data-hupu-data="$normalized"></div>',
      );
      final decoded = fragment.children.first.attributes['data-hupu-data'];
      if (decoded == null || decoded.trim().isEmpty) {
        return const <String, dynamic>{};
      }
      final payload = jsonDecode(decoded);
      if (payload is! Map) {
        return const <String, dynamic>{};
      }
      return Map<String, dynamic>.from(payload);
    } catch (_) {
      return const <String, dynamic>{};
    }
  }

  String _normalizeTagIdList(List<Map<String, dynamic>> tagList) {
    final tagIds = tagList
        .map((item) => item['tagId'] ?? item['id'])
        .map((value) => value?.toString().trim() ?? '')
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    if (tagIds.isEmpty) {
      return '';
    }
    return '${tagIds.join(',')},';
  }

  bool _isCardLinkNode(dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    final dataNode = element.attributes['data-hupu-node']?.trim();
    final dataType = element.attributes['data-type']?.trim();
    return tagName == 'a' &&
        (dataNode == 'cardLink' || dataType == 'card-link');
  }

  bool _isImageContainer(dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    if (tagName == 'img') {
      return true;
    }
    return tagName == 'div' &&
        (element.attributes['data-hupu-node']?.trim() == 'image' ||
            element.classes.contains('slate-image'));
  }

  bool _isVideoContainer(dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    if (tagName == 'video') {
      return true;
    }
    return tagName == 'div' &&
        (element.attributes['data-hupu-node']?.trim() == 'video' ||
            element.classes.contains('slate-video')) &&
        element.querySelector('video') != null;
  }

  bool _isVoteNode(dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    if (tagName == 'div' &&
        element.attributes['data-hupu-node']?.trim() == 'vote') {
      return true;
    }
    return tagName == 'span' &&
        element.attributes['data-type']?.trim() == 'vote';
  }

  bool _isDividerNode(dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    if (tagName == 'hr') {
      return true;
    }

    final dataNode = element.attributes['data-hupu-node']?.trim();
    final dataType =
        element.attributes['data-type']?.trim().toLowerCase() ?? '';
    final hasDividerClass =
        element.classes.contains('slate-divider') ||
        element.classes.contains('slate-hr');
    final hasHrChild = element.querySelector('hr') != null;

    return (tagName == 'div' || tagName == 'span') &&
        (dataNode == 'hr' ||
            dataType == 'divider' ||
            hasDividerClass ||
            hasHrChild);
  }

  bool _isVisuallyEmptyParagraph(dom.Element element) {
    if (element.localName?.toLowerCase() != 'p') {
      return false;
    }
    if (element.querySelector('br') != null) {
      return false;
    }
    return element.nodes.every((node) {
      if (node is dom.Text) {
        return node.text.trim().isEmpty;
      }
      return node is dom.Comment;
    });
  }

  Map<String, dynamic> _buildEmbedOperation(Object embedData) {
    return <String, dynamic>{
      'insert': <String, dynamic>{
        switch (embedData) {
          BluefishImagePlaceholderEmbedData _ =>
            bluefishImagePlaceholderEmbedType,
          BluefishCardLinkEmbedData _ => bluefishCardLinkEmbedType,
          BluefishVideoPlaceholderEmbedData _ =>
            bluefishVideoPlaceholderEmbedType,
          BluefishVoteEmbedData _ => bluefishVoteEmbedType,
          BluefishDetailsEmbedData _ => bluefishDetailsEmbedType,
          BluefishDiceEmbedData _ => bluefishDiceEmbedType,
          BluefishUnsupportedPlaceholderEmbedData _ =>
            bluefishUnsupportedPlaceholderEmbedType,
          _ => throw ArgumentError.value(embedData, 'embedData'),
        }: switch (embedData) {
          BluefishImagePlaceholderEmbedData value => value.toJsonString(),
          BluefishCardLinkEmbedData value => value.toJsonString(),
          BluefishVideoPlaceholderEmbedData value => value.toJsonString(),
          BluefishVoteEmbedData value => value.toJsonString(),
          BluefishDetailsEmbedData value => value.toJsonString(),
          BluefishDiceEmbedData value => value.toJsonString(),
          BluefishUnsupportedPlaceholderEmbedData value => value.toJsonString(),
          _ => throw ArgumentError.value(embedData, 'embedData'),
        },
      },
    };
  }

  Map<String, dynamic> _normalizeOperation(Map<String, dynamic> operation) {
    return Map<String, dynamic>.from(
      jsonDecode(jsonEncode(operation)) as Map<String, dynamic>,
    );
  }

  bool _endsWithNewLine(Map<String, dynamic> operation) {
    final insert = operation['insert'];
    return insert is String && insert.endsWith('\n');
  }

  bool _startsWithNewLine(Map<String, dynamic> operation) {
    final insert = operation['insert'];
    return insert is String && insert.startsWith('\n');
  }

  Map<String, dynamic> _asMap(Object? value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }
    return const <String, dynamic>{};
  }

  Map<String, String> _asStringMap(Object? value) {
    if (value is Map<String, String>) {
      return value;
    }
    if (value is Map) {
      return value.map(
        (key, entry) =>
            MapEntry(key?.toString() ?? '', entry?.toString() ?? ''),
      );
    }
    return const <String, String>{};
  }

  String? _normalizeOptionalString(Object? value) {
    final normalized = value?.toString().trim();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }
    return normalized;
  }

  String? _safeJsonEncode(Object? value) {
    if (value == null) {
      return null;
    }
    try {
      return jsonEncode(value);
    } catch (_) {
      final fallback = value.toString().trim();
      return fallback.isEmpty ? null : fallback;
    }
  }
}

class _EmbeddedTextSegment {
  final String? text;
  final Map<String, dynamic>? embedPayload;

  const _EmbeddedTextSegment._({this.text, this.embedPayload});

  factory _EmbeddedTextSegment.text(String value) {
    return _EmbeddedTextSegment._(text: value);
  }

  factory _EmbeddedTextSegment.embed(Map<String, dynamic> payload) {
    return _EmbeddedTextSegment._(embedPayload: payload);
  }
}

class _EmbedTransformResult {
  final Map<String, dynamic> operation;
  final List<ComposerAttachment> attachments;

  const _EmbedTransformResult({
    required this.operation,
    this.attachments = const <ComposerAttachment>[],
  });
}

class _DeltaTransformResult {
  final List<Map<String, dynamic>> deltaJson;
  final List<ComposerAttachment> attachments;

  const _DeltaTransformResult({
    required this.deltaJson,
    required this.attachments,
  });
}

class _RestoreProcessingContext {
  int imageCount = 0;
  int videoCount = 0;
}

class _RestoredVoteData {
  final int? voteId;
  final BluefishVoteEmbedData embedData;

  const _RestoredVoteData({required this.voteId, required this.embedData});
}
