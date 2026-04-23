import 'dart:async';
import 'dart:io';

import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../models/composer/composer_emotion_catalog.dart';
import '../../viewModels/composer_emotion_catalog_controller.dart';

const double _composerEmotionPickerHeightFactor = 0.72;
const double _composerEmotionCategoryStripHeight = 98;
const EdgeInsets _composerEmotionCategoryStripPadding = EdgeInsets.fromLTRB(
  16,
  6,
  16,
  14,
);

Future<ComposerEmotion?> showComposerEmotionPickerSheet({
  required BuildContext context,
  required ComposerEmotionCatalogController catalogController,
  ValueChanged<ComposerEmotion>? onSelected,
  bool closeOnSelect = true,
}) {
  unawaited(catalogController.ensureInitialized());
  return showModalBottomSheet<ComposerEmotion>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      return _ComposerEmotionPickerSheet(
        catalogController: catalogController,
        onSelected: onSelected,
        closeOnSelect: closeOnSelect,
      );
    },
  );
}

class _ComposerEmotionPickerSheet extends StatefulWidget {
  final ComposerEmotionCatalogController catalogController;
  final ValueChanged<ComposerEmotion>? onSelected;
  final bool closeOnSelect;

  const _ComposerEmotionPickerSheet({
    required this.catalogController,
    this.onSelected,
    required this.closeOnSelect,
  });

  @override
  State<_ComposerEmotionPickerSheet> createState() =>
      _ComposerEmotionPickerSheetState();
}

class _ComposerEmotionPickerSheetState
    extends State<_ComposerEmotionPickerSheet> {
  int _selectedCategoryIndex = 0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return AnimatedBuilder(
      animation: widget.catalogController,
      builder: (context, _) {
        final categories = widget.catalogController.categories;
        final selectedCategoryIndex = categories.isEmpty
            ? 0
            : _selectedCategoryIndex.clamp(0, categories.length - 1).toInt();

        final selectedCategory = categories.isEmpty
            ? null
            : categories[selectedCategoryIndex];

        return SafeArea(
          top: false,
          child: SizedBox(
            key: const ValueKey('composer-emotion-picker-sheet'),
            height:
                MediaQuery.sizeOf(context).height *
                _composerEmotionPickerHeightFactor,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '选择表情',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (widget.catalogController.isLoading)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                ),
                if (widget.catalogController.errorMessage != null &&
                    categories.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colorScheme.errorContainer.withValues(
                          alpha: 0.8,
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        widget.catalogController.errorMessage!,
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: _buildEmotionBody(
                    context: context,
                    categories: categories,
                    selectedCategoryIndex: selectedCategoryIndex,
                    selectedCategory: selectedCategory,
                  ),
                ),
                const SizedBox(height: 12),
                _EmotionCategoryStrip(
                  controller: widget.catalogController,
                  categories: categories,
                  selectedIndex: selectedCategoryIndex,
                  onSelected: (index) {
                    setState(() {
                      _selectedCategoryIndex = index;
                    });
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmotionBody({
    required BuildContext context,
    required List<ComposerEmotionCategory> categories,
    required int selectedCategoryIndex,
    required ComposerEmotionCategory? selectedCategory,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    if (categories.isEmpty) {
      if (widget.catalogController.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }

      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.sentiment_dissatisfied_outlined,
                size: 32,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                widget.catalogController.errorMessage ?? '当前没有可用表情。',
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: widget.catalogController.reload,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('重新加载'),
              ),
            ],
          ),
        ),
      );
    }

    final category = selectedCategory!;
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = constraints.maxWidth >= 520 ? 108.0 : 92.0;
        final crossAxisCount = (constraints.maxWidth / itemWidth)
            .floor()
            .clamp(3, 6)
            .toInt();

        return GridView.builder(
          key: ValueKey('composer-emotion-grid-$selectedCategoryIndex'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1,
          ),
          itemCount: category.emotions.length,
          itemBuilder: (context, index) {
            final emotion = category.emotions[index];
            return _EmotionGridTile(
              key: ValueKey(
                'composer-emotion-item-$selectedCategoryIndex-$index',
              ),
              controller: widget.catalogController,
              emotion: emotion,
              onTap: () {
                widget.onSelected?.call(emotion);
                if (widget.closeOnSelect) {
                  Navigator.of(context).pop(emotion);
                }
              },
            );
          },
        );
      },
    );
  }
}

class _EmotionGridTile extends StatelessWidget {
  final ComposerEmotionCatalogController controller;
  final ComposerEmotion emotion;
  final VoidCallback onTap;

  const _EmotionGridTile({
    super.key,
    required this.controller,
    required this.emotion,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: emotion.title,
      child: Semantics(
        label: emotion.title,
        button: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Ink(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.55,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: _EmotionImage(
                    sourceUrl: emotion.url,
                    cacheManager: controller.cacheManager,
                    cacheKey: controller.cacheKeyFor(emotion.url),
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmotionCategoryStrip extends StatelessWidget {
  final ComposerEmotionCatalogController controller;
  final List<ComposerEmotionCategory> categories;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const _EmotionCategoryStrip({
    required this.controller,
    required this.categories,
    required this.selectedIndex,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (categories.isEmpty) {
      return const SizedBox(height: _composerEmotionCategoryStripHeight);
    }

    return Container(
      key: const ValueKey('composer-emotion-category-strip'),
      height: _composerEmotionCategoryStripHeight,
      padding: _composerEmotionCategoryStripPadding,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        border: Border(
          top: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.3),
          ),
        ),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final category = categories[index];
          final isSelected = index == selectedIndex;

          return SizedBox(
            width: 82,
            child: Center(
              child: Tooltip(
                message: category.label,
                child: Semantics(
                  label: category.label,
                  selected: isSelected,
                  button: true,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: ValueKey('composer-emotion-category-$index'),
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => onSelected(index),
                      child: Ink(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? colorScheme.primaryContainer
                              : colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: isSelected
                                ? colorScheme.primary.withValues(alpha: 0.35)
                                : colorScheme.outlineVariant.withValues(
                                    alpha: 0.28,
                                  ),
                          ),
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: isSelected
                                ? colorScheme.surface.withValues(alpha: 0.72)
                                : colorScheme.surfaceContainerHighest
                                      .withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: _EmotionImage(
                              sourceUrl: category.thumbnailUrl,
                              cacheManager: controller.cacheManager,
                              cacheKey: category.thumbnailUrl == null
                                  ? null
                                  : controller.cacheKeyFor(
                                      category.thumbnailUrl!,
                                    ),
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _EmotionImage extends StatelessWidget {
  final String? sourceUrl;
  final BaseCacheManager cacheManager;
  final String? cacheKey;
  final BoxFit fit;

  const _EmotionImage({
    required this.sourceUrl,
    required this.cacheManager,
    required this.cacheKey,
    required this.fit,
  });

  @override
  Widget build(BuildContext context) {
    final normalizedSource = sourceUrl?.trim();
    if (normalizedSource == null || normalizedSource.isEmpty) {
      return _buildFallback(context);
    }

    if (_isRemoteImageUrl(normalizedSource)) {
      return _buildRemoteImage(context, normalizedSource);
    }

    final file = _resolveFile(normalizedSource);
    return Image.file(
      file,
      fit: fit,
      errorBuilder: (context, error, stackTrace) => _buildFallback(context),
    );
  }

  Widget _buildLoading(BuildContext context) {
    return Center(
      child: Icon(
        Icons.image_outlined,
        size: 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _buildFallback(BuildContext context) {
    return Center(
      child: Icon(
        Icons.emoji_emotions_outlined,
        size: 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }

  bool _isRemoteImageUrl(String value) {
    final uri = Uri.tryParse(value);
    final scheme = uri?.scheme.toLowerCase();
    return scheme == 'http' || scheme == 'https';
  }

  File _resolveFile(String value) {
    final uri = Uri.tryParse(value);
    if (uri != null && uri.scheme.toLowerCase() == 'file') {
      return File.fromUri(uri);
    }
    return File(value);
  }

  Widget _buildRemoteImage(BuildContext context, String source) {
    return CachedNetworkImage(
      imageUrl: source,
      cacheKey: cacheKey,
      cacheManager: cacheManager,
      fit: fit,
      memCacheHeight: 160,
      memCacheWidth: 160,
      placeholder: (context, url) => _buildLoading(context),
      errorBuilder: (context, error, stackTrace) =>
          _buildDirectNetworkImage(context, source),
    );
  }

  Widget _buildDirectNetworkImage(BuildContext context, String source) {
    return Image.network(
      source,
      fit: fit,
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) {
          return child;
        }
        return _buildLoading(context);
      },
      errorBuilder: (context, error, stackTrace) => _buildFallback(context),
    );
  }
}
