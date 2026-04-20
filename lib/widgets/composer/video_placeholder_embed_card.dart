import 'dart:io' as io;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../../models/app_settings.dart';
import '../../models/composer/composer_attachment.dart';
import '../../models/composer/quill_embed_models.dart';
import '../../viewModels/app_settings_view_model.dart';
import '../common/bluefish_shrinkable_image.dart';
import 'composer_image_preview_provider.dart';

class VideoPlaceholderEmbedCard extends StatelessWidget {
  final BluefishVideoPlaceholderEmbedData data;
  final ComposerAttachment? attachment;
  final bool readOnly;
  final VoidCallback? onRemove;

  const VideoPlaceholderEmbedCard({
    super.key,
    required this.data,
    required this.attachment,
    required this.readOnly,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<AppSettingsViewModel?>(context)?.settings;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final shrinkTriggerWidthFactor =
        settings?.imageShrinkTriggerWidthFactor ??
        AppSettings.defaultImageShrinkTriggerWidthFactor;
    final shrinkTargetWidthFactor =
        settings?.imageShrinkTargetWidthFactor ??
        AppSettings.defaultImageShrinkTargetWidthFactor;
    final statusLabel = switch (attachment?.uploadState) {
      ComposerUploadState.uploading =>
        '上传中 ${((attachment?.progress ?? 0) * 100).round()}%',
      ComposerUploadState.failed => '上传失败',
      ComposerUploadState.uploaded => '已就绪',
      _ => null,
    };
    final statusTone = switch (attachment?.uploadState) {
      ComposerUploadState.failed => colorScheme.errorContainer,
      ComposerUploadState.uploaded => colorScheme.secondaryContainer,
      _ => colorScheme.surface.withValues(alpha: 0.88),
    };
    final statusTextColor = switch (attachment?.uploadState) {
      ComposerUploadState.failed => colorScheme.onErrorContainer,
      ComposerUploadState.uploaded => colorScheme.onSecondaryContainer,
      _ => colorScheme.onSurface,
    };
    final errorMessage = attachment?.errorMessage?.trim();
    final hasErrorMessage = errorMessage != null && errorMessage.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 120),
                color: colorScheme.surfaceContainerLow,
                child: _ComposerVideoPreview(
                  data: data,
                  attachment: attachment,
                  label: data.label,
                  shrinkTriggerWidthFactor: shrinkTriggerWidthFactor,
                  shrinkTargetWidthFactor: shrinkTargetWidthFactor,
                ),
              ),
            ),
            if (statusLabel != null)
              Positioned(
                top: 10,
                left: 10,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: statusTone,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Text(
                      statusLabel,
                      style: textTheme.labelSmall?.copyWith(
                        color: statusTextColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            if (!readOnly && onRemove != null)
              Positioned(
                top: 10,
                right: 10,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colorScheme.surface.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: IconButton(
                    onPressed: onRemove,
                    tooltip: '移除视频',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  ),
                ),
              ),
          ],
        ),
        if (hasErrorMessage) ...[
          const SizedBox(height: 12),
          Text(
            errorMessage,
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.error,
              height: 1.45,
            ),
          ),
        ],
      ],
    );
  }
}

class _ComposerVideoPreview extends StatelessWidget {
  final BluefishVideoPlaceholderEmbedData data;
  final ComposerAttachment? attachment;
  final String label;
  final double shrinkTriggerWidthFactor;
  final double shrinkTargetWidthFactor;

  const _ComposerVideoPreview({
    required this.data,
    required this.attachment,
    required this.label,
    required this.shrinkTriggerWidthFactor,
    required this.shrinkTargetWidthFactor,
  });

  @override
  Widget build(BuildContext context) {
    final posterSource = data.posterUrl?.trim().isNotEmpty == true
        ? data.posterUrl!.trim()
        : attachment?.thumbnailUrl?.trim();
    final posterProvider = posterSource == null || posterSource.isEmpty
        ? null
        : resolveComposerImageProvider(posterSource);

    if (posterProvider != null) {
      return BluefishShrinkableImage(
        imageProvider: posterProvider,
        fallbackIntrinsicSize: const Size(16, 9),
        shrinkTriggerWidthFactor: shrinkTriggerWidthFactor,
        shrinkTargetWidthFactor: shrinkTargetWidthFactor,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image(
              key: const ValueKey('composer-video-preview'),
              image: posterProvider,
              fit: BoxFit.contain,
              alignment: Alignment.center,
              errorBuilder: (context, error, stackTrace) {
                return _ComposerVideoFallback(label: label);
              },
            ),
            const _ComposerVideoOverlay(),
          ],
        ),
      );
    }

    final sourceUrl = _resolvePreviewSourceUrl(data, attachment);
    if (sourceUrl == null ||
        sourceUrl.isEmpty ||
        _looksLikeRemoteSource(sourceUrl)) {
      return _ComposerVideoFallback(label: label);
    }

    return _LocalVideoPreview(
      sourceUrl: sourceUrl,
      label: label,
      shrinkTriggerWidthFactor: shrinkTriggerWidthFactor,
      shrinkTargetWidthFactor: shrinkTargetWidthFactor,
    );
  }

  String? _resolvePreviewSourceUrl(
    BluefishVideoPlaceholderEmbedData data,
    ComposerAttachment? attachment,
  ) {
    final dataSource = data.sourceUrl?.trim();
    if (dataSource != null && dataSource.isNotEmpty) {
      return dataSource;
    }

    final localPath = attachment?.localPath?.trim();
    if (localPath != null && localPath.isNotEmpty) {
      return localPath;
    }

    final signedRemoteUrl = attachment?.signedRemoteUrl?.trim();
    if (signedRemoteUrl != null && signedRemoteUrl.isNotEmpty) {
      return signedRemoteUrl;
    }

    final remoteUrl = attachment?.remoteUrl?.trim();
    if (remoteUrl != null && remoteUrl.isNotEmpty) {
      return remoteUrl;
    }

    return null;
  }

  bool _looksLikeRemoteSource(String sourceUrl) {
    final uri = Uri.tryParse(sourceUrl);
    final scheme = uri?.scheme.toLowerCase();
    return scheme == 'http' ||
        scheme == 'https' ||
        scheme == 'data' ||
        scheme == 'blob';
  }
}

class _LocalVideoPreview extends StatefulWidget {
  final String sourceUrl;
  final String label;
  final double shrinkTriggerWidthFactor;
  final double shrinkTargetWidthFactor;

  const _LocalVideoPreview({
    required this.sourceUrl,
    required this.label,
    required this.shrinkTriggerWidthFactor,
    required this.shrinkTargetWidthFactor,
  });

  @override
  State<_LocalVideoPreview> createState() => _LocalVideoPreviewState();
}

class _LocalVideoPreviewState extends State<_LocalVideoPreview> {
  VideoPlayerController? _controller;
  bool _expanded = false;
  bool _isInitializing = false;
  bool _failedToLoad = false;

  @override
  void initState() {
    super.initState();
    _initializePreview();
  }

  @override
  void didUpdateWidget(covariant _LocalVideoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sourceUrl != widget.sourceUrl) {
      _expanded = false;
      _disposeController();
      _initializePreview();
    }
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  Future<void> _initializePreview() async {
    final file = io.File(widget.sourceUrl);
    if (!await file.exists()) {
      if (!mounted) {
        return;
      }
      setState(() {
        _failedToLoad = true;
        _isInitializing = false;
      });
      return;
    }

    setState(() {
      _isInitializing = true;
      _failedToLoad = false;
    });

    final controller = VideoPlayerController.file(file);
    try {
      await controller.initialize();
      await controller.pause();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _isInitializing = false;
        _failedToLoad = false;
      });
    } catch (_) {
      await controller.dispose();
      if (!mounted) {
        return;
      }
      setState(() {
        _failedToLoad = true;
        _isInitializing = false;
      });
    }
  }

  void _disposeController() {
    _controller?.dispose();
    _controller = null;
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final intrinsicSize = controller?.value.size;
    if (controller == null ||
        intrinsicSize == null ||
        intrinsicSize.width <= 0 ||
        intrinsicSize.height <= 0) {
      return _ComposerVideoFallback(
        label: widget.label,
        isLoading: _isInitializing && !_failedToLoad,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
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

        Widget preview = SizedBox(
          width: layout.renderedWidth,
          height: layout.renderedHeight,
          child: _LocalVideoSurface(controller: controller),
        );

        if (layout.shouldShrink) {
          preview = Align(
            alignment: Alignment.centerLeft,
            child: _ShrinkableVideoNotice(
              width: layout.displayWidth,
              child: SizedBox(
                width: layout.displayWidth,
                height: layout.displayHeight,
                child: _LocalVideoSurface(controller: controller),
              ),
            ),
          );
        }

        if (!layout.shouldShrink) {
          return preview;
        }

        return MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() {
                _expanded = true;
              });
            },
            child: preview,
          ),
        );
      },
    );
  }
}

class _LocalVideoSurface extends StatelessWidget {
  final VideoPlayerController controller;

  const _LocalVideoSurface({required this.controller});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(color: Colors.black),
      child: Stack(
        fit: StackFit.expand,
        children: [
          FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: controller.value.size.width,
              height: controller.value.size.height,
              child: IgnorePointer(child: VideoPlayer(controller)),
            ),
          ),
          const _ComposerVideoOverlay(),
        ],
      ),
    );
  }
}

class _ComposerVideoOverlay extends StatelessWidget {
  const _ComposerVideoOverlay();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.08),
            Colors.black.withValues(alpha: 0.42),
          ],
        ),
      ),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.46),
            shape: BoxShape.circle,
          ),
          child: const Padding(
            padding: EdgeInsets.all(14),
            child: Icon(
              Icons.play_arrow_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
        ),
      ),
    );
  }
}

class _ComposerVideoFallback extends StatelessWidget {
  final String label;
  final bool isLoading;

  const _ComposerVideoFallback({required this.label, this.isLoading = false});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return AspectRatio(
      aspectRatio: 16 / 9,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              colorScheme.primary.withValues(alpha: 0.24),
              colorScheme.surfaceContainerHighest,
            ],
          ),
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isLoading)
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: colorScheme.primary,
                    ),
                  )
                else
                  Icon(
                    Icons.smart_display_outlined,
                    size: 30,
                    color: colorScheme.primary,
                  ),
                const SizedBox(height: 10),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: textTheme.titleSmall?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShrinkableVideoNotice extends StatelessWidget {
  final double width;
  final Widget child;

  const _ShrinkableVideoNotice({required this.width, required this.child});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return SizedBox(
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
              child,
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
                      Expanded(
                        child: Text(
                          '点按展开预览',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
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
