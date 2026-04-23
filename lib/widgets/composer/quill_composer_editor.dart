import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;

import '../../models/composer/composer_attachment.dart';
import '../../models/composer/quill_embed_models.dart';
import '../../models/composer/quill_draft_utils.dart';
import 'card_link_embed_card.dart';
import 'dice_embed_card.dart';
import 'details_embed_card.dart';
import 'unsupported_embed_card.dart';
import 'video_placeholder_embed_card.dart';
import 'vote_placeholder_embed_card.dart';

typedef DetailsEmbedUpdate =
    void Function(int offset, BluefishDetailsEmbedData data);
typedef DiceEmbedUpdate = void Function(int offset, BluefishDiceEmbedData data);
typedef CardLinkEmbedUpdate =
    void Function(int offset, BluefishCardLinkEmbedData data);
typedef ImagePlaceholderEmbedUpdate =
    void Function(int offset, BluefishImagePlaceholderEmbedData data);

class QuillComposerEditor extends StatefulWidget {
  final quill.QuillController controller;
  final String placeholder;
  final double keyboardInset;
  final bool centerCaretOnAndroidKeyboard;
  final DetailsEmbedUpdate onDetailsEmbedChanged;
  final DiceEmbedUpdate onDiceEmbedChanged;
  final CardLinkEmbedUpdate onCardLinkEmbedChanged;
  final DetailsEmbedImagePicker? onDetailsEmbedPickBodyImage;
  final ImagePlaceholderEmbedUpdate onImagePlaceholderChanged;
  final ComposerAttachment? Function(String attachmentId)? attachmentById;
  final ValueChanged<int> onEmbedRemoved;

  const QuillComposerEditor({
    super.key,
    required this.controller,
    required this.placeholder,
    this.keyboardInset = 0,
    this.centerCaretOnAndroidKeyboard = false,
    required this.onDetailsEmbedChanged,
    required this.onDiceEmbedChanged,
    required this.onCardLinkEmbedChanged,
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
  final GlobalKey<quill.EditorState> _editorKey =
      GlobalKey<quill.EditorState>();
  bool _caretCenteringScheduled = false;
  late TextSelection _lastSelection;

  bool get _shouldCenterCaret =>
      widget.centerCaretOnAndroidKeyboard &&
      Theme.of(context).platform == TargetPlatform.android &&
      widget.keyboardInset > 0 &&
      _focusNode.hasFocus;

  @override
  void initState() {
    super.initState();
    _lastSelection = widget.controller.selection;
    widget.controller.addListener(_handleControllerChanged);
    _focusNode.addListener(_handleFocusChanged);
  }

  @override
  void didUpdateWidget(covariant QuillComposerEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleControllerChanged);
      widget.controller.addListener(_handleControllerChanged);
      _lastSelection = widget.controller.selection;
    }
    if (oldWidget.keyboardInset != widget.keyboardInset &&
        widget.keyboardInset > 0) {
      _scheduleCenterCaret();
    }
  }

  void _handleControllerChanged() {
    final selection = widget.controller.selection;
    if (selection == _lastSelection) {
      return;
    }
    _lastSelection = selection;
    _scheduleCenterCaret();
  }

  void _handleFocusChanged() {
    if (_focusNode.hasFocus) {
      _scheduleCenterCaret();
    }
  }

  void _scheduleCenterCaret() {
    if (!mounted || _caretCenteringScheduled || !_shouldCenterCaret) {
      return;
    }
    _caretCenteringScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _caretCenteringScheduled = false;
      _centerCaretInScrollable();
    });
  }

  void _centerCaretInScrollable() {
    if (!_shouldCenterCaret) {
      return;
    }
    final scrollable = Scrollable.maybeOf(context);
    final editorState = _editorKey.currentState;
    final selection = widget.controller.selection;
    if (scrollable == null || editorState == null || !selection.isValid) {
      return;
    }

    final renderEditor = editorState.renderEditor;
    if (!renderEditor.attached) {
      return;
    }
    final viewport = RenderAbstractViewport.maybeOf(renderEditor);
    if (viewport == null) {
      return;
    }

    final caretRect = renderEditor.getLocalRectForCaret(selection.extent);
    final targetRect = Rect.fromLTWH(
      caretRect.left,
      caretRect.top,
      caretRect.width <= 0 ? 1 : caretRect.width,
      caretRect.height <= 0 ? 1 : caretRect.height,
    );
    final scrollPosition = scrollable.position;
    final targetOffset = viewport
        .getOffsetToReveal(
          renderEditor,
          0.45,
          rect: targetRect,
          axis: Axis.vertical,
        )
        .offset
        .clamp(scrollPosition.minScrollExtent, scrollPosition.maxScrollExtent);
    if ((targetOffset - scrollPosition.pixels).abs() < 1) {
      return;
    }

    scrollPosition.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerChanged);
    _focusNode.removeListener(_handleFocusChanged);
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final unknownEmbedBuilder = UnsupportedEmbedBuilder(
      readOnly: false,
      onRemoved: widget.onEmbedRemoved,
    );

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
          editorKey: _editorKey,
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
            _DiceEmbedBuilder(
              focusNode: _focusNode,
              onChanged: widget.onDiceEmbedChanged,
              onRemoved: widget.onEmbedRemoved,
            ),
            _CardLinkEmbedBuilder(
              focusNode: _focusNode,
              onChanged: widget.onCardLinkEmbedChanged,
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
            _VotePlaceholderEmbedBuilder(
              focusNode: _focusNode,
              onRemoved: widget.onEmbedRemoved,
            ),
            unknownEmbedBuilder,
          ],
          unknownEmbedBuilder: unknownEmbedBuilder,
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

class _DiceEmbedBuilder extends quill.EmbedBuilder {
  final FocusNode focusNode;
  final DiceEmbedUpdate onChanged;
  final ValueChanged<int> onRemoved;

  const _DiceEmbedBuilder({
    required this.focusNode,
    required this.onChanged,
    required this.onRemoved,
  });

  @override
  String get key => bluefishDiceEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final data = BluefishDiceEmbedData.fromJsonString(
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
            key: ValueKey('dice_embed_before_zone_$documentOffset'),
            gestureKey: ValueKey('dice_embed_before_gesture_$documentOffset'),
            onTap: () {
              updateBoundarySelection(
                collapsedSelectionBeforeBlockEmbed(
                  plainText: embedContext.controller.document.toPlainText(),
                  embedOffset: documentOffset,
                ),
              );
            },
          ),
        DiceEmbedCard(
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
            key: ValueKey('dice_embed_after_zone_$documentOffset'),
            gestureKey: ValueKey('dice_embed_after_gesture_$documentOffset'),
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

class _CardLinkEmbedBuilder extends quill.EmbedBuilder {
  final FocusNode focusNode;
  final CardLinkEmbedUpdate onChanged;
  final ValueChanged<int> onRemoved;

  const _CardLinkEmbedBuilder({
    required this.focusNode,
    required this.onChanged,
    required this.onRemoved,
  });

  @override
  String get key => bluefishCardLinkEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final data = BluefishCardLinkEmbedData.fromJsonString(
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
            key: ValueKey('card_link_embed_before_zone_$documentOffset'),
            gestureKey: ValueKey(
              'card_link_embed_before_gesture_$documentOffset',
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
        CardLinkEmbedCard(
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
            key: ValueKey('card_link_embed_after_zone_$documentOffset'),
            gestureKey: ValueKey(
              'card_link_embed_after_gesture_$documentOffset',
            ),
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

class _VotePlaceholderEmbedBuilder extends quill.EmbedBuilder {
  final FocusNode focusNode;
  final ValueChanged<int> onRemoved;

  const _VotePlaceholderEmbedBuilder({
    required this.focusNode,
    required this.onRemoved,
  });

  @override
  String get key => bluefishVoteEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final data = BluefishVoteEmbedData.fromJsonString(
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
            key: ValueKey('vote_embed_before_zone_$documentOffset'),
            gestureKey: ValueKey('vote_embed_before_gesture_$documentOffset'),
            onTap: () {
              updateBoundarySelection(
                collapsedSelectionBeforeBlockEmbed(
                  plainText: embedContext.controller.document.toPlainText(),
                  embedOffset: documentOffset,
                ),
              );
            },
          ),
        VotePlaceholderEmbedCard(
          data: data,
          readOnly: embedContext.readOnly,
          onRemove: embedContext.readOnly
              ? null
              : () => onRemoved(documentOffset),
        ),
        if (embedContext.readOnly)
          const SizedBox(height: 6)
        else
          _BlockBoundaryTapTarget(
            key: ValueKey('vote_embed_after_zone_$documentOffset'),
            gestureKey: ValueKey('vote_embed_after_gesture_$documentOffset'),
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
