import 'dart:async';

import 'package:bluefish/models/app_settings.dart';
import 'package:bluefish/models/composer/quill_embed_models.dart';
import 'package:bluefish/router/app_link_handler.dart';
import 'package:bluefish/router/app_routes.dart';
import 'package:bluefish/widgets/html/card_link_widget.dart';
import 'package:bluefish/viewModels/app_settings_view_model.dart';
import 'package:bluefish/widgets/html/bluefish_html_widget_factory.dart';
import 'package:bluefish/widgets/html/dice/dice_widget.dart';
import 'package:bluefish/widgets/html/vote/vote_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html/flutter_widget_from_html.dart' as fwfh;
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:provider/provider.dart';

class BluefishHtmlWidget extends StatelessWidget {
  final String html;
  final TextStyle? textStyle;
  final bool enableImageGallery;
  final String? imageHeroScope;

  const BluefishHtmlWidget(
    this.html, {
    super.key,
    this.textStyle,
    this.enableImageGallery = false,
    this.imageHeroScope,
  });

  @override
  Widget build(BuildContext context) {
    final settings = context.select<AppSettingsViewModel?, AppSettings?>(
      (vm) => vm?.settings,
    );
    final imageShrinkTriggerWidthFactor =
        settings?.imageShrinkTriggerWidthFactor ??
        AppSettings.defaultImageShrinkTriggerWidthFactor;
    final imageShrinkTargetWidthFactor =
        settings?.imageShrinkTargetWidthFactor ??
        AppSettings.defaultImageShrinkTargetWidthFactor;
    final dicePreparedHtml = _restoreDiceElementsHtml(html);
    final galleryData = enableImageGallery
        ? _prepareImageGalleryHtml(dicePreparedHtml)
        : const _PreparedImageGalleryHtml(
            html: null,
            imageUrls: <String>[],
            saveImageUrls: null,
            heroTags: null,
          );
    final renderedHtml = galleryData.html ?? dicePreparedHtml;

    return SelectionArea(
      child: fwfh.HtmlWidget(
        renderedHtml,
        textStyle: textStyle,
        onTapUrl: (url) => _handleUrlTap(context, url),
        factoryBuilder: () => BluefishHtmlWidgetFactory(
          imageShrinkTriggerWidthFactor: imageShrinkTriggerWidthFactor,
          imageShrinkTargetWidthFactor: imageShrinkTargetWidthFactor,
          onTapImageAtIndex: enableImageGallery
              ? (context, galleryIndex) => _openPhotoGallery(
                  context,
                  imageUrls: galleryData.imageUrls,
                  saveImageUrls: galleryData.saveImageUrls,
                  heroTags: galleryData.heroTags,
                  initialIndex: galleryIndex,
                )
              : null,
        ),
        customWidgetBuilder: _buildCustomWidget,
      ),
    );
  }

  Widget? _buildCustomWidget(dom.Element element) {
    if (_isCardLinkElement(element)) {
      final cardLinkData = _buildCardLinkData(element);
      if (!cardLinkData.hasContent) {
        return null;
      }

      return Builder(
        builder: (context) => HtmlCardLinkWidget(
          data: cardLinkData,
          onTap: () {
            unawaited(_handleUrlTap(context, cardLinkData.normalizedHref));
          },
        ),
      );
    }

    if (element.localName == bluefishDiceProtocolTagName) {
      final diceData = BluefishDiceEmbedData.tryFromProtocolAttributes(
        Map<String, String>.from(element.attributes),
      );
      if (diceData != null && diceData.hasRolledResults) {
        return DiceWidget(data: diceData);
      }
      return Text(element.outerHtml);
    }

    if (element.localName == 'span' &&
        element.attributes['data-type'] == 'vote') {
      final voteId = int.tryParse(element.attributes['data-vote-id'] ?? '');
      if (voteId != null) {
        return VoteWidget(voteId: voteId);
      }
    }

    return null;
  }

  Future<bool> _handleUrlTap(BuildContext context, String url) async {
    final handled = await handleSupportedAppLinkTap(context, url);
    if (handled) {
      return true;
    }

    return fwfh.WidgetFactory().onTapUrl(url);
  }

  bool _isCardLinkElement(dom.Element element) {
    if (element.localName != 'a') {
      return false;
    }

    final normalizedNodeType = element.attributes['data-hupu-node']
        ?.trim()
        .toLowerCase();
    if (normalizedNodeType == 'cardlink') {
      return true;
    }

    final normalizedDataType = element.attributes['data-type']
        ?.trim()
        .toLowerCase();
    return normalizedDataType == 'card-link';
  }

  BluefishCardLinkEmbedData _buildCardLinkData(dom.Element element) {
    final href = element.attributes['href']?.trim() ?? '';
    final title =
        element.attributes['data-name']?.trim() ??
        element.attributes['title']?.trim() ??
        element.text.trim();
    final target = element.attributes['target']?.trim() ?? '_blank';

    return BluefishCardLinkEmbedData(title: title, href: href, target: target);
  }

  _PreparedImageGalleryHtml _prepareImageGalleryHtml(String sourceHtml) {
    final fragment = html_parser.parseFragment(sourceHtml);
    final imageUrls = <String>[];
    final saveImageUrls = <String>[];
    final imageHeroScope = this.imageHeroScope;
    final heroTags = imageHeroScope == null ? null : <Object>[];

    for (final element in fragment.querySelectorAll('img')) {
      final normalizedUrl = _normalizeImageUrl(element.attributes['src']);
      if (normalizedUrl == null) {
        continue;
      }

      final galleryIndex = imageUrls.length;
      imageUrls.add(normalizedUrl);
      saveImageUrls.add(_resolveSaveImageUrl(element, normalizedUrl));
      element.attributes[bluefishGalleryIndexAttribute] = galleryIndex
          .toString();

      if (imageHeroScope != null) {
        final heroTag = '$imageHeroScope:image:$galleryIndex';
        element.attributes[bluefishHeroTagAttribute] = heroTag;
        heroTags!.add(heroTag);
      }
    }

    if (imageUrls.isEmpty) {
      return const _PreparedImageGalleryHtml(
        html: null,
        imageUrls: <String>[],
        saveImageUrls: null,
        heroTags: null,
      );
    }

    return _PreparedImageGalleryHtml(
      html: fragment.outerHtml,
      imageUrls: List.unmodifiable(imageUrls),
      saveImageUrls: List.unmodifiable(saveImageUrls),
      heroTags: heroTags == null ? null : List.unmodifiable(heroTags),
    );
  }

  String? _normalizeImageUrl(String? rawUrl) {
    final trimmed = rawUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }

    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }

    return trimmed;
  }

  String _resolveSaveImageUrl(dom.Element element, String fallbackUrl) {
    for (final attributeName in _preferredOriginalImageAttributes) {
      final normalizedUrl = _normalizeImageUrl(
        element.attributes[attributeName],
      );
      if (normalizedUrl != null) {
        return normalizedUrl;
      }
    }

    return _stripAliyunImageProcessQuery(fallbackUrl) ?? fallbackUrl;
  }

  String? _stripAliyunImageProcessQuery(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) {
      return null;
    }

    final retainedEntries = <MapEntry<String, String>>[];
    var removedProcessQuery = false;
    for (final entry in uri.queryParametersAll.entries) {
      if (entry.key.toLowerCase() == 'x-oss-process') {
        removedProcessQuery = true;
        continue;
      }
      for (final value in entry.value) {
        retainedEntries.add(MapEntry(entry.key, value));
      }
    }

    if (!removedProcessQuery) {
      return null;
    }

    final nextQuery = retainedEntries.isEmpty
        ? null
        : retainedEntries
              .map(
                (entry) =>
                    '${Uri.encodeQueryComponent(entry.key)}='
                    '${Uri.encodeQueryComponent(entry.value)}',
              )
              .join('&');
    return uri.replace(query: nextQuery).toString();
  }

  void _openPhotoGallery(
    BuildContext context, {
    required List<String> imageUrls,
    required List<String>? saveImageUrls,
    required List<Object>? heroTags,
    required int initialIndex,
  }) {
    if (imageUrls.isEmpty ||
        initialIndex < 0 ||
        initialIndex >= imageUrls.length) {
      return;
    }

    context.pushPhotoGallery(
      imageUrls: imageUrls,
      saveImageUrls: saveImageUrls,
      heroTags: heroTags,
      initialIndex: initialIndex,
    );
  }
}

class _PreparedImageGalleryHtml {
  final String? html;
  final List<String> imageUrls;
  final List<String>? saveImageUrls;
  final List<Object>? heroTags;

  const _PreparedImageGalleryHtml({
    required this.html,
    required this.imageUrls,
    required this.saveImageUrls,
    required this.heroTags,
  });
}

const List<String> _preferredOriginalImageAttributes = <String>[
  'data-origin',
  'data-original',
  'data-original-src',
  'data-origin-src',
  'data-gif-src',
  'data-actualsrc',
];

final RegExp _escapedDiceProtocolPattern = RegExp(
  r'<[\s\uFEFF]*dice'
  r'[\s\u00A0\uFEFF]+version[\s\u00A0\uFEFF]*=[\s\u00A0\uFEFF]*"([^"]+)"'
  r'[\s\u00A0\uFEFF]+count[\s\u00A0\uFEFF]*=[\s\u00A0\uFEFF]*"([^"]+)"'
  r'[\s\u00A0\uFEFF]+faces[\s\u00A0\uFEFF]*=[\s\u00A0\uFEFF]*"([^"]+)"'
  r'(?:[\s\u00A0\uFEFF]+results[\s\u00A0\uFEFF]*=[\s\u00A0\uFEFF]*"([^"]+)")?'
  r'(?:[\s\u00A0\uFEFF]+sum[\s\u00A0\uFEFF]*=[\s\u00A0\uFEFF]*"([^"]+)")?'
  r'[\s\u00A0\uFEFF]*>'
  r'[\s\u00A0\uFEFF]*'
  r'<\/[\s\uFEFF]*dice[\s\uFEFF]*>',
  caseSensitive: false,
);

String _restoreDiceElementsHtml(String sourceHtml) {
  if (!sourceHtml.contains('dice') && !sourceHtml.contains('&lt;dice')) {
    return sourceHtml;
  }

  final fragment = html_parser.parseFragment(sourceHtml);
  final textNodes = <dom.Text>[];

  void collectTextNodes(Iterable<dom.Node> nodes) {
    for (final node in nodes) {
      if (node is dom.Text) {
        textNodes.add(node);
        continue;
      }
      collectTextNodes(node.nodes);
    }
  }

  collectTextNodes(fragment.nodes.toList(growable: false));

  var hasMutations = false;
  for (final textNode in textNodes) {
    hasMutations = _replaceEscapedDiceTextNode(textNode) || hasMutations;
  }

  return hasMutations ? fragment.outerHtml : sourceHtml;
}

bool _replaceEscapedDiceTextNode(dom.Text textNode) {
  final parent = textNode.parent;
  if (parent == null) {
    return false;
  }

  final rawText = textNode.text;
  final matches = _escapedDiceProtocolPattern
      .allMatches(rawText)
      .toList(growable: false);
  if (matches.isEmpty) {
    return false;
  }

  final replacementNodes = <dom.Node>[];
  var cursor = 0;
  for (final match in matches) {
    if (match.start > cursor) {
      replacementNodes.add(dom.Text(rawText.substring(cursor, match.start)));
    }

    final diceData = _diceDataFromEscapedProtocolMatch(match);
    if (diceData == null) {
      replacementNodes.add(dom.Text(rawText.substring(match.start, match.end)));
    } else {
      replacementNodes.add(_buildDiceElement(diceData));
    }
    cursor = match.end;
  }

  if (cursor < rawText.length) {
    replacementNodes.add(dom.Text(rawText.substring(cursor)));
  }

  final index = parent.nodes.indexOf(textNode);
  if (index < 0) {
    return false;
  }

  parent.nodes.removeAt(index);
  parent.nodes.insertAll(index, replacementNodes);
  return true;
}

BluefishDiceEmbedData? _diceDataFromEscapedProtocolMatch(RegExpMatch match) {
  final attributes = <String, String>{
    'version': match.group(1)?.trim() ?? '',
    'count': match.group(2)?.trim() ?? '',
    'faces': match.group(3)?.trim() ?? '',
    if (match.group(4)?.trim().isNotEmpty == true)
      'results': match.group(4)!.trim(),
    if (match.group(5)?.trim().isNotEmpty == true)
      'sum': match.group(5)!.trim(),
  };
  return BluefishDiceEmbedData.tryFromProtocolAttributes(attributes);
}

dom.Element _buildDiceElement(BluefishDiceEmbedData data) {
  final element = dom.Element.tag(bluefishDiceProtocolTagName);
  element.attributes.addAll(data.toProtocolAttributes());
  return element;
}
