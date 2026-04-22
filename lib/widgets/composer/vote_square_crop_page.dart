import 'dart:ui' as ui;

import 'package:crop_image/crop_image.dart';
import 'package:flutter/material.dart';

import '../../services/composer/composer_image_picker_service.dart';
import '../../services/composer/vote_crop_temp_file_service.dart';
import 'composer_image_preview_provider.dart';

Future<PickedComposerImage?> showVoteSquareCropPage({
  required BuildContext context,
  required PickedComposerImage sourceImage,
  VoteCropTempFileService tempFileService = const VoteCropTempFileService(),
}) {
  return Navigator.of(context).push<PickedComposerImage>(
    MaterialPageRoute<PickedComposerImage>(
      fullscreenDialog: true,
      builder: (_) => VoteSquareCropPage(
        sourceImage: sourceImage,
        tempFileService: tempFileService,
      ),
    ),
  );
}

class VoteSquareCropPage extends StatefulWidget {
  final PickedComposerImage sourceImage;
  final VoteCropTempFileService tempFileService;

  const VoteSquareCropPage({
    super.key,
    required this.sourceImage,
    required this.tempFileService,
  });

  @override
  State<VoteSquareCropPage> createState() => _VoteSquareCropPageState();
}

class _VoteSquareCropPageState extends State<VoteSquareCropPage> {
  late final CropController _cropController;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _cropController = CropController(
      aspectRatio: 1,
      defaultCrop: const Rect.fromLTRB(0.05, 0.05, 0.95, 0.95),
      minimumImageSize: 96,
    );
  }

  @override
  void dispose() {
    _cropController.dispose();
    super.dispose();
  }

  Future<void> _confirmCrop() async {
    if (_isSaving) {
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    ui.Image? croppedBitmap;
    try {
      croppedBitmap = await _cropController.croppedBitmap();
      final byteData = await croppedBitmap.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (byteData == null) {
        throw StateError('Failed to encode cropped image.');
      }

      final croppedBytes = byteData.buffer.asUint8List();
      final outputFile = await widget.tempFileService.createTempCropFile(
        extension: 'png',
      );
      await outputFile.writeAsBytes(croppedBytes, flush: true);

      if (!mounted) {
        return;
      }

      Navigator.of(context).pop(
        PickedComposerImage(
          path: outputFile.path,
          name: _buildCroppedImageName(widget.sourceImage.name),
          bytes: croppedBytes.length,
        ),
      );
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = '裁剪失败，请重试。';
      });
    } finally {
      croppedBitmap?.dispose();
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  void _rotateLeft() {
    _cropController.rotateLeft();
  }

  void _rotateRight() {
    _cropController.rotateRight();
  }

  String _buildCroppedImageName(String sourceName) {
    final trimmedName = sourceName.trim();
    final normalizedName = trimmedName.replaceAll('\\', '/');
    final lastSegment = normalizedName.split('/').last;
    final dotIndex = lastSegment.lastIndexOf('.');
    final baseName = dotIndex > 0
        ? lastSegment.substring(0, dotIndex)
        : lastSegment.isEmpty
        ? 'vote-image'
        : lastSegment;
    return '$baseName-square.png';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final previewProvider = resolveComposerImageProvider(
      widget.sourceImage.path,
    );

    return Scaffold(
      key: const ValueKey('vote_square_crop_page'),
      appBar: AppBar(
        title: const Text('裁剪投票图片'),
        actions: [
          TextButton(
            key: const ValueKey('vote_square_crop_confirm_button'),
            onPressed: _isSaving ? null : _confirmCrop,
            child: _isSaving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('确认'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: previewProvider == null
                        ? Center(
                            child: Text(
                              '当前图片暂不支持裁剪。',
                              style: textTheme.bodyLarge?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          )
                        : CropImage(
                            key: const ValueKey('vote_square_cropper'),
                            controller: _cropController,
                            alwaysMove: true,
                            paddingSize: 24,
                            gridCornerSize: 28,
                            image: Image(
                              image: previewProvider,
                              fit: BoxFit.contain,
                              errorBuilder: (context, error, stackTrace) {
                                return Center(
                                  child: Text(
                                    '图片加载失败，请重新选择。',
                                    style: textTheme.bodyLarge?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '图片投票会固定裁成 1:1 正方形。',
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '裁剪后的图片会用于面板预览、草稿保存和最终上传。',
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _errorMessage!,
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey('vote_square_crop_rotate_left'),
                          onPressed: _isSaving ? null : _rotateLeft,
                          icon: const Icon(
                            Icons.rotate_90_degrees_ccw_outlined,
                          ),
                          label: const Text('左转'),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          key: const ValueKey('vote_square_crop_rotate_right'),
                          onPressed: _isSaving ? null : _rotateRight,
                          icon: const Icon(Icons.rotate_90_degrees_cw_outlined),
                          label: const Text('右转'),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: _isSaving
                              ? null
                              : () => Navigator.of(context).maybePop(),
                          child: const Text('取消'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
