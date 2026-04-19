import 'dart:math' as math;

import 'package:flutter/material.dart';

typedef BluefishShrinkableImageTapCallback =
    void Function(BuildContext context);

@immutable
class BluefishShrinkableImageLayout {
  final double renderedWidth;
  final double renderedHeight;
  final double displayWidth;
  final double displayHeight;
  final bool shouldShrink;

  const BluefishShrinkableImageLayout({
    required this.renderedWidth,
    required this.renderedHeight,
    required this.displayWidth,
    required this.displayHeight,
    required this.shouldShrink,
  });
}

BluefishShrinkableImageLayout computeBluefishShrinkableImageLayout({
  required Size intrinsicSize,
  required double availableWidth,
  required double shrinkTriggerWidthFactor,
  required double shrinkTargetWidthFactor,
  bool expanded = false,
}) {
  final effectiveAvailableWidth = availableWidth.isFinite && availableWidth > 0
      ? availableWidth
      : intrinsicSize.width;
  final widthScale = effectiveAvailableWidth < intrinsicSize.width
      ? effectiveAvailableWidth / intrinsicSize.width
      : 1.0;
  final renderedWidth = intrinsicSize.width * widthScale;
  final renderedHeight = intrinsicSize.height * widthScale;
  final renderedLongestEdge = math.max(renderedWidth, renderedHeight);
  final shrinkTriggerEdge = effectiveAvailableWidth * shrinkTriggerWidthFactor;
  final shrinkTargetEdge = effectiveAvailableWidth * shrinkTargetWidthFactor;
  final shouldShrink = !expanded && renderedLongestEdge > shrinkTriggerEdge;
  final targetLongestEdge = math.min(shrinkTargetEdge, renderedLongestEdge);
  final shrinkScale = shouldShrink && renderedLongestEdge > 0
      ? targetLongestEdge / renderedLongestEdge
      : 1.0;

  return BluefishShrinkableImageLayout(
    renderedWidth: renderedWidth,
    renderedHeight: renderedHeight,
    displayWidth: renderedWidth * shrinkScale,
    displayHeight: renderedHeight * shrinkScale,
    shouldShrink: shouldShrink,
  );
}

class BluefishShrinkableImage extends StatefulWidget {
  final Widget child;
  final ImageProvider<Object> imageProvider;
  final Size? fallbackIntrinsicSize;
  final double shrinkTriggerWidthFactor;
  final double shrinkTargetWidthFactor;
  final BluefishShrinkableImageTapCallback? onTapExpanded;

  const BluefishShrinkableImage({
    super.key,
    required this.child,
    required this.imageProvider,
    required this.shrinkTriggerWidthFactor,
    required this.shrinkTargetWidthFactor,
    this.fallbackIntrinsicSize,
    this.onTapExpanded,
  });

  @override
  State<BluefishShrinkableImage> createState() =>
      _BluefishShrinkableImageState();
}

class _BluefishShrinkableImageState extends State<BluefishShrinkableImage> {
  bool _expanded = false;
  ImageStream? _imageStream;
  ImageStreamListener? _imageStreamListener;
  Size? _resolvedIntrinsicSize;

  @override
  void initState() {
    super.initState();
    _resolvedIntrinsicSize = widget.fallbackIntrinsicSize;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _subscribeToImageStream();
  }

  @override
  void didUpdateWidget(covariant BluefishShrinkableImage oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.imageProvider != oldWidget.imageProvider) {
      _expanded = false;
      _resolvedIntrinsicSize = widget.fallbackIntrinsicSize;
      _subscribeToImageStream();
      return;
    }

    if (widget.fallbackIntrinsicSize != oldWidget.fallbackIntrinsicSize &&
        _resolvedIntrinsicSize == oldWidget.fallbackIntrinsicSize) {
      _resolvedIntrinsicSize = widget.fallbackIntrinsicSize;
    }
  }

  @override
  void dispose() {
    final imageStreamListener = _imageStreamListener;
    if (imageStreamListener != null) {
      _imageStream?.removeListener(imageStreamListener);
    }
    super.dispose();
  }

  void _subscribeToImageStream() {
    _imageStreamListener ??= ImageStreamListener((imageInfo, _) {
      final scale = imageInfo.scale > 0 ? imageInfo.scale : 1.0;
      final resolvedSize = Size(
        imageInfo.image.width / scale,
        imageInfo.image.height / scale,
      );
      if (!mounted || resolvedSize == _resolvedIntrinsicSize) {
        return;
      }

      setState(() {
        _resolvedIntrinsicSize = resolvedSize;
      });
    }, onError: (_, __) {});

    final nextStream = widget.imageProvider.resolve(
      createLocalImageConfiguration(context),
    );
    if (_imageStream?.key == nextStream.key) {
      return;
    }

    _imageStream?.removeListener(_imageStreamListener!);
    _imageStream = nextStream;
    nextStream.addListener(_imageStreamListener!);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final intrinsicSize =
            _resolvedIntrinsicSize ?? widget.fallbackIntrinsicSize;
        if (intrinsicSize == null ||
            !intrinsicSize.width.isFinite ||
            !intrinsicSize.height.isFinite ||
            intrinsicSize.width <= 0 ||
            intrinsicSize.height <= 0) {
          return _buildTapWrapper(
            context: context,
            child: widget.child,
            shouldShrink: false,
          );
        }

        final mediaQueryWidth = MediaQuery.maybeOf(context)?.size.width;
        final availableWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : mediaQueryWidth;
        final effectiveAvailableWidth =
            availableWidth != null &&
                availableWidth.isFinite &&
                availableWidth > 0
            ? availableWidth
            : intrinsicSize.width;
        final layout = computeBluefishShrinkableImageLayout(
          intrinsicSize: intrinsicSize,
          availableWidth: effectiveAvailableWidth,
          shrinkTriggerWidthFactor: widget.shrinkTriggerWidthFactor,
          shrinkTargetWidthFactor: widget.shrinkTargetWidthFactor,
          expanded: _expanded,
        );

        final naturalDisplay = SizedBox(
          width: layout.renderedWidth,
          height: layout.renderedHeight,
          child: widget.child,
        );

        Widget display = naturalDisplay;
        if (layout.shouldShrink) {
          display = Align(
            alignment: Alignment.centerLeft,
            child: _ShrunkImageNotice(
              width: layout.displayWidth,
              image: SizedBox(
                width: layout.displayWidth,
                height: layout.displayHeight,
                child: widget.child,
              ),
            ),
          );
        }

        return _buildTapWrapper(
          context: context,
          child: display,
          shouldShrink: layout.shouldShrink,
        );
      },
    );
  }

  Widget _buildTapWrapper({
    required BuildContext context,
    required Widget child,
    required bool shouldShrink,
  }) {
    final canHandleTap = shouldShrink || widget.onTapExpanded != null;
    if (!canHandleTap) {
      return child;
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _handleTap(context, shouldShrink: shouldShrink),
        child: child,
      ),
    );
  }

  void _handleTap(BuildContext context, {required bool shouldShrink}) {
    if (shouldShrink) {
      setState(() {
        _expanded = true;
      });
      return;
    }

    widget.onTapExpanded?.call(context);
  }
}

class _ShrunkImageNotice extends StatelessWidget {
  final double width;
  final Widget image;

  const _ShrunkImageNotice({required this.width, required this.image});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return SizedBox(
      key: const ValueKey('bluefish-shrunk-image-notice'),
      width: width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.9),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              image,
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  border: Border(
                    top: BorderSide(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.45),
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.open_in_full_rounded,
                        size: 16,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
