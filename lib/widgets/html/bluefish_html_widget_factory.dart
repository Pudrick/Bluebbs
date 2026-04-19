import 'package:bluefish/models/app_settings.dart';
import 'package:bluefish/widgets/common/bluefish_shrinkable_image.dart';
import 'package:bluefish/widgets/html/details/bluefish_details_build_op.dart';
import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html/flutter_widget_from_html.dart' as fwfh;

const bluefishGalleryIndexAttribute = 'data-bluefish-gallery-index';
const bluefishHeroTagAttribute = 'data-bluefish-hero-tag';

typedef BluefishHtmlImageTapCallback =
    void Function(BuildContext context, int galleryIndex);

class BluefishHtmlWidgetFactory extends fwfh.WidgetFactory {
  static final RegExp _imageSizeInUrlPattern = RegExp(
    r'[_/](?:o_)?w_(\d+)_h_(\d+)(?:_|$)',
    caseSensitive: false,
  );

  fwfh.BuildOp? _detailsBuildOp;
  final BluefishHtmlImageTapCallback? _onTapImageAtIndex;
  final bool _enableImageShrink;
  final double _imageShrinkTriggerWidthFactor;
  final double _imageShrinkTargetWidthFactor;

  BluefishHtmlWidgetFactory({
    BluefishHtmlImageTapCallback? onTapImageAtIndex,
    bool enableImageShrink = true,
    double? imageShrinkTriggerWidthFactor,
    double? imageShrinkTargetWidthFactor,
  }) : _onTapImageAtIndex = onTapImageAtIndex,
       _enableImageShrink = enableImageShrink,
       _imageShrinkTriggerWidthFactor =
           AppSettings.normalizeImageShrinkTriggerWidthFactor(
             imageShrinkTriggerWidthFactor ??
                 AppSettings.defaultImageShrinkTriggerWidthFactor,
           ),
       _imageShrinkTargetWidthFactor =
           AppSettings.normalizeImageShrinkTargetWidthFactor(
             imageShrinkTargetWidthFactor ??
                 AppSettings.defaultImageShrinkTargetWidthFactor,
           );

  @override
  void parse(fwfh.BuildTree meta) {
    if (meta.element.localName == BluefishDetailsBuildOp.tagName) {
      meta.register(_detailsBuildOp ??= BluefishDetailsBuildOp(this).buildOp);
      return;
    }

    super.parse(meta);
  }

  @override
  Widget? onLoadingBuilder(
    BuildContext context,
    fwfh.BuildTree tree, [
    double? loadingProgress,
    dynamic data,
  ]) {
    final isImage = data is fwfh.ImageSource || tree.element.localName == 'img';
    if (isImage) {
      // Avoid centered loading placeholder to keep image position stable.
      return const SizedBox.shrink();
    }

    return super.onLoadingBuilder(context, tree, loadingProgress, data);
  }

  @override
  Widget? buildImage(fwfh.BuildTree tree, fwfh.ImageMetadata data) {
    final src = data.sources.isNotEmpty ? data.sources.first : null;
    if (src == null) {
      return null;
    }

    final builtImage = super.buildImageWidget(tree, src);
    if (builtImage == null) {
      return null;
    }
    Widget built = builtImage;

    final heroTag = tree.element.attributes[bluefishHeroTagAttribute];
    if (heroTag != null && heroTag.isNotEmpty) {
      built = Hero(tag: heroTag, child: built);
    }

    final title = data.title;
    if (title != null) {
      built = buildTooltip(tree, built, title) ?? built;
    }

    final intrinsicSize = _intrinsicSizeFromSource(src);
    if (intrinsicSize != null) {
      built =
          buildAspectRatio(
            tree,
            built,
            intrinsicSize.width / intrinsicSize.height,
          ) ??
          built;
    }

    final galleryIndex = int.tryParse(
      tree.element.attributes[bluefishGalleryIndexAttribute] ?? '',
    );
    final onTapImageAtIndex = _onTapImageAtIndex;
    if (!_enableImageShrink) {
      return _wrapWithImageTap(
        child: built,
        galleryIndex: galleryIndex,
        onTapImageAtIndex: onTapImageAtIndex,
      );
    }

    final imageProvider = _imageProviderForSource(src.url);
    if (imageProvider == null) {
      return _wrapWithImageTap(
        child: built,
        galleryIndex: galleryIndex,
        onTapImageAtIndex: onTapImageAtIndex,
      );
    }

    return BluefishShrinkableImage(
      imageProvider: imageProvider,
      fallbackIntrinsicSize: intrinsicSize ?? _intrinsicSizeFromUrl(src.url),
      shrinkTriggerWidthFactor: _imageShrinkTriggerWidthFactor,
      shrinkTargetWidthFactor: _imageShrinkTargetWidthFactor,
      onTapExpanded: galleryIndex == null || onTapImageAtIndex == null
          ? null
          : (context) => onTapImageAtIndex(context, galleryIndex),
      child: built,
    );
  }

  ImageProvider<Object>? _imageProviderForSource(String url) {
    if (url.startsWith('asset:')) {
      return imageProviderFromAsset(url);
    }
    if (url.startsWith('data:image/')) {
      return imageProviderFromDataUri(url);
    }
    if (url.startsWith('file:')) {
      return imageProviderFromFileUri(url);
    }

    return imageProviderFromNetwork(url);
  }

  Size? _intrinsicSizeFromSource(fwfh.ImageSource src) {
    final width = src.width;
    final height = src.height;
    if (!_isPositiveFinite(width) || !_isPositiveFinite(height)) {
      return null;
    }

    return Size(width!, height!);
  }

  Size? _intrinsicSizeFromUrl(String rawUrl) {
    final url = rawUrl.trim();
    if (url.isEmpty) {
      return null;
    }

    final match = _imageSizeInUrlPattern.firstMatch(url);
    if (match == null) {
      return null;
    }

    final width = double.tryParse(match.group(1) ?? '');
    final height = double.tryParse(match.group(2) ?? '');
    if (!_isPositiveFinite(width) || !_isPositiveFinite(height)) {
      return null;
    }

    return Size(width!, height!);
  }

  bool _isPositiveFinite(double? value) {
    return value != null && value.isFinite && value > 0;
  }

  Widget _wrapWithImageTap({
    required Widget child,
    required int? galleryIndex,
    required BluefishHtmlImageTapCallback? onTapImageAtIndex,
  }) {
    if (galleryIndex == null || onTapImageAtIndex == null) {
      return child;
    }

    return Builder(
      builder: (context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => onTapImageAtIndex(context, galleryIndex),
          child: child,
        ),
      ),
    );
  }
}
