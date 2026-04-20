import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;
import 'package:vsc_quill_delta_to_html/vsc_quill_delta_to_html.dart';

import 'package:bluefish/models/composer/composer_normalized_rich_text_document.dart';
import 'package:bluefish/models/composer/quill_embed_models.dart';
import 'package:bluefish/services/composer/composer_link_type_codec.dart';

typedef _EmbedHtmlRenderer =
    String Function(String rawValue, _ExportContext context);

class HtmlExportService {
  const HtmlExportService();

  String exportRichText(List<Map<String, dynamic>> deltaJson) {
    return buildNormalizedRichTextDocument(deltaJson).toHtml();
  }

  ComposerNormalizedRichTextDocument buildNormalizedRichTextDocument(
    List<Map<String, dynamic>> deltaJson,
  ) {
    final rawHtml = _convertDeltaToRawHtml(
      deltaJson,
      context: const _ExportContext(),
    );
    return normalizeRichTextHtml(rawHtml);
  }

  ComposerNormalizedRichTextDocument normalizeRichTextHtml(String html) {
    if (html.trim().isEmpty) {
      return ComposerNormalizedRichTextDocument.empty();
    }

    final fragment = html_parser.parseFragment(html);
    final normalizedNodes = _normalizeBlockNodes(fragment.nodes);
    return ComposerNormalizedRichTextDocument(
      nodes: _trimTrailingArtifactParagraphAfterDivider(normalizedNodes),
    );
  }

  String _convertDeltaToRawHtml(
    List<Map<String, dynamic>> deltaJson, {
    required _ExportContext context,
  }) {
    if (deltaJson.isEmpty) {
      return '';
    }

    final normalizedOps = deltaJson
        .map(_normalizeOperation)
        .toList(growable: false);

    final converter = QuillDeltaToHtmlConverter(
      normalizedOps,
      ConverterOptions(
        multiLineParagraph: false,
        sanitizerOptions: OpAttributeSanitizerOptions(
          allow8DigitHexColors: true,
        ),
        converterOptions: OpConverterOptions(inlineStylesFlag: true),
      ),
    );
    converter.renderCustomWith = (customOp, contextOp) {
      return _renderCustomEmbed(
        customOp.insert.type.toString(),
        customOp.insert.value.toString(),
        context,
      );
    };

    final convertedHtml = converter.convert().trim();
    if (convertedHtml.isEmpty) {
      return convertedHtml;
    }

    return convertedHtml;
  }

  String _renderCustomEmbed(
    String embedType,
    String rawValue,
    _ExportContext context,
  ) {
    final renderer = _customEmbedRenderers[embedType];
    if (renderer == null) {
      return '';
    }
    return renderer(rawValue, context);
  }

  Map<String, _EmbedHtmlRenderer> get _customEmbedRenderers =>
      <String, _EmbedHtmlRenderer>{
        bluefishDetailsEmbedType: _renderDetailsEmbed,
        bluefishImagePlaceholderEmbedType: _renderImagePlaceholderEmbed,
        bluefishVideoPlaceholderEmbedType: _renderVideoPlaceholderEmbed,
        bluefishDividerEmbedType: _renderDividerEmbed,
      };

  String _renderDetailsEmbed(String rawValue, _ExportContext context) {
    if (context.detailsDepth > 0) {
      return '<p><em>[不支持嵌套折叠说明]</em></p>';
    }

    final data = BluefishDetailsEmbedData.fromJsonString(rawValue);
    return _renderDetails(data, context: context.enterDetails());
  }

  String _renderImagePlaceholderEmbed(String rawValue, _ExportContext context) {
    final data = BluefishImagePlaceholderEmbedData.fromJsonString(rawValue);
    return _renderImagePlaceholder(data);
  }

  String _renderVideoPlaceholderEmbed(String rawValue, _ExportContext context) {
    final data = BluefishVideoPlaceholderEmbedData.fromJsonString(rawValue);
    return _renderVideoPlaceholder(data);
  }

  String _renderDividerEmbed(String rawValue, _ExportContext context) {
    return '<hr>';
  }

  Map<String, dynamic> _normalizeOperation(Map<String, dynamic> operation) {
    final normalized = Map<String, dynamic>.from(operation);
    final insert = normalized['insert'];
    if (insert is! Map) {
      return normalized;
    }

    final attributes = Map<String, dynamic>.from(
      normalized['attributes'] as Map? ?? const <String, dynamic>{},
    );
    final customEmbedType = insert.keys
        .cast<Object?>()
        .whereType<String>()
        .firstWhere(bluefishBlockEmbedTypes.contains, orElse: () => '');
    if (customEmbedType.isEmpty) {
      return normalized;
    }

    attributes['renderAsBlock'] = true;
    normalized['attributes'] = attributes;
    return normalized;
  }

  String _renderDetails(
    BluefishDetailsEmbedData data, {
    required _ExportContext context,
  }) {
    final summary = _escapeHtml(
      data.summary.trim().isEmpty ? '补充说明' : data.summary.trim(),
    );
    final openAttr = data.initiallyExpanded ? ' open' : '';
    final bodyHtml = _convertDeltaToRawHtml(
      data.bodyDeltaJson,
      context: context,
    );
    final normalizedBody = bodyHtml.isEmpty ? '<p><br></p>' : bodyHtml;
    return '<details$openAttr><summary>$summary</summary>$normalizedBody</details>';
  }

  String _renderImagePlaceholder(BluefishImagePlaceholderEmbedData data) {
    final sourceUrl = data.sourceUrl?.trim();
    if (sourceUrl == null || sourceUrl.isEmpty) {
      return '';
    }
    final escapedSourceUrl = _escapeHtml(sourceUrl);
    return '<div data-hupu-node="image"><img src="$escapedSourceUrl"></div>';
  }

  String _renderVideoPlaceholder(BluefishVideoPlaceholderEmbedData data) {
    final sourceUrl = data.sourceUrl?.trim();
    if (sourceUrl == null || sourceUrl.isEmpty) {
      return '';
    }

    final escapedSourceUrl = _escapeHtml(sourceUrl);
    final posterUrl = data.posterUrl?.trim();
    final posterAttribute = posterUrl == null || posterUrl.isEmpty
        ? ''
        : ' poster="${_escapeHtml(posterUrl)}"';
    return '<video src="$escapedSourceUrl"$posterAttribute controls></video>';
  }

  String _escapeHtml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }

  List<ComposerNormalizedRichTextNode> _normalizeBlockNodes(
    List<html_dom.Node> nodes, {
    String? inheritedAlignment,
  }) {
    final normalized = <ComposerNormalizedRichTextNode>[];
    final inlineBuffer = <html_dom.Node>[];

    void flushInlineBuffer() {
      if (inlineBuffer.isEmpty) {
        return;
      }

      final paragraph = _buildParagraphFromInlineNodes(
        inlineBuffer,
        alignment: inheritedAlignment,
        forceEmptyParagraph: false,
      );
      inlineBuffer.clear();
      if (paragraph != null) {
        normalized.add(paragraph);
      }
    }

    for (final node in nodes) {
      if (_isSkippableTopLevelWhitespace(node)) {
        continue;
      }

      if (node is html_dom.Element) {
        if (_isImageNode(node)) {
          flushInlineBuffer();
          final imageNode = _normalizeImageElement(node);
          if (imageNode != null) {
            normalized.add(imageNode);
          }
          continue;
        }

        if (_isVideoNode(node)) {
          flushInlineBuffer();
          final videoNode = _normalizeVideoElement(node);
          if (videoNode != null) {
            normalized.add(videoNode);
          }
          continue;
        }

        if (_isAlignmentWrapperNode(node)) {
          flushInlineBuffer();
          normalized.addAll(
            _normalizeBlockNodes(
              node.nodes,
              inheritedAlignment: _extractAlignment(node) ?? inheritedAlignment,
            ),
          );
          continue;
        }

        if (_isGenericBlockWrapperNode(node)) {
          flushInlineBuffer();
          normalized.addAll(
            _normalizeBlockNodes(
              node.nodes,
              inheritedAlignment: inheritedAlignment,
            ),
          );
          continue;
        }

        if (_isBlockLikeNode(node) || _isTopLevelAnchorNode(node)) {
          flushInlineBuffer();
          normalized.addAll(
            _normalizeBlockElement(
              node,
              inheritedAlignment: inheritedAlignment,
            ),
          );
          continue;
        }
      }

      inlineBuffer.add(node);
    }

    flushInlineBuffer();
    return normalized;
  }

  List<ComposerNormalizedRichTextNode> _normalizeBlockElement(
    html_dom.Element element, {
    String? inheritedAlignment,
  }) {
    final tagName = element.localName?.toLowerCase();
    if (tagName == null || tagName.isEmpty) {
      return const <ComposerNormalizedRichTextNode>[];
    }

    switch (tagName) {
      case 'p':
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        final paragraph = _buildParagraphFromInlineNodes(
          element.nodes,
          tagName: tagName,
          alignment: _extractAlignment(element) ?? inheritedAlignment,
          forceEmptyParagraph: true,
        );
        if (paragraph == null) {
          return const <ComposerNormalizedRichTextNode>[];
        }
        if (tagName == 'p' && paragraph.attributes.isEmpty) {
          final splitAnchorParagraph = _splitAnchorOnlyParagraph(paragraph);
          if (splitAnchorParagraph != null) {
            return splitAnchorParagraph;
          }
        }
        if (tagName == 'p' &&
            paragraph.attributes.isEmpty &&
            paragraph.children.length == 1) {
          final onlyChild = paragraph.children.single;
          if (onlyChild is ComposerNormalizedRichTextElementNode &&
              onlyChild.tagName == 'a' &&
              onlyChild.attributes['data-hupu-node'] == 'cardLink') {
            return <ComposerNormalizedRichTextNode>[onlyChild];
          }
        }
        return <ComposerNormalizedRichTextNode>[paragraph];
      case 'ol':
      case 'ul':
        return <ComposerNormalizedRichTextNode>[
          _normalizeListElement(element, tagName),
        ];
      case 'hr':
        return <ComposerNormalizedRichTextNode>[_buildHrNode()];
      case 'details':
        return <ComposerNormalizedRichTextNode>[
          _normalizeDetailsElement(element),
        ];
      case 'video':
        return <ComposerNormalizedRichTextNode>[
          if (_normalizeVideoElement(element) case final videoNode?) videoNode,
        ];
      case 'a':
        return <ComposerNormalizedRichTextNode>[
          if (_normalizeStandaloneAnchorElement(element)
              case final standaloneAnchor?)
            standaloneAnchor
          else
            ..._normalizeBlockNodes(
              element.nodes,
              inheritedAlignment: inheritedAlignment,
            ),
        ];
      case 'li':
        return <ComposerNormalizedRichTextNode>[
          _normalizeListItemElement(element),
        ];
      default:
        return _normalizeBlockNodes(
          element.nodes,
          inheritedAlignment: inheritedAlignment,
        );
    }
  }

  ComposerNormalizedRichTextElementNode _normalizeListElement(
    html_dom.Element element,
    String tagName,
  ) {
    final children = <ComposerNormalizedRichTextNode>[];
    for (final child in element.nodes) {
      if (child is html_dom.Text && child.text.trim().isEmpty) {
        continue;
      }
      if (child is html_dom.Element && child.localName?.toLowerCase() == 'li') {
        children.add(_normalizeListItemElement(child));
      }
    }

    return ComposerNormalizedRichTextElementNode(
      tagName: tagName,
      attributes: <String, String>{
        'data-hupu-node': tagName,
        if (tagName == 'ol') ..._buildOrderedListAttributes(element),
      },
      children: children,
    );
  }

  Map<String, String> _buildOrderedListAttributes(html_dom.Element element) {
    final start = element.attributes['start']?.trim();
    if (start == null || start.isEmpty || start == '1') {
      return const <String, String>{};
    }
    return <String, String>{'start': start};
  }

  List<ComposerNormalizedRichTextNode>? _splitAnchorOnlyParagraph(
    ComposerNormalizedRichTextElementNode paragraph,
  ) {
    final segments = <List<ComposerNormalizedRichTextNode>>[];
    var currentSegment = <ComposerNormalizedRichTextNode>[];

    for (final child in paragraph.children) {
      final isBreak =
          child is ComposerNormalizedRichTextElementNode &&
          child.tagName == 'br';
      if (isBreak) {
        segments.add(currentSegment);
        currentSegment = <ComposerNormalizedRichTextNode>[];
        continue;
      }
      currentSegment.add(child);
    }
    segments.add(currentSegment);

    if (segments.length <= 1) {
      return null;
    }

    final normalizedSegments = <ComposerNormalizedRichTextNode>[];
    for (final segment in segments) {
      final meaningfulChildren = segment
          .where((child) {
            return child is! ComposerNormalizedRichTextTextNode ||
                child.text.trim().isNotEmpty;
          })
          .toList(growable: false);
      if (meaningfulChildren.length != 1) {
        return null;
      }

      final onlyChild = meaningfulChildren.single;
      if (onlyChild is! ComposerNormalizedRichTextElementNode ||
          onlyChild.tagName != 'a') {
        return null;
      }

      if (onlyChild.attributes['data-hupu-node'] == 'cardLink') {
        normalizedSegments.add(onlyChild);
      } else {
        normalizedSegments.add(
          ComposerNormalizedRichTextElementNode(
            tagName: 'p',
            children: <ComposerNormalizedRichTextNode>[onlyChild],
          ),
        );
      }
    }

    return normalizedSegments;
  }

  ComposerNormalizedRichTextElementNode _normalizeListItemElement(
    html_dom.Element element,
  ) {
    final children = <ComposerNormalizedRichTextNode>[];
    final inlineBuffer = <html_dom.Node>[];

    void flushInlineBuffer({required bool forceEmptyParagraph}) {
      final paragraph = _buildParagraphFromInlineNodes(
        inlineBuffer,
        forceEmptyParagraph: forceEmptyParagraph,
      );
      inlineBuffer.clear();
      if (paragraph != null) {
        children.add(paragraph);
      }
    }

    for (final node in element.nodes) {
      if (node is html_dom.Text && node.text.trim().isEmpty) {
        continue;
      }

      if (node is html_dom.Element) {
        if (_isImageNode(node)) {
          flushInlineBuffer(forceEmptyParagraph: false);
          final imageNode = _normalizeImageElement(node);
          if (imageNode != null) {
            children.add(imageNode);
          }
          continue;
        }

        if (_isVideoNode(node)) {
          flushInlineBuffer(forceEmptyParagraph: false);
          final videoNode = _normalizeVideoElement(node);
          if (videoNode != null) {
            children.add(videoNode);
          }
          continue;
        }

        final tagName = node.localName?.toLowerCase();
        if (tagName == 'ol' || tagName == 'ul') {
          flushInlineBuffer(forceEmptyParagraph: false);
          children.add(_normalizeListElement(node, tagName!));
          continue;
        }

        if (_isAlignmentWrapperNode(node) || _isGenericBlockWrapperNode(node)) {
          flushInlineBuffer(forceEmptyParagraph: false);
          children.addAll(
            _normalizeBlockNodes(
              node.nodes,
              inheritedAlignment: _extractAlignment(node),
            ),
          );
          continue;
        }

        if (_isBlockLikeNode(node) || _isTopLevelAnchorNode(node)) {
          flushInlineBuffer(forceEmptyParagraph: false);
          children.addAll(_normalizeBlockElement(node));
          continue;
        }
      }

      inlineBuffer.add(node);
    }

    flushInlineBuffer(forceEmptyParagraph: children.isEmpty);
    return ComposerNormalizedRichTextElementNode(
      tagName: 'li',
      children: children,
    );
  }

  ComposerNormalizedRichTextElementNode? _buildParagraphFromInlineNodes(
    List<html_dom.Node> nodes, {
    String tagName = 'p',
    String? alignment,
    required bool forceEmptyParagraph,
  }) {
    final inlineChildren = _normalizeInlineNodes(nodes);
    if (inlineChildren.isEmpty && !forceEmptyParagraph) {
      return null;
    }

    final effectiveChildren = _isSemanticallyEmptyInlineChildren(inlineChildren)
        ? const <ComposerNormalizedRichTextNode>[]
        : inlineChildren;
    final attributes = <String, String>{
      if (alignment != null && alignment.isNotEmpty)
        'style': 'text-align: $alignment',
    };
    return ComposerNormalizedRichTextElementNode(
      tagName: tagName,
      attributes: attributes,
      children: effectiveChildren,
    );
  }

  List<ComposerNormalizedRichTextNode> _normalizeInlineNodes(
    List<html_dom.Node> nodes, {
    _InlineMarks marks = const _InlineMarks(),
  }) {
    final leaves = _collectInlineLeaves(nodes, marks: marks);
    if (leaves.isEmpty) {
      return const <ComposerNormalizedRichTextNode>[];
    }

    final normalized = <ComposerNormalizedRichTextNode>[];
    _InlineMarks? currentMarks;
    var currentNodes = <ComposerNormalizedRichTextNode>[];

    void flushGroup() {
      if (currentMarks == null || currentNodes.isEmpty) {
        currentNodes = <ComposerNormalizedRichTextNode>[];
        return;
      }

      final marksForGroup = currentMarks;
      if (marksForGroup.isEmpty) {
        normalized.addAll(currentNodes);
      } else {
        normalized.add(_wrapInlineNodes(currentNodes, marksForGroup));
      }
      currentNodes = <ComposerNormalizedRichTextNode>[];
    }

    for (final leaf in leaves) {
      if (currentMarks != leaf.marks) {
        flushGroup();
        currentMarks = leaf.marks;
      }
      currentNodes.add(leaf.node);
    }
    flushGroup();

    return normalized;
  }

  List<_InlineLeaf> _collectInlineLeaves(
    List<html_dom.Node> nodes, {
    _InlineMarks marks = const _InlineMarks(),
  }) {
    final leaves = <_InlineLeaf>[];

    for (final node in nodes) {
      if (node is html_dom.Text) {
        if (node.text.isEmpty) {
          continue;
        }
        leaves.add(
          _InlineLeaf(
            node: ComposerNormalizedRichTextTextNode(node.text),
            marks: marks,
          ),
        );
        continue;
      }

      if (node is! html_dom.Element) {
        continue;
      }

      final tagName = node.localName?.toLowerCase();
      if (tagName == null || tagName.isEmpty) {
        continue;
      }

      if (tagName == 'br') {
        leaves.add(
          _InlineLeaf(
            node: ComposerNormalizedRichTextElementNode(tagName: 'br'),
            marks: marks,
          ),
        );
        continue;
      }

      if (_isImageNode(node)) {
        continue;
      }

      if (_isVideoNode(node)) {
        continue;
      }

      if ((_isAlignmentWrapperNode(node) || _isGenericBlockWrapperNode(node)) &&
          _hasDirectBlockChildren(node)) {
        continue;
      }

      leaves.addAll(
        _collectInlineLeaves(
          node.nodes,
          marks: marks.merge(
            bold: tagName == 'strong' || tagName == 'b',
            italic: tagName == 'em' || tagName == 'i',
            underline: tagName == 'u',
            strike: tagName == 's' || tagName == 'strike' || tagName == 'del',
            color: _extractInlineColor(node),
            backgroundColor: _extractInlineBackgroundColor(node),
            link: tagName == 'a' ? _extractLinkMark(node) : null,
          ),
        ),
      );
    }

    return leaves;
  }

  ComposerNormalizedRichTextNode _wrapInlineNodes(
    List<ComposerNormalizedRichTextNode> nodes,
    _InlineMarks marks,
  ) {
    List<ComposerNormalizedRichTextNode> current = nodes;

    if (marks.strike) {
      current = <ComposerNormalizedRichTextNode>[
        ComposerNormalizedRichTextElementNode(tagName: 's', children: current),
      ];
    }
    if (marks.underline) {
      current = <ComposerNormalizedRichTextNode>[
        ComposerNormalizedRichTextElementNode(tagName: 'u', children: current),
      ];
    }
    if (marks.italic) {
      current = <ComposerNormalizedRichTextNode>[
        ComposerNormalizedRichTextElementNode(tagName: 'em', children: current),
      ];
    }
    if (marks.bold) {
      current = <ComposerNormalizedRichTextNode>[
        ComposerNormalizedRichTextElementNode(
          tagName: 'strong',
          children: current,
        ),
      ];
    }

    final style = _buildInlineStyleAttribute(
      color: marks.color,
      backgroundColor: marks.backgroundColor,
    );
    if (style != null) {
      current = <ComposerNormalizedRichTextNode>[
        ComposerNormalizedRichTextElementNode(
          tagName: 'span',
          attributes: <String, String>{'style': style},
          children: current,
        ),
      ];
    }

    if (marks.link != null) {
      current = <ComposerNormalizedRichTextNode>[
        ComposerNormalizedRichTextElementNode(
          tagName: 'a',
          attributes: marks.link!.toHtmlAttributes(),
          children: current,
        ),
      ];
    }

    return current.single;
  }

  ComposerNormalizedRichTextElementNode _normalizeDetailsElement(
    html_dom.Element element,
  ) {
    final attributes = <String, String>{
      if (element.attributes.containsKey('open')) 'open': '',
    };
    final children = <ComposerNormalizedRichTextNode>[];

    final summary = element.children.firstWhere(
      (child) => child.localName?.toLowerCase() == 'summary',
      orElse: () => html_dom.Element.tag('summary'),
    );
    final summaryChildren = _normalizeInlineNodes(summary.nodes);
    children.add(
      ComposerNormalizedRichTextElementNode(
        tagName: 'summary',
        children: summaryChildren,
      ),
    );

    final bodyNodes = element.nodes
        .where(
          (node) =>
              node is! html_dom.Element ||
              node.localName?.toLowerCase() != 'summary',
        )
        .toList(growable: false);
    final bodyChildren = _normalizeBlockNodes(bodyNodes);
    if (bodyChildren.isEmpty) {
      children.add(ComposerNormalizedRichTextElementNode(tagName: 'p'));
    } else {
      children.addAll(bodyChildren);
    }

    return ComposerNormalizedRichTextElementNode(
      tagName: 'details',
      attributes: attributes,
      children: children,
    );
  }

  ComposerNormalizedRichTextElementNode? _normalizeStandaloneAnchorElement(
    html_dom.Element element,
  ) {
    final linkMark = _extractLinkMark(element);
    if (linkMark == null) {
      return null;
    }

    final children = _normalizeInlineNodes(element.nodes);
    if (children.isEmpty) {
      return null;
    }

    if (linkMark.type != ComposerLinkNodeType.cardLink) {
      return ComposerNormalizedRichTextElementNode(
        tagName: 'p',
        children: <ComposerNormalizedRichTextNode>[
          ComposerNormalizedRichTextElementNode(
            tagName: 'a',
            attributes: linkMark.toHtmlAttributes(),
            children: children,
          ),
        ],
      );
    }

    return ComposerNormalizedRichTextElementNode(
      tagName: 'a',
      attributes: linkMark.toHtmlAttributes(),
      children: children,
    );
  }

  ComposerNormalizedRichTextElementNode _buildHrNode() {
    return ComposerNormalizedRichTextElementNode(
      tagName: 'hr',
      attributes: const <String, String>{'data-hupu-node': 'hr'},
    );
  }

  ComposerNormalizedRichTextElementNode? _normalizeImageElement(
    html_dom.Element element,
  ) {
    final src = _extractImageSource(element);
    if (src == null || src.isEmpty) {
      return null;
    }

    return ComposerNormalizedRichTextElementNode(
      tagName: 'div',
      attributes: const <String, String>{'data-hupu-node': 'image'},
      children: <ComposerNormalizedRichTextNode>[
        ComposerNormalizedRichTextElementNode(
          tagName: 'img',
          attributes: <String, String>{'src': src},
        ),
      ],
    );
  }

  ComposerNormalizedRichTextElementNode? _normalizeVideoElement(
    html_dom.Element element,
  ) {
    final videoElement = element.localName?.toLowerCase() == 'video'
        ? element
        : element.querySelector('video');
    if (videoElement == null) {
      return null;
    }

    final src =
        videoElement.attributes['src']?.trim() ??
        videoElement.attributes['data-origin']?.trim() ??
        videoElement.querySelector('source')?.attributes['src']?.trim();
    if (src == null || src.isEmpty) {
      return null;
    }

    final poster =
        videoElement.attributes['poster']?.trim() ??
        videoElement.attributes['data-cover']?.trim();
    return ComposerNormalizedRichTextElementNode(
      tagName: 'video',
      attributes: <String, String>{
        'src': src,
        'controls': videoElement.attributes.containsKey('controls')
            ? videoElement.attributes['controls'] ?? ''
            : '',
        if (poster != null && poster.isNotEmpty) 'poster': poster,
        'data-hupu-node': 'video',
      },
    );
  }

  bool _isBlockLikeNode(html_dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    if (tagName == null || tagName.isEmpty) {
      return false;
    }

    return tagName == 'p' ||
        tagName == 'ol' ||
        tagName == 'ul' ||
        tagName == 'li' ||
        tagName == 'hr' ||
        tagName == 'video' ||
        tagName == 'details' ||
        tagName == 'blockquote' ||
        tagName == 'pre' ||
        tagName == 'table' ||
        RegExp(r'^h[1-6]$').hasMatch(tagName);
  }

  bool _isTopLevelAnchorNode(html_dom.Element element) {
    return element.localName?.toLowerCase() == 'a';
  }

  bool _isImageNode(html_dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    if (tagName == 'img') {
      return true;
    }
    return tagName == 'div' &&
        (element.attributes['data-hupu-node']?.trim() == 'image' ||
            element.classes.contains('slate-image'));
  }

  bool _isVideoNode(html_dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    if (tagName == 'video') {
      return true;
    }
    return tagName == 'div' &&
        (element.attributes['data-hupu-node']?.trim() == 'video' ||
            element.classes.contains('slate-video')) &&
        element.querySelector('video') != null;
  }

  bool _isAlignmentWrapperNode(html_dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    if (tagName != 'span' && tagName != 'div') {
      return false;
    }
    if (!_hasDirectBlockChildren(element)) {
      return false;
    }
    return (_extractAlignment(element) ?? '').isNotEmpty;
  }

  bool _isGenericBlockWrapperNode(html_dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    if (tagName != 'div' && tagName != 'span') {
      return false;
    }
    if (_isImageNode(element) || _isVideoNode(element)) {
      return false;
    }
    return _hasDirectBlockChildren(element);
  }

  bool _hasDirectBlockChildren(html_dom.Element element) {
    return element.nodes.any((node) {
      if (node is! html_dom.Element) {
        return false;
      }
      final tagName = node.localName?.toLowerCase();
      if (tagName == null || tagName.isEmpty) {
        return false;
      }
      return _isBlockLikeNode(node) ||
          _isImageNode(node) ||
          _isVideoNode(node) ||
          tagName == 'a' ||
          tagName == 'img' ||
          tagName == 'video';
    });
  }

  bool _isSkippableTopLevelWhitespace(html_dom.Node node) {
    return node is html_dom.Text && node.text.trim().isEmpty;
  }

  bool _isSemanticallyEmptyInlineChildren(
    List<ComposerNormalizedRichTextNode> children,
  ) {
    if (children.isEmpty) {
      return true;
    }
    return children.every((child) {
      if (child is ComposerNormalizedRichTextTextNode) {
        return child.text.trim().isEmpty;
      }
      if (child is ComposerNormalizedRichTextCommentNode) {
        return true;
      }
      return child is ComposerNormalizedRichTextElementNode &&
          child.tagName == 'br';
    });
  }

  List<ComposerNormalizedRichTextNode>
  _trimTrailingArtifactParagraphAfterDivider(
    List<ComposerNormalizedRichTextNode> nodes,
  ) {
    if (nodes.length < 2) {
      return nodes;
    }

    final lastNode = nodes.last;
    final previousNode = nodes[nodes.length - 2];
    if (previousNode is! ComposerNormalizedRichTextElementNode ||
        previousNode.tagName != 'hr') {
      return nodes;
    }
    if (lastNode is! ComposerNormalizedRichTextElementNode ||
        lastNode.tagName != 'p') {
      return nodes;
    }
    if (!_isSemanticallyEmptyInlineChildren(lastNode.children)) {
      return nodes;
    }

    return nodes.sublist(0, nodes.length - 1);
  }

  String? _extractAlignment(html_dom.Element element) {
    final styles = _parseStyleDeclarations(element.attributes['style']);
    final styleAlignment = styles['text-align'];
    if (styleAlignment != null && styleAlignment.trim().isNotEmpty) {
      return _normalizeAlignmentValue(styleAlignment);
    }

    final dataValue = element.attributes['data-value'];
    if (dataValue != null && dataValue.trim().isNotEmpty) {
      final normalizedDataValue = _normalizeAlignmentValue(dataValue);
      if (normalizedDataValue != null) {
        return normalizedDataValue;
      }
    }

    for (final cssClass in element.classes) {
      final normalizedClass = cssClass.trim().toLowerCase();
      if (normalizedClass.endsWith('-align-left') ||
          normalizedClass.endsWith('align-left')) {
        return 'left';
      }
      if (normalizedClass.endsWith('-align-center') ||
          normalizedClass.endsWith('align-center')) {
        return 'center';
      }
      if (normalizedClass.endsWith('-align-right') ||
          normalizedClass.endsWith('align-right')) {
        return 'right';
      }
      if (normalizedClass.endsWith('-align-justify') ||
          normalizedClass.endsWith('align-justify')) {
        return 'justify';
      }
    }

    return null;
  }

  String? _normalizeAlignmentValue(String value) {
    final normalized = value.trim().toLowerCase();
    switch (normalized) {
      case 'left':
      case 'center':
      case 'right':
      case 'justify':
        return normalized;
      case 'start':
        return 'left';
      case 'end':
        return 'right';
      default:
        return null;
    }
  }

  String? _extractInlineColor(html_dom.Element element) {
    final styles = _parseStyleDeclarations(element.attributes['style']);
    final fromStyle = _normalizeColorValue(styles['color']);
    if (fromStyle != null) {
      return fromStyle;
    }

    return _normalizeColorValue(
      element.attributes['data-color'] ?? element.attributes['data-value'],
    );
  }

  String? _extractInlineBackgroundColor(html_dom.Element element) {
    final styles = _parseStyleDeclarations(element.attributes['style']);
    return _normalizeBackgroundColorValue(styles['background-color']);
  }

  String? _extractImageSource(html_dom.Element element) {
    if (element.localName?.toLowerCase() == 'img') {
      final src = element.attributes['src']?.trim();
      return (src == null || src.isEmpty) ? null : src;
    }

    final imageElement = element.querySelector('img');
    final src = imageElement?.attributes['src']?.trim();
    return (src == null || src.isEmpty) ? null : src;
  }

  _NormalizedLinkMark? _extractLinkMark(html_dom.Element anchor) {
    final decodedHref = ComposerLinkTypeCodec.decodeHref(
      anchor.attributes['href'],
    );
    final href = decodedHref.href.trim();
    if (href.isEmpty) {
      return null;
    }

    final explicitType = anchor.attributes['data-hupu-node']?.trim();
    final dataType = anchor.attributes['data-type']?.trim().toLowerCase();
    final type = explicitType == 'cardLink' || dataType == 'card-link'
        ? ComposerLinkNodeType.cardLink
        : decodedHref.type;
    final rawTitle =
        anchor.attributes['title']?.trim() ??
        anchor.attributes['data-name']?.trim() ??
        '';
    final title = rawTitle.isEmpty ? anchor.text.trim() : rawTitle;
    final target = anchor.attributes['target']?.trim() ?? '_blank';

    return _NormalizedLinkMark(
      href: href,
      target: target.isEmpty ? '_blank' : target,
      title: title,
      type: type,
    );
  }

  String? _buildInlineStyleAttribute({String? color, String? backgroundColor}) {
    final declarations = <String>[];
    if (color != null && color.isNotEmpty) {
      declarations.add('color: $color');
    }
    if (backgroundColor != null && backgroundColor.isNotEmpty) {
      declarations.add('background-color: $backgroundColor');
    }
    if (declarations.isEmpty) {
      return null;
    }
    return declarations.join('; ');
  }

  Map<String, String> _parseStyleDeclarations(String? style) {
    final declarations = <String, String>{};
    if (style == null || style.trim().isEmpty) {
      return declarations;
    }

    for (final declaration in style.split(';')) {
      final separatorIndex = declaration.indexOf(':');
      if (separatorIndex <= 0) {
        continue;
      }
      final property = declaration
          .substring(0, separatorIndex)
          .trim()
          .toLowerCase();
      final value = declaration.substring(separatorIndex + 1).trim();
      if (property.isEmpty || value.isEmpty) {
        continue;
      }
      declarations[property] = value;
    }
    return declarations;
  }

  String? _normalizeColorValue(String? value) {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }

    final lower = normalized.toLowerCase();
    if (lower.startsWith('#')) {
      final hex = lower.substring(1);
      if (hex.length == 3) {
        final expanded =
            '#${hex.split('').map((char) => char * 2).join().toUpperCase()}';
        return expanded == '#000000' ? null : expanded;
      }
      if (hex.length == 6) {
        final normalizedHex = '#${hex.toUpperCase()}';
        return normalizedHex == '#000000' ? null : normalizedHex;
      }
      if (hex.length == 8) {
        final upperHex = hex.toUpperCase();
        if (upperHex == '000000FF' || upperHex == 'FF000000') {
          return null;
        }
        if (upperHex.endsWith('FF')) {
          final opaqueHex = '#${upperHex.substring(0, 6)}';
          return opaqueHex == '#000000' ? null : opaqueHex;
        }
        if (upperHex.startsWith('FF')) {
          final opaqueHex = '#${upperHex.substring(2)}';
          return opaqueHex == '#000000' ? null : opaqueHex;
        }
        if (upperHex.endsWith('00') || upperHex.startsWith('00')) {
          return null;
        }
        return '#$upperHex';
      }
      final normalizedHex = '#${hex.toUpperCase()}';
      if (normalizedHex == '#000000FF' || normalizedHex == '#FF000000') {
        return null;
      }
      if (normalizedHex == '#000000') {
        return null;
      }
      return normalizedHex;
    }

    if (lower == 'black' ||
        lower == '#000' ||
        lower == '#000000' ||
        lower == 'rgb(0,0,0)' ||
        lower == 'rgb(0, 0, 0)' ||
        lower == 'rgba(0,0,0,1)' ||
        lower == 'rgba(0, 0, 0, 1)') {
      return null;
    }

    return normalized;
  }

  String? _normalizeBackgroundColorValue(String? value) {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }

    final lower = normalized.toLowerCase();
    if (lower == 'transparent' ||
        lower == 'none' ||
        lower == 'inherit' ||
        lower == 'initial' ||
        lower == 'unset' ||
        lower == 'rgba(0,0,0,0)' ||
        lower == 'rgba(0, 0, 0, 0)') {
      return null;
    }

    if (lower.startsWith('#')) {
      final hex = lower.substring(1);
      if (hex.length == 3) {
        return '#${hex.split('').map((char) => char * 2).join().toUpperCase()}';
      }
      if (hex.length == 8) {
        final upperHex = hex.toUpperCase();
        if (upperHex.endsWith('FF')) {
          return '#${upperHex.substring(0, 6)}';
        }
        if (upperHex.startsWith('FF')) {
          return '#${upperHex.substring(2)}';
        }
        if (upperHex.endsWith('00') || upperHex.startsWith('00')) {
          return null;
        }
        return '#$upperHex';
      }
      return '#${hex.toUpperCase()}';
    }

    return normalized;
  }
}

class _ExportContext {
  final int detailsDepth;

  const _ExportContext({this.detailsDepth = 0});

  _ExportContext enterDetails() {
    return _ExportContext(detailsDepth: detailsDepth + 1);
  }
}

class _InlineLeaf {
  final ComposerNormalizedRichTextNode node;
  final _InlineMarks marks;

  const _InlineLeaf({required this.node, required this.marks});
}

class _InlineMarks {
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;
  final String? color;
  final String? backgroundColor;
  final _NormalizedLinkMark? link;

  const _InlineMarks({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.color,
    this.backgroundColor,
    this.link,
  });

  bool get isEmpty =>
      !bold &&
      !italic &&
      !underline &&
      !strike &&
      (color == null || color!.isEmpty) &&
      (backgroundColor == null || backgroundColor!.isEmpty) &&
      link == null;

  _InlineMarks merge({
    bool bold = false,
    bool italic = false,
    bool underline = false,
    bool strike = false,
    String? color,
    String? backgroundColor,
    _NormalizedLinkMark? link,
  }) {
    return _InlineMarks(
      bold: this.bold || bold,
      italic: this.italic || italic,
      underline: this.underline || underline,
      strike: this.strike || strike,
      color: color ?? this.color,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      link: link ?? this.link,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is _InlineMarks &&
        other.bold == bold &&
        other.italic == italic &&
        other.underline == underline &&
        other.strike == strike &&
        other.color == color &&
        other.backgroundColor == backgroundColor &&
        other.link == link;
  }

  @override
  int get hashCode => Object.hash(
    bold,
    italic,
    underline,
    strike,
    color,
    backgroundColor,
    link,
  );
}

class _NormalizedLinkMark {
  final String href;
  final String target;
  final String title;
  final ComposerLinkNodeType type;

  const _NormalizedLinkMark({
    required this.href,
    required this.target,
    required this.title,
    required this.type,
  });

  Map<String, String> toHtmlAttributes() {
    return <String, String>{
      'href': href,
      'target': target,
      if (title.isNotEmpty) 'title': title,
      'data-hupu-node': type == ComposerLinkNodeType.cardLink
          ? 'cardLink'
          : 'link',
    };
  }

  @override
  bool operator ==(Object other) {
    return other is _NormalizedLinkMark &&
        other.href == href &&
        other.target == target &&
        other.title == title &&
        other.type == type;
  }

  @override
  int get hashCode => Object.hash(href, target, title, type);
}
