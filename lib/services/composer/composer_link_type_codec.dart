enum ComposerLinkNodeType { link, cardLink }

const String _cardLinkHrefSuffix = '#__bluefish_card_link__';

class ComposerLinkTypeCodec {
  const ComposerLinkTypeCodec._();

  static ({String href, ComposerLinkNodeType type}) decodeHref(String? href) {
    final normalizedHref = (href ?? '').trim();
    if (normalizedHref.isEmpty) {
      return (href: '', type: ComposerLinkNodeType.link);
    }

    final isCardLink = normalizedHref.endsWith(_cardLinkHrefSuffix);
    return (
      href: _stripCardLinkMarker(normalizedHref),
      type: isCardLink
          ? ComposerLinkNodeType.cardLink
          : ComposerLinkNodeType.link,
    );
  }

  static String encodeHref(String href, ComposerLinkNodeType type) {
    final normalizedHref = _stripCardLinkMarker(href.trim());
    if (normalizedHref.isEmpty) {
      return normalizedHref;
    }

    if (type == ComposerLinkNodeType.cardLink) {
      return '$normalizedHref$_cardLinkHrefSuffix';
    }

    return normalizedHref;
  }

  static bool isCardLinkHref(String? href) {
    final normalizedHref = (href ?? '').trim();
    if (normalizedHref.isEmpty) {
      return false;
    }

    return normalizedHref.endsWith(_cardLinkHrefSuffix);
  }

  static String stripCardLinkMarker(String? href) {
    final normalizedHref = (href ?? '').trim();
    if (normalizedHref.isEmpty) {
      return '';
    }

    return _stripCardLinkMarker(normalizedHref);
  }

  static String _stripCardLinkMarker(String href) {
    var output = href;
    while (output.endsWith(_cardLinkHrefSuffix)) {
      output = output.substring(0, output.length - _cardLinkHrefSuffix.length);
    }
    return output;
  }
}
