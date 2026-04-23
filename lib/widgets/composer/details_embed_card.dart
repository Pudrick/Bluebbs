import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:provider/provider.dart';

import '../../models/app_settings.dart';
import '../../models/composer/quill_embed_models.dart';
import '../../viewModels/app_settings_view_model.dart';
import '../common/bluefish_shrinkable_image.dart';
import 'card_link_embed_card.dart';
import 'composer_image_preview_provider.dart';
import 'dice_embed_card.dart';
import 'quill_composer_toolbar.dart';
import 'unsupported_embed_card.dart';
import 'video_placeholder_embed_card.dart';
import 'vote_placeholder_embed_card.dart';

typedef DetailsEmbedImagePicker =
    Future<BluefishImagePlaceholderEmbedData?> Function();

class DetailsEmbedCard extends StatefulWidget {
  final BluefishDetailsEmbedData data;
  final bool readOnly;
  final ValueChanged<BluefishDetailsEmbedData>? onChanged;
  final VoidCallback? onRemove;
  final DetailsEmbedImagePicker? onPickBodyImage;

  const DetailsEmbedCard({
    super.key,
    required this.data,
    required this.readOnly,
    this.onChanged,
    this.onRemove,
    this.onPickBodyImage,
  });

  @override
  State<DetailsEmbedCard> createState() => _DetailsEmbedCardState();
}

class _DetailsEmbedCardState extends State<DetailsEmbedCard> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.data.initiallyExpanded;
  }

  @override
  void didUpdateWidget(covariant DetailsEmbedCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data.initiallyExpanded != widget.data.initiallyExpanded) {
      _expanded = widget.data.initiallyExpanded;
    }
  }

  Future<void> _editDetails(BuildContext context) async {
    final summaryController = TextEditingController(text: widget.data.summary);
    final bodyController = quill.QuillController(
      document: _documentFromDeltaJson(widget.data.bodyDeltaJson),
      selection: const TextSelection.collapsed(offset: 0),
    );
    final bodyFocusNode = FocusNode();
    final sheetScrollController = ScrollController();
    final bodyScrollController = ScrollController();
    final bodyEditorKey = GlobalKey<quill.EditorState>();
    BuildContext? activeSheetContext;
    var lastKeyboardInset = 0.0;
    var bodyCaretCenteringScheduled = false;
    var lastBodySelection = bodyController.selection;

    void scheduleCenterBodyCaret() {
      if (bodyCaretCenteringScheduled) {
        return;
      }
      bodyCaretCenteringScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        bodyCaretCenteringScheduled = false;
        final sheetContext = activeSheetContext;
        final editorState = bodyEditorKey.currentState;
        final selection = bodyController.selection;
        if (sheetContext == null ||
            !sheetContext.mounted ||
            editorState == null ||
            !selection.isValid ||
            Theme.of(sheetContext).platform != TargetPlatform.android ||
            lastKeyboardInset <= 0 ||
            !bodyFocusNode.hasFocus ||
            !bodyScrollController.hasClients) {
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
        final scrollPosition = bodyScrollController.position;
        final targetOffset = viewport
            .getOffsetToReveal(
              renderEditor,
              0.45,
              rect: targetRect,
              axis: Axis.vertical,
            )
            .offset
            .clamp(
              scrollPosition.minScrollExtent,
              scrollPosition.maxScrollExtent,
            );
        if ((targetOffset - scrollPosition.pixels).abs() < 1) {
          return;
        }

        scrollPosition.animateTo(
          targetOffset,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        );
      });
    }

    void handleBodyControllerChanged() {
      final selection = bodyController.selection;
      if (selection == lastBodySelection) {
        return;
      }
      lastBodySelection = selection;
      scheduleCenterBodyCaret();
    }

    void handleBodyFocusChanged() {
      if (bodyFocusNode.hasFocus) {
        scheduleCenterBodyCaret();
      }
    }

    bodyController.addListener(handleBodyControllerChanged);
    bodyFocusNode.addListener(handleBodyFocusChanged);

    Future<void> insertBodyImage() async {
      final picker = widget.onPickBodyImage;
      if (picker == null) {
        return;
      }

      final imageData = await picker();
      if (!mounted || imageData == null) {
        return;
      }

      _insertBlockEmbedWithLineBreaks(
        controller: bodyController,
        embed: BluefishImagePlaceholderEmbed(imageData),
      );
    }

    void insertBodyDivider() {
      _insertBlockEmbedWithLineBreaks(
        controller: bodyController,
        embed: const BluefishDividerEmbed(),
      );
    }

    void insertBodyDice() {
      _insertBlockEmbedWithLineBreaks(
        controller: bodyController,
        embed: BluefishDiceEmbed(BluefishDiceEmbedData.initial()),
      );
    }

    final nextData = await showModalBottomSheet<BluefishDetailsEmbedData>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        activeSheetContext = sheetContext;
        final colorScheme = Theme.of(sheetContext).colorScheme;
        final textTheme = Theme.of(sheetContext).textTheme;
        final keyboardInset = MediaQuery.viewInsetsOf(sheetContext).bottom;
        if (keyboardInset != lastKeyboardInset && keyboardInset > 0) {
          lastKeyboardInset = keyboardInset;
          scheduleCenterBodyCaret();
        } else {
          lastKeyboardInset = keyboardInset;
        }

        return AnimatedPadding(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.only(bottom: keyboardInset),
          child: FractionallySizedBox(
            heightFactor: 0.9,
            child: LayoutBuilder(
              builder: (context, constraints) {
                const double minEditorHeight = 180;
                const double maxEditorHeight = 420;
                const double reservedTopChromeHeight = 196;
                const double reservedFooterHeight = 60;
                final availableHeight = constraints.maxHeight.isFinite
                    ? constraints.maxHeight
                    : MediaQuery.sizeOf(sheetContext).height * 0.9;
                final editorHeight =
                    (availableHeight -
                            reservedTopChromeHeight -
                            reservedFooterHeight)
                        .clamp(minEditorHeight, maxEditorHeight)
                        .toDouble();

                return Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          key: const ValueKey(
                            'details-editor-sheet-scrollable',
                          ),
                          controller: sheetScrollController,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '编辑折叠说明',
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 16),
                              TextField(
                                controller: summaryController,
                                minLines: 1,
                                maxLines: null,
                                keyboardType: TextInputType.multiline,
                                textInputAction: TextInputAction.newline,
                                decoration: const InputDecoration(
                                  labelText: '折叠标题',
                                  hintText: '输入折叠标题',
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                '折叠内容（支持富文本、图片、骰子等，历史视频或投票内容会安全保留）',
                                style: textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                height: editorHeight,
                                child: Container(
                                  width: double.infinity,
                                  decoration: BoxDecoration(
                                    color: colorScheme.surfaceContainerLow,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: colorScheme.outlineVariant
                                          .withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: quill.QuillEditor(
                                    focusNode: bodyFocusNode,
                                    scrollController: bodyScrollController,
                                    controller: bodyController,
                                    config: quill.QuillEditorConfig(
                                      editorKey: bodyEditorKey,
                                      padding: const EdgeInsets.all(12),
                                      placeholder: '输入折叠内容',
                                      scrollable: true,
                                      embedBuilders:
                                          _buildDetailsBodyEmbedBuilders(
                                            readOnly: false,
                                            fallbackBuilder:
                                                const UnsupportedEmbedBuilder(
                                                  readOnly: false,
                                                ),
                                          ),
                                      unknownEmbedBuilder:
                                          const UnsupportedEmbedBuilder(
                                            readOnly: false,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              QuillComposerToolbar(
                                controller: bodyController,
                                onInsertDivider: insertBodyDivider,
                                onInsertImagePlaceholder: insertBodyImage,
                                onInsertDice: insertBodyDice,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton(
                          key: const ValueKey('details-editor-save-button'),
                          onPressed: () {
                            Navigator.of(sheetContext).pop(
                              widget.data.copyWith(
                                summary: summaryController.text,
                                bodyDeltaJson: _serializeDeltaJson(
                                  bodyController,
                                ),
                                initiallyExpanded: _expanded,
                              ),
                            );
                          },
                          child: const Text('保存'),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
      },
    );

    bodyController.removeListener(handleBodyControllerChanged);
    bodyFocusNode.removeListener(handleBodyFocusChanged);
    summaryController.dispose();
    bodyFocusNode.dispose();
    sheetScrollController.dispose();
    bodyScrollController.dispose();
    bodyController.dispose();

    if (nextData != null) {
      widget.onChanged?.call(nextData);
    }
  }

  void _toggleExpanded() {
    final nextExpanded = !_expanded;
    setState(() {
      _expanded = nextExpanded;
    });
    widget.onChanged?.call(
      widget.data.copyWith(initiallyExpanded: nextExpanded),
    );
  }

  void _insertBlockEmbedWithLineBreaks({
    required quill.QuillController controller,
    required quill.Embeddable embed,
  }) {
    final selection = controller.selection.isValid
        ? controller.selection
        : TextSelection.collapsed(
            offset: (controller.document.length - 1).clamp(
              0,
              controller.document.length,
            ),
          );
    final plainText = controller.document.toPlainText();
    final replaceLength = selection.end - selection.start;
    final hasLeadingNewline =
        selection.start == 0 || plainText[selection.start - 1] == '\n';
    final hasTrailingNewline =
        selection.end >= plainText.length || plainText[selection.end] == '\n';

    controller.replaceText(
      selection.start,
      replaceLength,
      '',
      TextSelection.collapsed(offset: selection.start),
    );

    var insertOffset = selection.start;
    if (!hasLeadingNewline) {
      controller.replaceText(
        insertOffset,
        0,
        '\n',
        TextSelection.collapsed(offset: insertOffset + 1),
      );
      insertOffset += 1;
    }

    controller.replaceText(
      insertOffset,
      0,
      embed,
      TextSelection.collapsed(offset: insertOffset + 1),
    );
    insertOffset += 1;

    if (!hasTrailingNewline) {
      controller.replaceText(
        insertOffset,
        0,
        '\n',
        TextSelection.collapsed(offset: insertOffset + 1),
      );
      insertOffset += 1;
    }

    controller.updateSelection(
      TextSelection.collapsed(offset: insertOffset),
      quill.ChangeSource.local,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final summary = widget.data.summary.trim().isEmpty
        ? ''
        : widget.data.summary.trim();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: _toggleExpanded,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          AnimatedRotation(
                            turns: _expanded ? 0.25 : 0,
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            child: Icon(
                              Icons.keyboard_arrow_right_rounded,
                              color: colorScheme.primary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              summary,
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (!widget.readOnly)
                TextButton.icon(
                  onPressed: () => _editDetails(context),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('编辑'),
                ),
              if (!widget.readOnly && widget.onRemove != null)
                IconButton(
                  onPressed: widget.onRemove,
                  tooltip: '移除折叠说明',
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _toggleExpanded,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: AnimatedCrossFade(
                  duration: const Duration(milliseconds: 180),
                  firstCurve: Curves.easeOutCubic,
                  secondCurve: Curves.easeOutCubic,
                  sizeCurve: Curves.easeOutCubic,
                  crossFadeState: _expanded
                      ? CrossFadeState.showSecond
                      : CrossFadeState.showFirst,
                  firstChild: Text(
                    '点击展开查看内容',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                  secondChild: _DetailsBodyPreview(
                    deltaJson: widget.data.bodyDeltaJson,
                    emptyText: '当前还没有补充内容。',
                    textStyle: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailsBodyPreview extends StatefulWidget {
  final List<Map<String, dynamic>> deltaJson;
  final String emptyText;
  final TextStyle? textStyle;

  const _DetailsBodyPreview({
    required this.deltaJson,
    required this.emptyText,
    this.textStyle,
  });

  @override
  State<_DetailsBodyPreview> createState() => _DetailsBodyPreviewState();
}

class _DetailsBodyPreviewState extends State<_DetailsBodyPreview> {
  late quill.QuillController _controller;
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _controller = _buildReadOnlyController(widget.deltaJson);
  }

  @override
  void didUpdateWidget(covariant _DetailsBodyPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_deltaSignature(oldWidget.deltaJson) ==
        _deltaSignature(widget.deltaJson)) {
      return;
    }

    _controller.dispose();
    _controller = _buildReadOnlyController(widget.deltaJson);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  quill.QuillController _buildReadOnlyController(
    List<Map<String, dynamic>> deltaJson,
  ) {
    return quill.QuillController(
      document: _documentFromDeltaJson(deltaJson),
      selection: const TextSelection.collapsed(offset: 0),
      readOnly: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isDeltaMeaningfullyEmpty(widget.deltaJson)) {
      return Text(widget.emptyText, style: widget.textStyle);
    }

    return AbsorbPointer(
      child: quill.QuillEditor(
        focusNode: _focusNode,
        scrollController: _scrollController,
        controller: _controller,
        config: quill.QuillEditorConfig(
          scrollable: false,
          padding: EdgeInsets.zero,
          embedBuilders: _buildDetailsBodyEmbedBuilders(
            readOnly: true,
            fallbackBuilder: const UnsupportedEmbedBuilder(readOnly: true),
          ),
          unknownEmbedBuilder: const UnsupportedEmbedBuilder(readOnly: true),
        ),
      ),
    );
  }
}

List<quill.EmbedBuilder> _buildDetailsBodyEmbedBuilders({
  required bool readOnly,
  required UnsupportedEmbedBuilder fallbackBuilder,
}) {
  return <quill.EmbedBuilder>[
    _DetailsBodyDividerEmbedBuilder(readOnly: readOnly),
    _DetailsBodyDiceEmbedBuilder(readOnly: readOnly),
    _DetailsBodyCardLinkEmbedBuilder(readOnly: readOnly),
    _DetailsBodyImageEmbedBuilder(readOnly: readOnly),
    _DetailsBodyVideoEmbedBuilder(readOnly: readOnly),
    _DetailsBodyVoteEmbedBuilder(readOnly: readOnly),
    _DetailsBodyNestedDetailsEmbedBuilder(readOnly: readOnly),
    fallbackBuilder,
  ];
}

class _DetailsBodyDividerEmbedBuilder extends quill.EmbedBuilder {
  final bool readOnly;

  const _DetailsBodyDividerEmbedBuilder({required this.readOnly});

  @override
  String get key => bluefishDividerEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final documentOffset = embedContext.node.documentOffset;
    final colorScheme = Theme.of(context).colorScheme;
    final isReadOnly = readOnly || embedContext.readOnly;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Container(
        key: const ValueKey('details-body-divider-embed'),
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
            if (!isReadOnly) ...[
              const SizedBox(width: 8),
              IconButton(
                tooltip: '移除分割线',
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  embedContext.controller.replaceText(
                    documentOffset,
                    1,
                    '',
                    TextSelection.collapsed(offset: documentOffset),
                  );
                },
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DetailsBodyDiceEmbedBuilder extends quill.EmbedBuilder {
  final bool readOnly;

  const _DetailsBodyDiceEmbedBuilder({required this.readOnly});

  @override
  String get key => bluefishDiceEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final data = BluefishDiceEmbedData.fromJsonString(
      embedContext.node.value.data as String,
    );
    final documentOffset = embedContext.node.documentOffset;
    final isReadOnly = readOnly || embedContext.readOnly;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: DiceEmbedCard(
        data: data,
        readOnly: isReadOnly,
        onChanged: isReadOnly
            ? null
            : (nextData) {
                embedContext.controller.replaceText(
                  documentOffset,
                  1,
                  BluefishDiceEmbed(nextData),
                  TextSelection.collapsed(offset: documentOffset + 1),
                );
              },
        onRemove: isReadOnly
            ? null
            : () {
                embedContext.controller.replaceText(
                  documentOffset,
                  1,
                  '',
                  TextSelection.collapsed(offset: documentOffset),
                );
              },
      ),
    );
  }
}

class _DetailsBodyCardLinkEmbedBuilder extends quill.EmbedBuilder {
  final bool readOnly;

  const _DetailsBodyCardLinkEmbedBuilder({required this.readOnly});

  @override
  String get key => bluefishCardLinkEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final data = BluefishCardLinkEmbedData.fromJsonString(
      embedContext.node.value.data as String,
    );
    final documentOffset = embedContext.node.documentOffset;
    final isReadOnly = readOnly || embedContext.readOnly;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: CardLinkEmbedCard(
        data: data,
        readOnly: isReadOnly,
        onChanged: isReadOnly
            ? null
            : (nextData) {
                embedContext.controller.replaceText(
                  documentOffset,
                  1,
                  BluefishCardLinkEmbed(nextData),
                  TextSelection.collapsed(offset: documentOffset + 1),
                );
              },
        onRemove: isReadOnly
            ? null
            : () {
                embedContext.controller.replaceText(
                  documentOffset,
                  1,
                  '',
                  TextSelection.collapsed(offset: documentOffset),
                );
              },
      ),
    );
  }
}

class _DetailsBodyImageEmbedBuilder extends quill.EmbedBuilder {
  final bool readOnly;

  const _DetailsBodyImageEmbedBuilder({required this.readOnly});

  @override
  String get key => bluefishImagePlaceholderEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final data = BluefishImagePlaceholderEmbedData.fromJsonString(
      embedContext.node.value.data as String,
    );
    final documentOffset = embedContext.node.documentOffset;
    final isReadOnly = readOnly || embedContext.readOnly;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: ImagePlaceholderEmbedCard(
        data: data,
        readOnly: isReadOnly,
        onChanged: isReadOnly
            ? null
            : (nextData) {
                embedContext.controller.replaceText(
                  documentOffset,
                  1,
                  BluefishImagePlaceholderEmbed(nextData),
                  TextSelection.collapsed(offset: documentOffset + 1),
                );
              },
        onRemove: isReadOnly
            ? null
            : () {
                embedContext.controller.replaceText(
                  documentOffset,
                  1,
                  '',
                  TextSelection.collapsed(offset: documentOffset),
                );
              },
      ),
    );
  }
}

class _DetailsBodyVideoEmbedBuilder extends quill.EmbedBuilder {
  final bool readOnly;

  const _DetailsBodyVideoEmbedBuilder({required this.readOnly});

  @override
  String get key => bluefishVideoPlaceholderEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final data = BluefishVideoPlaceholderEmbedData.fromJsonString(
      embedContext.node.value.data as String,
    );
    final documentOffset = embedContext.node.documentOffset;
    final isReadOnly = readOnly || embedContext.readOnly;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: VideoPlaceholderEmbedCard(
        data: data,
        attachment: null,
        readOnly: isReadOnly,
        onRemove: isReadOnly
            ? null
            : () {
                embedContext.controller.replaceText(
                  documentOffset,
                  1,
                  '',
                  TextSelection.collapsed(offset: documentOffset),
                );
              },
      ),
    );
  }
}

class _DetailsBodyVoteEmbedBuilder extends quill.EmbedBuilder {
  final bool readOnly;

  const _DetailsBodyVoteEmbedBuilder({required this.readOnly});

  @override
  String get key => bluefishVoteEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final data = BluefishVoteEmbedData.fromJsonString(
      embedContext.node.value.data as String,
    );
    final documentOffset = embedContext.node.documentOffset;
    final isReadOnly = readOnly || embedContext.readOnly;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: VotePlaceholderEmbedCard(
        data: data,
        readOnly: isReadOnly,
        onRemove: isReadOnly
            ? null
            : () {
                embedContext.controller.replaceText(
                  documentOffset,
                  1,
                  '',
                  TextSelection.collapsed(offset: documentOffset),
                );
              },
      ),
    );
  }
}

class _DetailsBodyNestedDetailsEmbedBuilder extends quill.EmbedBuilder {
  final bool readOnly;

  const _DetailsBodyNestedDetailsEmbedBuilder({required this.readOnly});

  @override
  String get key => bluefishDetailsEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final documentOffset = embedContext.node.documentOffset;
    final isReadOnly = readOnly || embedContext.readOnly;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: UnsupportedEmbedCard(
        data: const BluefishUnsupportedPlaceholderEmbedData(
          originalType: bluefishDetailsEmbedType,
          title: '暂不支持嵌套折叠说明',
          message: '折叠说明内的折叠说明暂时只保留原始内容，不支持继续递归编辑。',
        ),
        readOnly: isReadOnly,
        onRemove: isReadOnly
            ? null
            : () {
                embedContext.controller.replaceText(
                  documentOffset,
                  1,
                  '',
                  TextSelection.collapsed(offset: documentOffset),
                );
              },
      ),
    );
  }
}

quill.Document _documentFromDeltaJson(List<Map<String, dynamic>> deltaJson) {
  try {
    return quill.Document.fromJson(deltaJson);
  } catch (_) {
    return quill.Document();
  }
}

List<Map<String, dynamic>> _serializeDeltaJson(
  quill.QuillController controller,
) {
  final rawJson = controller.document.toDelta().toJson();
  final decoded = jsonDecode(jsonEncode(rawJson)) as List<dynamic>;
  return decoded
      .map((item) => Map<String, dynamic>.from(item as Map))
      .toList(growable: false);
}

String _deltaSignature(List<Map<String, dynamic>> deltaJson) {
  return jsonEncode(deltaJson);
}

bool _isDeltaMeaningfullyEmpty(List<Map<String, dynamic>> deltaJson) {
  for (final operation in deltaJson) {
    final insert = operation['insert'];
    if (insert is String) {
      final normalized = insert.replaceAll('\n', '').trim();
      if (normalized.isNotEmpty) {
        return false;
      }
      continue;
    }

    if (insert is Map && insert.isNotEmpty) {
      return false;
    }
  }

  return true;
}

class ImagePlaceholderEmbedCard extends StatelessWidget {
  final BluefishImagePlaceholderEmbedData data;
  final bool readOnly;
  final ValueChanged<BluefishImagePlaceholderEmbedData>? onChanged;
  final VoidCallback? onRemove;

  const ImagePlaceholderEmbedCard({
    super.key,
    required this.data,
    required this.readOnly,
    this.onChanged,
    this.onRemove,
  });

  Future<void> _editCaption(BuildContext context) async {
    final controller = TextEditingController(text: data.caption ?? '');
    final nextCaption = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('图片说明'),
          content: TextField(
            controller: controller,
            minLines: 2,
            maxLines: null,
            decoration: const InputDecoration(hintText: '可选：补一句图片说明'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(controller.text),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
    controller.dispose();

    if (nextCaption != null) {
      onChanged?.call(data.copyWith(caption: nextCaption));
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<AppSettingsViewModel?>(context)?.settings;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final caption = data.caption?.trim();
    final sourceLabel = data.sourceUrl?.trim();
    final hasSourceLabel = sourceLabel != null && sourceLabel.isNotEmpty;
    final imageProvider = hasSourceLabel
        ? resolveComposerImageProvider(sourceLabel)
        : null;
    final imageShrinkTriggerWidthFactor =
        settings?.imageShrinkTriggerWidthFactor ??
        AppSettings.defaultImageShrinkTriggerWidthFactor;
    final imageShrinkTargetWidthFactor =
        settings?.imageShrinkTargetWidthFactor ??
        AppSettings.defaultImageShrinkTargetWidthFactor;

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
                child: imageProvider == null
                    ? _ComposerImageFallback(
                        label: data.label,
                        colorScheme: colorScheme,
                        textTheme: textTheme,
                      )
                    : BluefishShrinkableImage(
                        imageProvider: imageProvider,
                        shrinkTriggerWidthFactor: imageShrinkTriggerWidthFactor,
                        shrinkTargetWidthFactor: imageShrinkTargetWidthFactor,
                        child: Image(
                          key: const ValueKey('composer-image-preview'),
                          image: imageProvider,
                          fit: BoxFit.contain,
                          alignment: Alignment.centerLeft,
                          errorBuilder: (context, error, stackTrace) {
                            return _ComposerImageFallback(
                              label: data.label,
                              colorScheme: colorScheme,
                              textTheme: textTheme,
                            );
                          },
                        ),
                      ),
              ),
            ),
            if (!readOnly)
              Positioned(
                top: 10,
                right: 10,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colorScheme.surface.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        onPressed: () => _editCaption(context),
                        tooltip: '编辑图片说明',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.edit_outlined, size: 18),
                      ),
                      if (onRemove != null)
                        IconButton(
                          onPressed: onRemove,
                          tooltip: '移除图片',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (caption != null && caption.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            caption,
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
        ],
      ],
    );
  }
}

class _ComposerImageFallback extends StatelessWidget {
  final String label;
  final ColorScheme colorScheme;
  final TextTheme textTheme;

  const _ComposerImageFallback({
    required this.label,
    required this.colorScheme,
    required this.textTheme,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.broken_image_outlined, color: colorScheme.primary),
          const SizedBox(height: 10),
          Text(
            label,
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
