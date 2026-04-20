import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;

import '../../models/composer/composer_attachment.dart';
import '../../models/composer/quill_embed_models.dart';
import '../../models/composer/quill_draft_utils.dart';
import 'details_embed_card.dart';
import 'video_placeholder_embed_card.dart';

typedef DetailsEmbedUpdate =
    void Function(int offset, BluefishDetailsEmbedData data);
typedef ImagePlaceholderEmbedUpdate =
    void Function(int offset, BluefishImagePlaceholderEmbedData data);

class QuillComposerEditor extends StatefulWidget {
  final quill.QuillController controller;
  final String placeholder;
  final DetailsEmbedUpdate onDetailsEmbedChanged;
  final DetailsEmbedImagePicker? onDetailsEmbedPickBodyImage;
  final ImagePlaceholderEmbedUpdate onImagePlaceholderChanged;
  final ComposerAttachment? Function(String attachmentId)? attachmentById;
  final ValueChanged<int> onEmbedRemoved;

  const QuillComposerEditor({
    super.key,
    required this.controller,
    required this.placeholder,
    required this.onDetailsEmbedChanged,
    this.onDetailsEmbedPickBodyImage,
    required this.onImagePlaceholderChanged,
    this.attachmentById,
    required this.onEmbedRemoved,
  });

  @override
  State<QuillComposerEditor> createState() => _QuillComposerEditorState();
}

class _QuillComposerEditorState extends State<QuillComposerEditor> {
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 260),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: quill.QuillEditor(
        focusNode: _focusNode,
        scrollController: _scrollController,
        controller: widget.controller,
        config: quill.QuillEditorConfig(
          scrollable: false,
          padding: const EdgeInsets.all(16),
          placeholder: widget.placeholder,
          embedBuilders: [
            _DividerEmbedBuilder(
              focusNode: _focusNode,
              onRemoved: widget.onEmbedRemoved,
            ),
            _DetailsEmbedBuilder(
              focusNode: _focusNode,
              onChanged: widget.onDetailsEmbedChanged,
              onPickBodyImage: widget.onDetailsEmbedPickBodyImage,
              onRemoved: widget.onEmbedRemoved,
            ),
            _ImagePlaceholderEmbedBuilder(
              focusNode: _focusNode,
              onChanged: widget.onImagePlaceholderChanged,
              onRemoved: widget.onEmbedRemoved,
            ),
            _VideoPlaceholderEmbedBuilder(
              focusNode: _focusNode,
              attachmentById: widget.attachmentById,
              onRemoved: widget.onEmbedRemoved,
            ),
          ],
        ),
      ),
    );
  }
}

class _DividerEmbedBuilder extends quill.EmbedBuilder {
  final FocusNode focusNode;
  final ValueChanged<int> onRemoved;

  const _DividerEmbedBuilder({
    required this.focusNode,
    required this.onRemoved,
  });

  @override
  String get key => bluefishDividerEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final documentOffset = embedContext.node.documentOffset;

    void updateBoundarySelection(TextSelection selection) {
      focusNode.requestFocus();
      embedContext.controller.updateSelection(
        selection,
        quill.ChangeSource.local,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (embedContext.readOnly)
          const SizedBox(height: 6)
        else
          _BlockBoundaryTapTarget(
            key: ValueKey('divider_embed_before_zone_$documentOffset'),
            gestureKey: ValueKey(
              'divider_embed_before_gesture_$documentOffset',
            ),
            onTap: () {
              updateBoundarySelection(
                collapsedSelectionBeforeBlockEmbed(
                  plainText: embedContext.controller.document.toPlainText(),
                  embedOffset: documentOffset,
                ),
              );
            },
          ),
        _DividerEmbedCard(
          readOnly: embedContext.readOnly,
          onRemove: embedContext.readOnly
              ? null
              : () => onRemoved(documentOffset),
        ),
        if (embedContext.readOnly)
          const SizedBox(height: 6)
        else
          _BlockBoundaryTapTarget(
            key: ValueKey('divider_embed_after_zone_$documentOffset'),
            gestureKey: ValueKey('divider_embed_after_gesture_$documentOffset'),
            onTap: () {
              updateBoundarySelection(
                collapsedSelectionAfterBlockEmbed(
                  plainText: embedContext.controller.document.toPlainText(),
                  embedOffset: documentOffset,
                ),
              );
            },
          ),
      ],
    );
  }
}

class _DetailsEmbedBuilder extends quill.EmbedBuilder {
  final FocusNode focusNode;
  final DetailsEmbedUpdate onChanged;
  final DetailsEmbedImagePicker? onPickBodyImage;
  final ValueChanged<int> onRemoved;

  const _DetailsEmbedBuilder({
    required this.focusNode,
    required this.onChanged,
    required this.onPickBodyImage,
    required this.onRemoved,
  });

  @override
  String get key => bluefishDetailsEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final data = BluefishDetailsEmbedData.fromJsonString(
      embedContext.node.value.data as String,
    );
    final documentOffset = embedContext.node.documentOffset;

    void updateBoundarySelection(TextSelection selection) {
      focusNode.requestFocus();
      embedContext.controller.updateSelection(
        selection,
        quill.ChangeSource.local,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (embedContext.readOnly)
          const SizedBox(height: 6)
        else
          _BlockBoundaryTapTarget(
            key: ValueKey('details_embed_before_zone_$documentOffset'),
            gestureKey: ValueKey(
              'details_embed_before_gesture_$documentOffset',
            ),
            onTap: () {
              updateBoundarySelection(
                collapsedSelectionBeforeBlockEmbed(
                  plainText: embedContext.controller.document.toPlainText(),
                  embedOffset: documentOffset,
                ),
              );
            },
          ),
        DetailsEmbedCard(
          data: data,
          readOnly: embedContext.readOnly,
          onPickBodyImage: onPickBodyImage,
          onChanged: (nextData) {
            onChanged(documentOffset, nextData);
          },
          onRemove: embedContext.readOnly
              ? null
              : () => onRemoved(documentOffset),
        ),
        if (embedContext.readOnly)
          const SizedBox(height: 6)
        else
          _BlockBoundaryTapTarget(
            key: ValueKey('details_embed_after_zone_$documentOffset'),
            gestureKey: ValueKey('details_embed_after_gesture_$documentOffset'),
            onTap: () {
              updateBoundarySelection(
                collapsedSelectionAfterBlockEmbed(
                  plainText: embedContext.controller.document.toPlainText(),
                  embedOffset: documentOffset,
                ),
              );
            },
          ),
      ],
    );
  }
}

class _BlockBoundaryTapTarget extends StatelessWidget {
  final Key? gestureKey;
  final VoidCallback onTap;

  const _BlockBoundaryTapTarget({
    super.key,
    this.gestureKey,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 6,
      width: double.infinity,
      child: GestureDetector(
        key: gestureKey,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
      ),
    );
  }
}

class _DividerEmbedCard extends StatelessWidget {
  final bool readOnly;
  final VoidCallback? onRemove;

  const _DividerEmbedCard({required this.readOnly, this.onRemove});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      key: const ValueKey('composer-divider-embed'),
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.horizontal_rule_rounded,
            size: 18,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              height: 1,
              color: colorScheme.outlineVariant.withValues(alpha: 0.9),
            ),
          ),
          if (!readOnly && onRemove != null) ...[
            const SizedBox(width: 8),
            IconButton(
              key: const ValueKey('composer-divider-remove-button'),
              tooltip: '移除分割线',
              visualDensity: VisualDensity.compact,
              onPressed: onRemove,
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ],
        ],
      ),
    );
  }
}

class _ImagePlaceholderEmbedBuilder extends quill.EmbedBuilder {
  final FocusNode focusNode;
  final ImagePlaceholderEmbedUpdate onChanged;
  final ValueChanged<int> onRemoved;

  const _ImagePlaceholderEmbedBuilder({
    required this.focusNode,
    required this.onChanged,
    required this.onRemoved,
  });

  @override
  String get key => bluefishImagePlaceholderEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final data = BluefishImagePlaceholderEmbedData.fromJsonString(
      embedContext.node.value.data as String,
    );
    final documentOffset = embedContext.node.documentOffset;

    void updateBoundarySelection(TextSelection selection) {
      focusNode.requestFocus();
      embedContext.controller.updateSelection(
        selection,
        quill.ChangeSource.local,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (embedContext.readOnly)
          const SizedBox(height: 6)
        else
          _BlockBoundaryTapTarget(
            key: ValueKey('image_embed_before_zone_$documentOffset'),
            gestureKey: ValueKey('image_embed_before_gesture_$documentOffset'),
            onTap: () {
              updateBoundarySelection(
                collapsedSelectionBeforeBlockEmbed(
                  plainText: embedContext.controller.document.toPlainText(),
                  embedOffset: documentOffset,
                ),
              );
            },
          ),
        ImagePlaceholderEmbedCard(
          data: data,
          readOnly: embedContext.readOnly,
          onChanged: (nextData) {
            onChanged(documentOffset, nextData);
          },
          onRemove: embedContext.readOnly
              ? null
              : () => onRemoved(documentOffset),
        ),
        if (embedContext.readOnly)
          const SizedBox(height: 6)
        else
          _BlockBoundaryTapTarget(
            key: ValueKey('image_embed_after_zone_$documentOffset'),
            gestureKey: ValueKey('image_embed_after_gesture_$documentOffset'),
            onTap: () {
              updateBoundarySelection(
                collapsedSelectionAfterBlockEmbed(
                  plainText: embedContext.controller.document.toPlainText(),
                  embedOffset: documentOffset,
                ),
              );
            },
          ),
      ],
    );
  }
}

class _VideoPlaceholderEmbedBuilder extends quill.EmbedBuilder {
  final FocusNode focusNode;
  final ComposerAttachment? Function(String attachmentId)? attachmentById;
  final ValueChanged<int> onRemoved;

  const _VideoPlaceholderEmbedBuilder({
    required this.focusNode,
    required this.attachmentById,
    required this.onRemoved,
  });

  @override
  String get key => bluefishVideoPlaceholderEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final data = BluefishVideoPlaceholderEmbedData.fromJsonString(
      embedContext.node.value.data as String,
    );
    final documentOffset = embedContext.node.documentOffset;
    final attachment = attachmentById?.call(data.attachmentId);

    void updateBoundarySelection(TextSelection selection) {
      focusNode.requestFocus();
      embedContext.controller.updateSelection(
        selection,
        quill.ChangeSource.local,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (embedContext.readOnly)
          const SizedBox(height: 6)
        else
          _BlockBoundaryTapTarget(
            key: ValueKey('video_embed_before_zone_$documentOffset'),
            gestureKey: ValueKey('video_embed_before_gesture_$documentOffset'),
            onTap: () {
              updateBoundarySelection(
                collapsedSelectionBeforeBlockEmbed(
                  plainText: embedContext.controller.document.toPlainText(),
                  embedOffset: documentOffset,
                ),
              );
            },
          ),
        VideoPlaceholderEmbedCard(
          data: data,
          attachment: attachment,
          readOnly: embedContext.readOnly,
          onRemove: embedContext.readOnly
              ? null
              : () => onRemoved(documentOffset),
        ),
        if (embedContext.readOnly)
          const SizedBox(height: 6)
        else
          _BlockBoundaryTapTarget(
            key: ValueKey('video_embed_after_zone_$documentOffset'),
            gestureKey: ValueKey('video_embed_after_gesture_$documentOffset'),
            onTap: () {
              updateBoundarySelection(
                collapsedSelectionAfterBlockEmbed(
                  plainText: embedContext.controller.document.toPlainText(),
                  embedOffset: documentOffset,
                ),
              );
            },
          ),
      ],
    );
  }
}
