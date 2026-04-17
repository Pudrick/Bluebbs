import 'package:bluefish/models/composer/composer_normalized_rich_text_document.dart';

class ContentExportService {
  const ContentExportService();

  String exportDocument(ComposerNormalizedRichTextDocument document) {
    return document.nodes.map(_exportBlockNode).join();
  }

  String _exportBlockNode(ComposerNormalizedRichTextNode node) {
    if (node is ComposerNormalizedRichTextCommentNode) {
      return '';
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
        return _exportList(node);
      case 'li':
        return _exportListItem(node);
      case 'hr':
        return '<div class="slate-divider slate-hr"><hr style="background-color:#D9D9D9;height:1px;border:none" /></div>';
      case 'a':
        return _exportTopLevelAnchor(node);
      case 'details':
        return _exportDetails(node);
      default:
        final nestedBlocks = node.children.map(_exportBlockNode).join();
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

  String _exportList(ComposerNormalizedRichTextElementNode element) {
    final className = element.tagName == 'ol' ? 'slate-ol' : 'slate-ul';
    final childrenHtml = element.children.map(_exportListChild).join();
    return '<${element.tagName} class="$className">$childrenHtml</${element.tagName}>';
  }

  String _exportListChild(ComposerNormalizedRichTextNode child) {
    if (child is ComposerNormalizedRichTextCommentNode) {
      return '';
    }

    if (child is ComposerNormalizedRichTextElementNode &&
        child.tagName == 'li') {
      return _exportListItem(child);
    }

    return _exportBlockNode(child);
  }

  String _exportListItem(ComposerNormalizedRichTextElementNode element) {
    final childrenHtml = element.children.map(_exportBlockNode).join();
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

  String _exportDetails(ComposerNormalizedRichTextElementNode element) {
    final summary = element.children
        .whereType<ComposerNormalizedRichTextElementNode>()
        .firstWhere(
          (child) => child.tagName == 'summary',
          orElse: () =>
              ComposerNormalizedRichTextElementNode(tagName: 'summary'),
        );
    final bodyHtml = element.children
        .where(
          (child) =>
              child is! ComposerNormalizedRichTextElementNode ||
              child.tagName != 'summary',
        )
        .map(_exportBlockNode)
        .join();
    final openAttribute = element.attributes.containsKey('open') ? ' open' : '';
    return '<details$openAttribute><summary>${_exportInlineNodes(summary.children)}</summary>${bodyHtml.isEmpty ? '<p></p>' : bodyHtml}</details>';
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
