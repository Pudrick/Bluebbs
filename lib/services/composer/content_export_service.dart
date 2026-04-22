import 'package:bluefish/models/composer/composer_normalized_rich_text_document.dart';

enum VoteContentExportMode { threadBbcode, replySpan }

class ContentExportService {
  const ContentExportService();

  String exportDocument(
    ComposerNormalizedRichTextDocument document, {
    String blockSeparator = '',
    bool mergeAdjacentParagraphs = false,
    VoteContentExportMode voteMode = VoteContentExportMode.threadBbcode,
  }) {
    return _exportBlockSequence(
      document.nodes,
      blockSeparator,
      mergeAdjacentParagraphs: mergeAdjacentParagraphs,
      voteMode: voteMode,
    );
  }

  String _exportBlockNode(
    ComposerNormalizedRichTextNode node, {
    required String blockSeparator,
    required bool mergeAdjacentParagraphs,
    required VoteContentExportMode voteMode,
  }) {
    if (node is ComposerNormalizedRichTextCommentNode) {
      return '';
    }

    if (node is ComposerNormalizedVoteNode) {
      return _exportVote(node, voteMode: voteMode);
    }

    if (node is ComposerNormalizedDiceNode) {
      return node.data.toProtocolString();
    }

    if (node is ComposerNormalizedRichTextTextNode) {
      if (node.text.trim().isEmpty) {
        return '';
      }
      return '<p>${_escapeHtmlText(node.text)}</p>';
    }

    if (node is! ComposerNormalizedRichTextElementNode) {
      return '';
    }

    final imageSource = _extractImageSource(node);
    if (imageSource != null) {
      return _exportImage(imageSource);
    }

    final videoData = _extractVideoData(node);
    if (videoData != null) {
      return _exportVideo(videoData.$1, poster: videoData.$2);
    }

    switch (node.tagName) {
      case 'p':
        return _exportParagraph(node);
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        return _exportHeading(node);
      case 'ol':
      case 'ul':
        return _exportList(
          node,
          blockSeparator: blockSeparator,
          mergeAdjacentParagraphs: mergeAdjacentParagraphs,
          voteMode: voteMode,
        );
      case 'li':
        return _exportListItem(
          node,
          blockSeparator: blockSeparator,
          mergeAdjacentParagraphs: mergeAdjacentParagraphs,
          voteMode: voteMode,
        );
      case 'hr':
        return '<div class="slate-divider slate-hr"><hr style="background-color:#D9D9D9;height:1px;border:none" /></div>';
      case 'a':
        return _exportTopLevelAnchor(node);
      case 'details':
        return _exportDetails(
          node,
          blockSeparator: blockSeparator,
          mergeAdjacentParagraphs: mergeAdjacentParagraphs,
          voteMode: voteMode,
        );
      default:
        final nestedBlocks = _exportBlockSequence(
          node.children,
          blockSeparator,
          mergeAdjacentParagraphs: mergeAdjacentParagraphs,
          voteMode: voteMode,
        );
        if (nestedBlocks.isNotEmpty) {
          return nestedBlocks;
        }
        final inlineHtml = _exportInlineNodes(node.children);
        if (inlineHtml.isEmpty) {
          return '';
        }
        return '<p>$inlineHtml</p>';
    }
  }

  String _exportParagraph(ComposerNormalizedRichTextElementNode element) {
    final innerHtml = _exportInlineNodes(element.children);
    final paragraphHtml = '<p>$innerHtml</p>';
    return _wrapWithAlignment(
      paragraphHtml,
      _extractTextAlign(element.attributes['style']),
    );
  }

  String _exportHeading(ComposerNormalizedRichTextElementNode element) {
    final level = int.tryParse(element.tagName.substring(1)) ?? 1;
    final headingMeta = _headingPresentation(level);
    final innerHtml = _exportInlineNodes(element.children);
    final headingHtml =
        '<${element.tagName}${headingMeta.attributeHtml}>$innerHtml</${element.tagName}>';
    return _wrapWithAlignment(
      headingHtml,
      _extractTextAlign(element.attributes['style']),
    );
  }

  String _exportList(
    ComposerNormalizedRichTextElementNode element, {
    required String blockSeparator,
    required bool mergeAdjacentParagraphs,
    required VoteContentExportMode voteMode,
  }) {
    final childrenHtml = _exportBlockSequence(
      element.children,
      blockSeparator,
      mergeAdjacentParagraphs: mergeAdjacentParagraphs,
      voteMode: voteMode,
      blockExporter: (child) => _exportListChild(
        child,
        blockSeparator: blockSeparator,
        mergeAdjacentParagraphs: mergeAdjacentParagraphs,
        voteMode: voteMode,
      ),
    );
    final className = element.tagName == 'ol' ? 'slate-ol' : 'slate-ul';
    return '<${element.tagName} class="$className">$childrenHtml</${element.tagName}>';
  }

  String _exportListChild(
    ComposerNormalizedRichTextNode child, {
    required String blockSeparator,
    required bool mergeAdjacentParagraphs,
    required VoteContentExportMode voteMode,
  }) {
    if (child is ComposerNormalizedRichTextCommentNode) {
      return '';
    }

    if (child is ComposerNormalizedRichTextElementNode &&
        child.tagName == 'li') {
      return _exportListItem(
        child,
        blockSeparator: blockSeparator,
        mergeAdjacentParagraphs: mergeAdjacentParagraphs,
        voteMode: voteMode,
      );
    }

    return _exportBlockNode(
      child,
      blockSeparator: blockSeparator,
      mergeAdjacentParagraphs: mergeAdjacentParagraphs,
      voteMode: voteMode,
    );
  }

  String _exportListItem(
    ComposerNormalizedRichTextElementNode element, {
    required String blockSeparator,
    required bool mergeAdjacentParagraphs,
    required VoteContentExportMode voteMode,
  }) {
    final childrenHtml = _exportBlockSequence(
      element.children,
      blockSeparator,
      mergeAdjacentParagraphs: mergeAdjacentParagraphs,
      voteMode: voteMode,
    );
    return '<li class="slate-li">${childrenHtml.isEmpty ? '<p></p>' : childrenHtml}</li>';
  }

  String _exportTopLevelAnchor(ComposerNormalizedRichTextElementNode element) {
    final anchorFragments = _exportAnchor(element);
    if (anchorFragments.isEmpty) {
      return '';
    }
    final anchorHtml = anchorFragments
        .map((fragment) => fragment.toHtml())
        .join();

    final linkType = element.attributes['data-hupu-node']?.trim();
    if (linkType == 'cardLink') {
      return anchorHtml;
    }
    return '<p>$anchorHtml</p>';
  }

  String _exportDetails(
    ComposerNormalizedRichTextElementNode element, {
    required String blockSeparator,
    required bool mergeAdjacentParagraphs,
    required VoteContentExportMode voteMode,
  }) {
    final summary = element.children
        .whereType<ComposerNormalizedRichTextElementNode>()
        .firstWhere(
          (child) => child.tagName == 'summary',
          orElse: () =>
              ComposerNormalizedRichTextElementNode(tagName: 'summary'),
        );
    final bodyHtml = _exportBlockSequence(
      element.children.where(
        (child) =>
            child is! ComposerNormalizedRichTextElementNode ||
            child.tagName != 'summary',
      ),
      blockSeparator,
      mergeAdjacentParagraphs: mergeAdjacentParagraphs,
      voteMode: voteMode,
    );
    final openAttribute = element.attributes.containsKey('open') ? ' open' : '';
    return '<details$openAttribute><summary>${_exportInlineNodes(summary.children)}</summary>${bodyHtml.isEmpty ? '<p></p>' : bodyHtml}</details>';
  }

  String _exportImage(String sourceUrl) {
    final escapedSourceUrl = _escapeHtmlAttributeValue(sourceUrl);
    return '<div class="slate-image" style="margin:0 auto"><img data-origin="$escapedSourceUrl" src="$escapedSourceUrl" /></div>';
  }

  String _exportVideo(String sourceUrl, {String? poster}) {
    final escapedSourceUrl = _escapeHtmlAttributeValue(sourceUrl);
    final escapedPoster = poster == null || poster.isEmpty
        ? null
        : _escapeHtmlAttributeValue(poster);
    final coverAttribute = escapedPoster == null
        ? ''
        : ' data-cover="$escapedPoster"';
    return '<div class="slate-video" style="margin:0 auto"><video data-origin="$escapedSourceUrl"$coverAttribute src="$escapedSourceUrl"></video></div>';
  }

  String _exportVote(
    ComposerNormalizedVoteNode vote, {
    required VoteContentExportMode voteMode,
  }) {
    return switch (voteMode) {
      VoteContentExportMode.threadBbcode =>
        '<p>[vote]${vote.voteId}[/vote]</p>',
      VoteContentExportMode.replySpan =>
        '<span data-type="vote" data-vote-id="${_escapeHtmlAttributeValue('${vote.voteId}')}"></span>',
    };
  }

  String _exportInlineNodes(Iterable<ComposerNormalizedRichTextNode> nodes) {
    return _mergeInlineFragments(
      nodes.expand(_exportInlineNode).toList(growable: false),
    ).map((fragment) => fragment.toHtml()).join();
  }

  List<_ContentInlineFragment> _exportInlineNode(
    ComposerNormalizedRichTextNode node,
  ) {
    if (node is ComposerNormalizedRichTextCommentNode) {
      return const <_ContentInlineFragment>[];
    }

    if (node is ComposerNormalizedRichTextTextNode) {
      return <_ContentInlineFragment>[
        _ContentInlineFragment.raw(_escapeHtmlText(node.text)),
      ];
    }

    if (node is! ComposerNormalizedRichTextElementNode) {
      return const <_ContentInlineFragment>[];
    }

    switch (node.tagName) {
      case 'br':
        return <_ContentInlineFragment>[
          const _ContentInlineFragment.raw('<br>'),
        ];
      case 'strong':
        return _wrapInlineMark(
          children: node.children,
          dataType: 'bold',
          className: 'slate-bold',
          style: 'font-weight:bolder',
        );
      case 'em':
        return _wrapInlineMark(
          children: node.children,
          dataType: 'italic',
          className: 'slate-italic',
          style: 'font-style:italic',
        );
      case 'u':
        return _wrapInlineMark(
          children: node.children,
          dataType: 'underline',
          className: 'slate-underline',
          style: 'text-decoration:underline',
        );
      case 's':
        return _wrapInlineMark(
          children: node.children,
          dataType: 'strikethrough',
          className: 'slate-strikethrough',
          style: 'text-decoration:line-through',
        );
      case 'span':
        return _exportStyledSpan(node);
      case 'a':
        return _exportAnchor(node);
      default:
        return _mergeInlineFragments(
          node.children.expand(_exportInlineNode).toList(growable: false),
        );
    }
  }

  List<_ContentInlineFragment> _exportStyledSpan(
    ComposerNormalizedRichTextElementNode element,
  ) {
    final declarations = _parseStyleDeclarations(element.attributes['style']);
    final childFragments = _mergeInlineFragments(
      element.children.expand(_exportInlineNode).toList(growable: false),
    );
    if (childFragments.isEmpty) {
      return const <_ContentInlineFragment>[];
    }

    var output = childFragments;
    final backgroundColor = declarations['background-color']?.trim();
    if (backgroundColor != null && backgroundColor.isNotEmpty) {
      output = <_ContentInlineFragment>[
        _ContentInlineFragment.wrapper(
          tagName: 'span',
          attributes: <String, String>{
            'data-type': 'background-color',
            'data-value': backgroundColor,
            'style': 'background-color:$backgroundColor;',
            'class': 'slate-backgroundColor',
            'data-background-color': backgroundColor,
          },
          children: output,
        ),
      ];
    }

    final color = declarations['color']?.trim();
    if (color != null && color.isNotEmpty) {
      output = <_ContentInlineFragment>[
        _ContentInlineFragment.wrapper(
          tagName: 'span',
          attributes: <String, String>{
            'data-type': 'color',
            'data-value': color,
            'style': 'color:$color;',
            'class': 'slate-fontColor',
            'data-color': color,
          },
          children: output,
        ),
      ];
    }

    return output;
  }

  List<_ContentInlineFragment> _exportAnchor(
    ComposerNormalizedRichTextElementNode element,
  ) {
    final href = element.attributes['href']?.trim() ?? '';
    if (href.isEmpty) {
      return _mergeInlineFragments(
        element.children.expand(_exportInlineNode).toList(growable: false),
      );
    }

    final innerHtml = _exportInlineNodes(element.children);
    final title =
        element.attributes['title']?.trim() ??
        _extractPlainText(element.children).trim();
    final dataType = element.attributes['data-hupu-node']?.trim() == 'cardLink'
        ? 'card-link'
        : 'link';
    final target = element.attributes['target']?.trim();

    return <_ContentInlineFragment>[
      _ContentInlineFragment.raw(
        '<a data-type="$dataType" data-name="${_escapeHtmlAttributeValue(title)}"${target == null || target.isEmpty ? '' : ' target="${_escapeHtmlAttributeValue(target)}"'} href="${_escapeHtmlAttributeValue(href)}">$innerHtml</a>',
      ),
    ];
  }

  List<_ContentInlineFragment> _wrapInlineMark({
    required Iterable<ComposerNormalizedRichTextNode> children,
    required String dataType,
    required String className,
    required String style,
  }) {
    final childFragments = _mergeInlineFragments(
      children.expand(_exportInlineNode).toList(growable: false),
    );
    if (childFragments.isEmpty) {
      return const <_ContentInlineFragment>[];
    }
    return <_ContentInlineFragment>[
      _ContentInlineFragment.wrapper(
        tagName: 'span',
        attributes: <String, String>{
          'data-type': dataType,
          'style': style,
          'class': className,
        },
        children: childFragments,
      ),
    ];
  }

  String _wrapWithAlignment(String blockHtml, String textAlign) {
    if (textAlign.isEmpty) {
      return blockHtml;
    }

    final dataType = textAlign == 'right' ? 'text-right' : 'text-align';
    return '<span data-type="$dataType" data-value="${_escapeHtmlAttributeValue(textAlign)}" class="slate-align-$textAlign" style="text-align:$textAlign">$blockHtml</span>';
  }

  String _extractTextAlign(String? style) {
    final align = _parseStyleDeclarations(style)['text-align']?.trim();
    return align == null || align.isEmpty ? '' : align;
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

  String _extractPlainText(Iterable<ComposerNormalizedRichTextNode> nodes) {
    final buffer = StringBuffer();
    for (final node in nodes) {
      if (node is ComposerNormalizedRichTextTextNode) {
        buffer.write(node.text);
        continue;
      }

      if (node is ComposerNormalizedRichTextCommentNode) {
        continue;
      }

      if (node is! ComposerNormalizedRichTextElementNode) {
        continue;
      }

      if (node.tagName == 'br') {
        buffer.write('\n');
        continue;
      }

      buffer.write(_extractPlainText(node.children));
    }
    return buffer.toString();
  }

  String? _extractImageSource(ComposerNormalizedRichTextElementNode element) {
    if (element.tagName == 'img') {
      final src = element.attributes['src']?.trim();
      return (src == null || src.isEmpty) ? null : src;
    }

    if (element.tagName != 'div' ||
        element.attributes['data-hupu-node']?.trim() != 'image') {
      return null;
    }

    for (final child in element.children) {
      if (child is! ComposerNormalizedRichTextElementNode ||
          child.tagName != 'img') {
        continue;
      }

      final src = child.attributes['src']?.trim();
      if (src != null && src.isNotEmpty) {
        return src;
      }
    }

    return null;
  }

  (String, String?)? _extractVideoData(
    ComposerNormalizedRichTextElementNode element,
  ) {
    if (element.tagName == 'video') {
      final src = element.attributes['src']?.trim();
      if (src == null || src.isEmpty) {
        return null;
      }
      final poster = element.attributes['poster']?.trim();
      return (src, poster == null || poster.isEmpty ? null : poster);
    }

    if (element.tagName != 'div' ||
        element.attributes['data-hupu-node']?.trim() != 'video') {
      return null;
    }

    for (final child in element.children) {
      if (child is! ComposerNormalizedRichTextElementNode ||
          child.tagName != 'video') {
        continue;
      }

      return _extractVideoData(child);
    }

    return null;
  }

  _HeadingPresentation _headingPresentation(int level) {
    switch (level) {
      case 1:
        return const _HeadingPresentation(
          attributeHtml:
              ' class="slate-h1" style="font-weight:bolder;margin-top:28px;margin-bottom:0;font-size:20px"',
        );
      case 2:
        return const _HeadingPresentation(
          attributeHtml:
              ' class="slate-h2" style="font-weight:bold;margin-top:20px;margin-bottom:0;font-size:18px"',
        );
      default:
        return const _HeadingPresentation();
    }
  }
}

String _exportBlockSequence(
  Iterable<ComposerNormalizedRichTextNode> nodes,
  String blockSeparator, {
  required bool mergeAdjacentParagraphs,
  required VoteContentExportMode voteMode,
  String Function(ComposerNormalizedRichTextNode node)? blockExporter,
}) {
  final exportNode =
      blockExporter ??
      (ComposerNormalizedRichTextNode node) =>
          _ContentExportServiceProxy.instance._exportBlockNodeProxy(
            node,
            blockSeparator: blockSeparator,
            mergeAdjacentParagraphs: mergeAdjacentParagraphs,
            voteMode: voteMode,
          );

  final effectiveNodes = mergeAdjacentParagraphs
      ? _mergeAdjacentParagraphNodes(nodes)
      : nodes.toList(growable: false);
  return _joinBlockHtml(effectiveNodes.map(exportNode), blockSeparator);
}

String _joinBlockHtml(Iterable<String> fragments, String blockSeparator) {
  return fragments
      .where((fragment) => fragment.isNotEmpty)
      .join(blockSeparator);
}

List<ComposerNormalizedRichTextNode> _mergeAdjacentParagraphNodes(
  Iterable<ComposerNormalizedRichTextNode> nodes,
) {
  final merged = <ComposerNormalizedRichTextNode>[];
  ComposerNormalizedRichTextElementNode? bufferedParagraph;

  void flushBufferedParagraph() {
    if (bufferedParagraph == null) {
      return;
    }
    merged.add(bufferedParagraph!);
    bufferedParagraph = null;
  }

  for (final node in nodes) {
    if (node is! ComposerNormalizedRichTextElementNode || node.tagName != 'p') {
      flushBufferedParagraph();
      merged.add(node);
      continue;
    }

    if (bufferedParagraph == null) {
      bufferedParagraph = node;
      continue;
    }

    if (!_stringMapEquals(bufferedParagraph!.attributes, node.attributes)) {
      flushBufferedParagraph();
      bufferedParagraph = node;
      continue;
    }

    bufferedParagraph = ComposerNormalizedRichTextElementNode(
      tagName: 'p',
      attributes: bufferedParagraph!.attributes,
      children: <ComposerNormalizedRichTextNode>[
        ...bufferedParagraph!.children,
        const ComposerNormalizedRichTextTextNode('\n'),
        ...node.children,
      ],
    );
  }

  flushBufferedParagraph();
  return merged;
}

bool _stringMapEquals(Map<String, String> left, Map<String, String> right) {
  if (identical(left, right)) {
    return true;
  }
  if (left.length != right.length) {
    return false;
  }

  for (final entry in left.entries) {
    if (right[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}

class _ContentExportServiceProxy extends ContentExportService {
  static const _ContentExportServiceProxy instance =
      _ContentExportServiceProxy();

  const _ContentExportServiceProxy();

  String _exportBlockNodeProxy(
    ComposerNormalizedRichTextNode node, {
    required String blockSeparator,
    required bool mergeAdjacentParagraphs,
    required VoteContentExportMode voteMode,
  }) {
    return _exportBlockNode(
      node,
      blockSeparator: blockSeparator,
      mergeAdjacentParagraphs: mergeAdjacentParagraphs,
      voteMode: voteMode,
    );
  }
}

List<_ContentInlineFragment> _mergeInlineFragments(
  List<_ContentInlineFragment> fragments,
) {
  if (fragments.isEmpty) {
    return const <_ContentInlineFragment>[];
  }

  final merged = <_ContentInlineFragment>[];
  for (final fragment in fragments) {
    if (merged.isEmpty) {
      merged.add(fragment);
      continue;
    }

    final previous = merged.last;
    if (!previous.canMergeWith(fragment)) {
      merged.add(fragment);
      continue;
    }

    merged[merged.length - 1] = previous.mergedWith(fragment);
  }
  return merged;
}

class _HeadingPresentation {
  final String attributeHtml;

  const _HeadingPresentation({this.attributeHtml = ''});
}

class _ContentInlineFragment {
  final String? rawHtml;
  final String? tagName;
  final Map<String, String> attributes;
  final List<_ContentInlineFragment> children;

  const _ContentInlineFragment.raw(this.rawHtml)
    : tagName = null,
      attributes = const <String, String>{},
      children = const <_ContentInlineFragment>[];

  const _ContentInlineFragment.wrapper({
    required this.tagName,
    required this.attributes,
    required this.children,
  }) : rawHtml = null;

  bool get isWrapper => tagName != null;

  bool canMergeWith(_ContentInlineFragment other) {
    return isWrapper &&
        other.isWrapper &&
        tagName == other.tagName &&
        _sameStringMap(attributes, other.attributes);
  }

  _ContentInlineFragment mergedWith(_ContentInlineFragment other) {
    return _ContentInlineFragment.wrapper(
      tagName: tagName!,
      attributes: attributes,
      children: _mergeInlineFragments(<_ContentInlineFragment>[
        ...children,
        ...other.children,
      ]),
    );
  }

  String toHtml() {
    if (!isWrapper) {
      return rawHtml ?? '';
    }

    final attributeHtml = attributes.entries
        .map(
          (entry) =>
              ' ${entry.key}="${_escapeHtmlAttributeValue(entry.value)}"',
        )
        .join();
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

bool _sameStringMap(Map<String, String> left, Map<String, String> right) {
  if (identical(left, right)) {
    return true;
  }
  if (left.length != right.length) {
    return false;
  }
  for (final entry in left.entries) {
    if (right[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}
