import 'dart:convert';

import 'package:bluefish/models/composer/composer_normalized_rich_text_document.dart';

class JsonV3ExportService {
  const JsonV3ExportService();

  Map<String, dynamic> exportDocumentMap(
    ComposerNormalizedRichTextDocument document,
  ) {
    return <String, dynamic>{
      'type': 'doc',
      'content': _exportBlockNodes(document.nodes),
    };
  }

  String exportDocumentJson(
    ComposerNormalizedRichTextDocument document, {
    bool pretty = false,
  }) {
    final documentMap = exportDocumentMap(document);
    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(documentMap);
    }
    return jsonEncode(documentMap);
  }

  List<Map<String, dynamic>> _exportBlockNodes(
    Iterable<ComposerNormalizedRichTextNode> nodes,
  ) {
    final exported = <Map<String, dynamic>>[];
    for (final node in nodes) {
      exported.addAll(_exportBlockNode(node));
    }
    return exported;
  }

  List<Map<String, dynamic>> _exportBlockNode(
    ComposerNormalizedRichTextNode node,
  ) {
    if (node is ComposerNormalizedRichTextCommentNode) {
      return const <Map<String, dynamic>>[];
    }

    if (node is ComposerNormalizedVoteNode) {
      return <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'vote',
          'attrs': <String, dynamic>{
            'voteId': node.voteId,
            'limit': node.limit,
            'title': node.title,
            'type': node.type,
            'choices': node.choices,
            'data-hupu-data': null,
          },
        },
      ];
    }

    if (node is ComposerNormalizedDiceNode) {
      return <Map<String, dynamic>>[
        _buildParagraphNode(
          content: <Map<String, dynamic>>[
            _buildTextNode(node.data.toProtocolString()),
          ],
        ),
      ];
    }

    if (node is ComposerNormalizedRichTextTextNode) {
      if (node.text.trim().isEmpty) {
        return const <Map<String, dynamic>>[];
      }
      return <Map<String, dynamic>>[
        _buildParagraphNode(
          content: <Map<String, dynamic>>[_buildTextNode(node.text)],
        ),
      ];
    }

    if (node is! ComposerNormalizedRichTextElementNode) {
      return const <Map<String, dynamic>>[];
    }

    final imageSource = _extractImageSource(node);
    if (imageSource != null) {
      return <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'image',
          'attrs': <String, dynamic>{'src': imageSource},
        },
      ];
    }

    final videoAttrs = _extractVideoAttrs(node);
    if (videoAttrs != null) {
      return <Map<String, dynamic>>[
        <String, dynamic>{'type': 'video', 'attrs': videoAttrs},
      ];
    }

    final tagName = node.tagName.toLowerCase();
    switch (tagName) {
      case 'p':
        return <Map<String, dynamic>>[_exportParagraphNode(node)];
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        return <Map<String, dynamic>>[
          _exportHeadingNode(node, level: int.parse(tagName.substring(1))),
        ];
      case 'ol':
        return <Map<String, dynamic>>[_exportOrderedListNode(node)];
      case 'ul':
        return <Map<String, dynamic>>[_exportUnorderedListNode(node)];
      case 'li':
        return <Map<String, dynamic>>[_exportListItemNode(node)];
      case 'hr':
        return <Map<String, dynamic>>[
          <String, dynamic>{'type': 'hr'},
        ];
      case 'a':
        final linkNode = _buildLinkNode(node);
        if (linkNode == null) {
          return _exportBlockNodes(node.children);
        }
        if (linkNode['type'] == 'cardLink') {
          return <Map<String, dynamic>>[linkNode];
        }
        return <Map<String, dynamic>>[
          _buildParagraphNode(content: <Map<String, dynamic>>[linkNode]),
        ];
      case 'details':
        return <Map<String, dynamic>>[_exportDetailsNode(node)];
      default:
        final nestedBlocks = _exportBlockNodes(node.children);
        if (nestedBlocks.isNotEmpty) {
          return nestedBlocks;
        }

        final inlineContent = _exportInlineNodes(node.children);
        if (inlineContent.isEmpty) {
          return const <Map<String, dynamic>>[];
        }
        return <Map<String, dynamic>>[
          _buildParagraphNode(content: inlineContent),
        ];
    }
  }

  Map<String, dynamic> _exportParagraphNode(
    ComposerNormalizedRichTextElementNode element,
  ) {
    return _buildParagraphNode(
      textAlign: _extractTextAlign(element.attributes['style']),
      content: _exportInlineNodes(element.children),
    );
  }

  Map<String, dynamic> _exportHeadingNode(
    ComposerNormalizedRichTextElementNode element, {
    required int level,
  }) {
    final node = <String, dynamic>{
      'type': 'heading',
      'attrs': <String, dynamic>{
        'textAlign': _extractTextAlign(element.attributes['style']),
        'level': level,
      },
    };

    final content = _exportInlineNodes(element.children);
    if (content.isNotEmpty) {
      node['content'] = content;
    }
    return node;
  }

  Map<String, dynamic> _exportOrderedListNode(
    ComposerNormalizedRichTextElementNode element,
  ) {
    final startValue = int.tryParse(element.attributes['start']?.trim() ?? '');
    return <String, dynamic>{
      'type': 'ol',
      'attrs': <String, dynamic>{'start': startValue ?? 1},
      'content': _exportListChildren(element.children),
    };
  }

  Map<String, dynamic> _exportUnorderedListNode(
    ComposerNormalizedRichTextElementNode element,
  ) {
    return <String, dynamic>{
      'type': 'ul',
      'content': _exportListChildren(element.children),
    };
  }

  List<Map<String, dynamic>> _exportListChildren(
    Iterable<ComposerNormalizedRichTextNode> children,
  ) {
    final exported = <Map<String, dynamic>>[];
    for (final child in children) {
      if (child case final ComposerNormalizedRichTextElementNode element
          when element.tagName == 'li') {
        exported.add(_exportListItemNode(element));
      }
    }
    return exported;
  }

  Map<String, dynamic> _exportListItemNode(
    ComposerNormalizedRichTextElementNode element,
  ) {
    final content = _exportBlockNodes(element.children);
    return <String, dynamic>{
      'type': 'li',
      'content': content.isEmpty
          ? <Map<String, dynamic>>[_buildParagraphNode()]
          : content,
    };
  }

  Map<String, dynamic> _exportDetailsNode(
    ComposerNormalizedRichTextElementNode element,
  ) {
    final summary = element.children
        .whereType<ComposerNormalizedRichTextElementNode>()
        .firstWhere(
          (child) => child.tagName == 'summary',
          orElse: () =>
              ComposerNormalizedRichTextElementNode(tagName: 'summary'),
        );
    final bodyChildren = element.children
        .where(
          (child) =>
              child is! ComposerNormalizedRichTextElementNode ||
              child.tagName != 'summary',
        )
        .toList(growable: false);
    final content = _exportBlockNodes(bodyChildren);

    final node = <String, dynamic>{
      'type': 'details',
      'attrs': <String, dynamic>{
        'summary': _extractPlainText(summary.children).trim(),
        'open': element.attributes.containsKey('open'),
      },
    };
    if (content.isNotEmpty) {
      node['content'] = content;
    }
    return node;
  }

  List<Map<String, dynamic>> _exportInlineNodes(
    Iterable<ComposerNormalizedRichTextNode> nodes, {
    List<_JsonV3Mark> marks = const <_JsonV3Mark>[],
  }) {
    final exported = <Map<String, dynamic>>[];
    for (final node in nodes) {
      exported.addAll(_exportInlineNode(node, marks: marks));
    }
    return _mergeAdjacentTextNodes(exported);
  }

  List<Map<String, dynamic>> _exportInlineNode(
    ComposerNormalizedRichTextNode node, {
    required List<_JsonV3Mark> marks,
  }) {
    if (node is ComposerNormalizedRichTextCommentNode) {
      return const <Map<String, dynamic>>[];
    }

    if (node is ComposerNormalizedRichTextTextNode) {
      if (node.text.isEmpty) {
        return const <Map<String, dynamic>>[];
      }
      return <Map<String, dynamic>>[_buildTextNode(node.text, marks: marks)];
    }

    if (node is! ComposerNormalizedRichTextElementNode) {
      return const <Map<String, dynamic>>[];
    }

    switch (node.tagName) {
      case 'br':
        return <Map<String, dynamic>>[
          <String, dynamic>{'type': 'hardBreak'},
        ];
      case 'strong':
        return _exportInlineNodes(
          node.children,
          marks: <_JsonV3Mark>[
            ...marks,
            const _JsonV3Mark(type: 'bold'),
          ],
        );
      case 'em':
        return _exportInlineNodes(
          node.children,
          marks: <_JsonV3Mark>[
            ...marks,
            const _JsonV3Mark(type: 'italic'),
          ],
        );
      case 'u':
        return _exportInlineNodes(
          node.children,
          marks: <_JsonV3Mark>[
            ...marks,
            const _JsonV3Mark(type: 'underline'),
          ],
        );
      case 's':
        return _exportInlineNodes(
          node.children,
          marks: <_JsonV3Mark>[
            ...marks,
            const _JsonV3Mark(type: 'strike'),
          ],
        );
      case 'span':
        final textStyleMark = _buildTextStyleMark(node);
        return _exportInlineNodes(
          node.children,
          marks: textStyleMark == null
              ? marks
              : <_JsonV3Mark>[...marks, textStyleMark],
        );
      case 'a':
        final linkNode = _buildLinkNode(node);
        if (linkNode != null) {
          return <Map<String, dynamic>>[linkNode];
        }
        return _exportInlineNodes(node.children, marks: marks);
      default:
        return _exportInlineNodes(node.children, marks: marks);
    }
  }

  Map<String, dynamic> _buildParagraphNode({
    String textAlign = '',
    List<Map<String, dynamic>> content = const <Map<String, dynamic>>[],
  }) {
    final node = <String, dynamic>{
      'type': 'paragraph',
      'attrs': <String, dynamic>{'textAlign': textAlign},
    };
    if (content.isNotEmpty) {
      node['content'] = content;
    }
    return node;
  }

  Map<String, dynamic> _buildTextNode(
    String text, {
    List<_JsonV3Mark> marks = const <_JsonV3Mark>[],
  }) {
    return <String, dynamic>{
      'type': 'text',
      if (marks.isNotEmpty)
        'marks': marks.map((mark) => mark.toJson()).toList(growable: false),
      'text': text,
    };
  }

  Map<String, dynamic>? _buildLinkNode(
    ComposerNormalizedRichTextElementNode element,
  ) {
    final href = element.attributes['href']?.trim() ?? '';
    if (href.isEmpty) {
      return null;
    }

    final dataNode = element.attributes['data-hupu-node']?.trim();
    final type = dataNode == 'cardLink' ? 'cardLink' : 'link';
    final title =
        element.attributes['title']?.trim() ??
        _extractPlainText(element.children).trim();

    return <String, dynamic>{
      'type': type,
      'attrs': <String, dynamic>{
        'href': href,
        'target': (element.attributes['target']?.trim().isNotEmpty ?? false)
            ? element.attributes['target']!.trim()
            : '_blank',
        'title': title,
      },
    };
  }

  _JsonV3Mark? _buildTextStyleMark(
    ComposerNormalizedRichTextElementNode element,
  ) {
    final declarations = _parseStyleDeclarations(element.attributes['style']);
    final fontColor = declarations['color']?.trim();
    final backgroundColor = declarations['background-color']?.trim();
    if ((fontColor == null || fontColor.isEmpty) &&
        (backgroundColor == null || backgroundColor.isEmpty)) {
      return null;
    }

    return _JsonV3Mark(
      type: 'textStyle',
      attrs: <String, dynamic>{
        'fontColor': (fontColor == null || fontColor.isEmpty)
            ? null
            : fontColor,
        'backgroundColor': (backgroundColor == null || backgroundColor.isEmpty)
            ? null
            : backgroundColor,
      },
    );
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

  List<Map<String, dynamic>> _mergeAdjacentTextNodes(
    List<Map<String, dynamic>> nodes,
  ) {
    if (nodes.length <= 1) {
      return nodes;
    }

    final merged = <Map<String, dynamic>>[];
    for (final node in nodes) {
      if (merged.isEmpty ||
          node['type'] != 'text' ||
          merged.last['type'] != 'text' ||
          !_sameMarks(merged.last['marks'], node['marks'])) {
        merged.add(node);
        continue;
      }

      final last = Map<String, dynamic>.from(merged.removeLast());
      last['text'] = '${last['text'] ?? ''}${node['text'] ?? ''}';
      merged.add(last);
    }
    return merged;
  }

  bool _sameMarks(Object? left, Object? right) {
    return jsonEncode(left) == jsonEncode(right);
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

  Map<String, dynamic>? _extractVideoAttrs(
    ComposerNormalizedRichTextElementNode element,
  ) {
    if (element.tagName == 'video') {
      final src = element.attributes['src']?.trim();
      if (src == null || src.isEmpty) {
        return null;
      }

      final poster = element.attributes['poster']?.trim();
      return <String, dynamic>{
        'src': src,
        'controls': element.attributes['controls'] ?? '',
        if (poster != null && poster.isNotEmpty) 'poster': poster,
      };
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

      return _extractVideoAttrs(child);
    }

    return null;
  }
}

class _JsonV3Mark {
  final String type;
  final Map<String, dynamic>? attrs;

  const _JsonV3Mark({required this.type, this.attrs});

  Map<String, dynamic> toJson() {
    return <String, dynamic>{'type': type, if (attrs != null) 'attrs': attrs};
  }
}
