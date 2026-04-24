import 'dart:async';
import 'dart:io';

import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../models/composer/composer_emotion_catalog.dart';
import '../../viewModels/composer_emotion_catalog_controller.dart';

const double _composerEmotionPickerHeightFactor = 0.5;
const double _composerEmotionCategoryStripHeight = 98;
const double _composerEmotionCategoryItemWidth = 82;
const double _composerEmotionCategoryItemSpacing = 10;
const double _composerEmotionCategoryScrollButtonSize = 36;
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
  bool _hasUserSelectedCategory = false;
  bool _isManagingFavorites = false;
  bool _isDeletingFavoriteRecords = false;
  final Set<String> _selectedFavoriteRecordIds = <String>{};

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return AnimatedBuilder(
      animation: widget.catalogController,
      builder: (context, _) {
        final categories = widget.catalogController.categories;
        final defaultCategoryIndex = _defaultCategoryIndex(categories);
        final selectedCategoryIndex = categories.isEmpty
            ? 0
            : (_hasUserSelectedCategory
                  ? _selectedCategoryIndex
                        .clamp(0, categories.length - 1)
                        .toInt()
                  : defaultCategoryIndex);

        final selectedCategory = categories.isEmpty
            ? null
            : categories[selectedCategoryIndex];
        final isFavoriteCategorySelected =
            categories.isNotEmpty && selectedCategoryIndex == 0;
        final canManageFavorites =
            isFavoriteCategorySelected &&
            selectedCategory != null &&
            selectedCategory.emotions.isNotEmpty;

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
                if (canManageFavorites || _isManagingFavorites)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: _FavoriteManagementBar(
                      isManaging: _isManagingFavorites,
                      isDeleting: _isDeletingFavoriteRecords,
                      selectedCount: _selectedFavoriteRecordIds.length,
                      isAllSelected:
                          selectedCategory != null &&
                          _isAllFavoriteItemsSelected(
                            selectedCategory.emotions,
                          ),
                      onStartManaging: canManageFavorites
                          ? () {
                              setState(() {
                                _isManagingFavorites = true;
                              });
                            }
                          : null,
                      onCancel: _isManagingFavorites
                          ? () {
                              setState(() {
                                _isManagingFavorites = false;
                                _selectedFavoriteRecordIds.clear();
                              });
                            }
                          : null,
                      onToggleSelectAll:
                          _isManagingFavorites && selectedCategory != null
                          ? () => _toggleSelectAllFavoriteRecords(
                              selectedCategory.emotions,
                            )
                          : null,
                      onDelete:
                          _isManagingFavorites &&
                              selectedCategory != null &&
                              !_isDeletingFavoriteRecords &&
                              _selectedFavoriteRecordIds.isNotEmpty
                          ? () => _deleteSelectedFavoriteRecords(context)
                          : null,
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
                    isManagingFavorites:
                        _isManagingFavorites && isFavoriteCategorySelected,
                  ),
                ),
                const SizedBox(height: 12),
                _EmotionCategoryStrip(
                  controller: widget.catalogController,
                  categories: categories,
                  selectedIndex: selectedCategoryIndex,
                  onSelected: (index) {
                    setState(() {
                      _hasUserSelectedCategory = true;
                      _selectedCategoryIndex = index;
                      if (index != 0) {
                        _isManagingFavorites = false;
                        _selectedFavoriteRecordIds.clear();
                      }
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
    required bool isManagingFavorites,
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
    if (category.emotions.isEmpty) {
      return _buildEmptySelectedCategoryState(
        context: context,
        isFavoriteCategorySelected: selectedCategoryIndex == 0,
      );
    }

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
              isSelectable: isManagingFavorites,
              isSelected:
                  isManagingFavorites &&
                  emotion.id != null &&
                  _selectedFavoriteRecordIds.contains(emotion.id),
              onTap: () {
                if (isManagingFavorites) {
                  _toggleFavoriteRecordSelection(emotion.id);
                  return;
                }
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

  Widget _buildEmptySelectedCategoryState({
    required BuildContext context,
    required bool isFavoriteCategorySelected,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final title = isFavoriteCategorySelected ? '暂无收藏表情' : '当前分类暂无表情';
    final subtitle = isFavoriteCategorySelected
        ? '在图片预览中点击收藏后，这里会显示你加入收藏的图片。'
        : '这个分类当前没有可用的表情。';

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.collections_bookmark_outlined,
              size: 32,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: textTheme.titleSmall?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  int _defaultCategoryIndex(List<ComposerEmotionCategory> categories) {
    if (categories.isEmpty) {
      return 0;
    }

    for (var index = 0; index < categories.length; index += 1) {
      if (categories[index].emotions.isNotEmpty) {
        return index;
      }
    }
    return 0;
  }

  bool _isAllFavoriteItemsSelected(List<ComposerEmotion> emotions) {
    final ids = emotions
        .map((emotion) => emotion.id)
        .whereType<String>()
        .toSet();
    return ids.isNotEmpty && ids.every(_selectedFavoriteRecordIds.contains);
  }

  void _toggleFavoriteRecordSelection(String? recordId) {
    if (recordId == null || recordId.trim().isEmpty) {
      return;
    }

    setState(() {
      if (_selectedFavoriteRecordIds.contains(recordId)) {
        _selectedFavoriteRecordIds.remove(recordId);
      } else {
        _selectedFavoriteRecordIds.add(recordId);
      }
    });
  }

  void _toggleSelectAllFavoriteRecords(List<ComposerEmotion> emotions) {
    final ids = emotions
        .map((emotion) => emotion.id)
        .whereType<String>()
        .toSet();
    if (ids.isEmpty) {
      return;
    }

    setState(() {
      if (ids.every(_selectedFavoriteRecordIds.contains)) {
        _selectedFavoriteRecordIds.clear();
      } else {
        _selectedFavoriteRecordIds
          ..clear()
          ..addAll(ids);
      }
    });
  }

  Future<void> _deleteSelectedFavoriteRecords(BuildContext context) async {
    if (_isDeletingFavoriteRecords || _selectedFavoriteRecordIds.isEmpty) {
      return;
    }

    final recordIds = _selectedFavoriteRecordIds.toList(growable: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _isDeletingFavoriteRecords = true;
    });

    try {
      await widget.catalogController.deleteFavoriteEmotionRecords(recordIds);
      if (!mounted) {
        return;
      }

      final hasFavoriteRecords = widget.catalogController.hasFavoriteRecords;
      setState(() {
        _isDeletingFavoriteRecords = false;
        _selectedFavoriteRecordIds.clear();
        _isManagingFavorites = hasFavoriteRecords;
      });
      _showSnackBar(messenger, '已删除 ${recordIds.length} 条收藏');
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isDeletingFavoriteRecords = false;
      });
      _showSnackBar(messenger, '删除收藏失败，请稍后重试。');
    }
  }

  void _showSnackBar(ScaffoldMessengerState? messenger, String message) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }
}

class _EmotionGridTile extends StatelessWidget {
  final ComposerEmotionCatalogController controller;
  final ComposerEmotion emotion;
  final bool isSelectable;
  final bool isSelected;
  final VoidCallback onTap;

  const _EmotionGridTile({
    super.key,
    required this.controller,
    required this.emotion,
    required this.isSelectable,
    required this.isSelected,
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
            child: Stack(
              children: [
                Ink(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? colorScheme.primaryContainer.withValues(alpha: 0.72)
                        : colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: isSelected
                          ? colorScheme.primary.withValues(alpha: 0.7)
                          : colorScheme.outlineVariant.withValues(alpha: 0.35),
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
                        fallbackIcon: Icons.emoji_emotions_outlined,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ),
                if (isSelectable)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: isSelected
                            ? colorScheme.primary
                            : colorScheme.surface.withValues(alpha: 0.88),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected
                              ? colorScheme.primary
                              : colorScheme.outlineVariant,
                        ),
                      ),
                      child: Icon(
                        isSelected
                            ? Icons.check_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 16,
                        color: isSelected
                            ? colorScheme.onPrimary
                            : colorScheme.onSurfaceVariant,
                      ),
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

class _FavoriteManagementBar extends StatelessWidget {
  final bool isManaging;
  final bool isDeleting;
  final int selectedCount;
  final bool isAllSelected;
  final VoidCallback? onStartManaging;
  final VoidCallback? onCancel;
  final VoidCallback? onToggleSelectAll;
  final VoidCallback? onDelete;

  const _FavoriteManagementBar({
    required this.isManaging,
    required this.isDeleting,
    required this.selectedCount,
    required this.isAllSelected,
    required this.onStartManaging,
    required this.onCancel,
    required this.onToggleSelectAll,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    if (!isManaging) {
      return Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          key: const ValueKey('favorite-emotion-manage-button'),
          onPressed: onStartManaging,
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: const Text('管理'),
        ),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.end,
      children: [
        TextButton(
          key: const ValueKey('favorite-emotion-manage-cancel-button'),
          onPressed: isDeleting ? null : onCancel,
          child: const Text('取消'),
        ),
        TextButton(
          key: const ValueKey('favorite-emotion-manage-select-all-button'),
          onPressed: isDeleting ? null : onToggleSelectAll,
          child: Text(isAllSelected ? '取消全选' : '全选'),
        ),
        FilledButton.tonalIcon(
          key: const ValueKey('favorite-emotion-manage-delete-button'),
          onPressed: isDeleting ? null : onDelete,
          icon: isDeleting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.delete_outline_rounded, size: 18),
          label: Text('删除（$selectedCount）'),
        ),
      ],
    );
  }
}

class _EmotionCategoryStrip extends StatefulWidget {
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
  State<_EmotionCategoryStrip> createState() => _EmotionCategoryStripState();
}

class _EmotionCategoryStripState extends State<_EmotionCategoryStrip> {
  late final ScrollController _scrollController;
  bool _canScrollBackward = false;
  bool _canScrollForward = false;
  double? _lastViewportWidth;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController()..addListener(_handleScrollChanged);
    _scheduleScrollSync(animateToSelected: false);
  }

  @override
  void didUpdateWidget(covariant _EmotionCategoryStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex ||
        oldWidget.categories.length != widget.categories.length) {
      _scheduleScrollSync(
        animateToSelected: oldWidget.selectedIndex != widget.selectedIndex,
      );
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_handleScrollChanged)
      ..dispose();
    super.dispose();
  }

  void _handleScrollChanged() {
    _updateScrollAffordances();
  }

  void _scheduleScrollSync({required bool animateToSelected}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _ensureSelectedCategoryVisible(animate: animateToSelected);
      _updateScrollAffordances();
    });
  }

  void _updateScrollAffordances() {
    if (!_scrollController.hasClients) {
      if (_canScrollBackward || _canScrollForward) {
        setState(() {
          _canScrollBackward = false;
          _canScrollForward = false;
        });
      }
      return;
    }

    final position = _scrollController.position;
    final canScrollBackward = position.pixels > position.minScrollExtent + 0.5;
    final canScrollForward = position.pixels < position.maxScrollExtent - 0.5;
    if (canScrollBackward == _canScrollBackward &&
        canScrollForward == _canScrollForward) {
      return;
    }

    setState(() {
      _canScrollBackward = canScrollBackward;
      _canScrollForward = canScrollForward;
    });
  }

  void _ensureSelectedCategoryVisible({required bool animate}) {
    if (!_scrollController.hasClients || widget.categories.isEmpty) {
      return;
    }

    final position = _scrollController.position;
    final itemStart =
        widget.selectedIndex *
        (_composerEmotionCategoryItemWidth +
            _composerEmotionCategoryItemSpacing);
    final itemEnd = itemStart + _composerEmotionCategoryItemWidth;
    final viewportStart = position.pixels;
    final viewportEnd = viewportStart + position.viewportDimension;
    double? targetOffset;

    if (itemStart < viewportStart) {
      targetOffset = itemStart;
    } else if (itemEnd > viewportEnd) {
      targetOffset = itemEnd - position.viewportDimension;
    }

    if (targetOffset == null) {
      return;
    }

    final clampedOffset = targetOffset
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if ((clampedOffset - position.pixels).abs() < 0.5) {
      return;
    }

    if (animate) {
      unawaited(
        _scrollController.animateTo(
          clampedOffset,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        ),
      );
      return;
    }

    _scrollController.jumpTo(clampedOffset);
  }

  Future<void> _scrollByPage({required bool forward}) async {
    if (!_scrollController.hasClients) {
      return;
    }

    final position = _scrollController.position;
    final delta =
        (position.viewportDimension * 0.78).clamp(120.0, 280.0) *
        (forward ? 1 : -1);
    final targetOffset = (position.pixels + delta)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if ((targetOffset - position.pixels).abs() < 0.5) {
      return;
    }

    await _scrollController.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_scrollController.hasClients) {
      return;
    }

    final scrollDelta = event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs()
        ? event.scrollDelta.dx
        : event.scrollDelta.dy;
    if (scrollDelta.abs() < 0.5) {
      return;
    }

    final position = _scrollController.position;
    final targetOffset = (position.pixels + scrollDelta)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if ((targetOffset - position.pixels).abs() < 0.5) {
      return;
    }

    _scrollController.jumpTo(targetOffset);
  }

  bool _isDesktopPlatform(TargetPlatform platform) {
    return platform == TargetPlatform.windows ||
        platform == TargetPlatform.macOS ||
        platform == TargetPlatform.linux;
  }

  bool _hasHorizontalOverflow(double availableWidth) {
    final separatorCount = widget.categories.isEmpty
        ? 0
        : widget.categories.length - 1;
    final totalContentWidth =
        widget.categories.length * _composerEmotionCategoryItemWidth +
        separatorCount * _composerEmotionCategoryItemSpacing;
    return totalContentWidth > availableWidth + 0.5;
  }

  Widget _buildScrollButton({
    required bool forward,
    required ColorScheme colorScheme,
  }) {
    final canScroll = forward ? _canScrollForward : _canScrollBackward;
    return SizedBox(
      width: _composerEmotionCategoryScrollButtonSize,
      height: _composerEmotionCategoryScrollButtonSize,
      child: IconButton(
        key: ValueKey(
          forward
              ? 'composer-emotion-category-scroll-right'
              : 'composer-emotion-category-scroll-left',
        ),
        tooltip: forward ? '下一个分类' : '上一个分类',
        onPressed: canScroll ? () => _scrollByPage(forward: forward) : null,
        icon: Icon(
          forward ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
        ),
        style: IconButton.styleFrom(
          padding: EdgeInsets.zero,
          backgroundColor: colorScheme.surfaceContainerLow,
          foregroundColor: colorScheme.onSurfaceVariant,
          disabledBackgroundColor: colorScheme.surfaceContainerLow.withValues(
            alpha: 0.45,
          ),
          disabledForegroundColor: colorScheme.onSurfaceVariant.withValues(
            alpha: 0.4,
          ),
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.22),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (widget.categories.isEmpty) {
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
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (_lastViewportWidth == null ||
              (_lastViewportWidth! - constraints.maxWidth).abs() > 0.5) {
            _lastViewportWidth = constraints.maxWidth;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) {
                return;
              }
              _ensureSelectedCategoryVisible(animate: false);
              _updateScrollAffordances();
            });
          }

          final isDesktop = _isDesktopPlatform(Theme.of(context).platform);
          final showDesktopButtons =
              isDesktop && _hasHorizontalOverflow(constraints.maxWidth);
          final categoryList = Listener(
            onPointerSignal: isDesktop ? _handlePointerSignal : null,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                scrollbars: false,
                dragDevices: PointerDeviceKind.values.toSet(),
              ),
              child: ListView.separated(
                controller: _scrollController,
                scrollDirection: Axis.horizontal,
                itemCount: widget.categories.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(width: _composerEmotionCategoryItemSpacing),
                itemBuilder: (context, index) {
                  final category = widget.categories[index];
                  final isSelected = index == widget.selectedIndex;

                  return SizedBox(
                    width: _composerEmotionCategoryItemWidth,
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
                              onTap: () => widget.onSelected(index),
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
                                        ? colorScheme.primary.withValues(
                                            alpha: 0.35,
                                          )
                                        : colorScheme.outlineVariant.withValues(
                                            alpha: 0.28,
                                          ),
                                  ),
                                ),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? colorScheme.surface.withValues(
                                            alpha: 0.72,
                                          )
                                        : colorScheme.surfaceContainerHighest
                                              .withValues(alpha: 0.5),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(6),
                                    child: _EmotionImage(
                                      sourceUrl: category.thumbnailUrl,
                                      cacheManager:
                                          widget.controller.cacheManager,
                                      cacheKey: category.thumbnailUrl == null
                                          ? null
                                          : widget.controller.cacheKeyFor(
                                              category.thumbnailUrl!,
                                            ),
                                      fallbackIcon:
                                          category.label ==
                                              ComposerEmotionCatalogController
                                                  .favoriteCategoryLabel
                                          ? Icons.collections_bookmark_outlined
                                          : Icons.emoji_emotions_outlined,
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
            ),
          );

          if (!showDesktopButtons) {
            return categoryList;
          }

          return Row(
            children: [
              _buildScrollButton(forward: false, colorScheme: colorScheme),
              const SizedBox(width: 8),
              Expanded(child: categoryList),
              const SizedBox(width: 8),
              _buildScrollButton(forward: true, colorScheme: colorScheme),
            ],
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
  final IconData fallbackIcon;
  final BoxFit fit;

  const _EmotionImage({
    required this.sourceUrl,
    required this.cacheManager,
    required this.cacheKey,
    required this.fallbackIcon,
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
        fallbackIcon,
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
