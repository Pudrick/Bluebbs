import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/composer/composer_emotion_catalog.dart';
import '../../models/composer/quill_embed_models.dart';
import '../../services/composer/composer_link_type_codec.dart';
import '../../viewModels/composer_emotion_catalog_controller.dart';
import 'composer_link_editor_dialog.dart';
import 'composer_emotion_picker_sheet.dart';
import 'quill_color_picker_dialog.dart';

const quill.QuillSimpleToolbarButtonOptions _toolbarButtonOptions =
    quill.QuillSimpleToolbarButtonOptions();
const double _toolbarButtonSpacing = 4;
const Duration _toolbarAnimationDuration = Duration(milliseconds: 220);
const Curve _toolbarAnimationCurve = Curves.easeOutCubic;
const String _unsupportedFormatWarningDismissedPreferenceKey =
    'composer.unsupported_format_warning_dismissed';

class QuillComposerToolbar extends StatefulWidget {
  final quill.QuillController controller;
  final VoidCallback onInsertDivider;
  final VoidCallback onInsertImagePlaceholder;
  final VoidCallback? onInsertDetails;
  final VoidCallback? onInsertDice;
  final VoidCallback? onInsertVideoPlaceholder;
  final VoidCallback? onInsertVote;
  final bool showBackgroundColorButton;

  const QuillComposerToolbar({
    super.key,
    required this.controller,
    required this.onInsertDivider,
    required this.onInsertImagePlaceholder,
    this.onInsertDetails,
    this.onInsertDice,
    this.onInsertVideoPlaceholder,
    this.onInsertVote,
    this.showBackgroundColorButton = true,
  });

  @override
  State<QuillComposerToolbar> createState() => _QuillComposerToolbarState();
}

class _QuillComposerToolbarState extends State<QuillComposerToolbar> {
  bool _isExpanded = false;
  bool _hasShownUnsupportedFormatWarning = false;
  bool _isShowingUnsupportedFormatWarning = false;
  ComposerEmotionCatalogController? _fallbackEmotionCatalogController;

  Future<void> _openColorPicker(
    quill.QuillController controller,
    bool isBackground,
  ) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await showComposerQuillColorPickerDialog(
      context: context,
      controller: controller,
      isBackground: isBackground,
    );
  }

  void _toggleExpanded() {
    final nextIsExpanded = !_isExpanded;
    setState(() {
      _isExpanded = nextIsExpanded;
    });

    if (nextIsExpanded) {
      unawaited(_showUnsupportedFormatWarningIfNeeded());
    }
  }

  Future<void> _showUnsupportedFormatWarningIfNeeded() async {
    if (_hasShownUnsupportedFormatWarning ||
        _isShowingUnsupportedFormatWarning) {
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final hasDismissed =
        prefs.getBool(_unsupportedFormatWarningDismissedPreferenceKey) ?? false;
    if (hasDismissed || !mounted || !_isExpanded) {
      return;
    }

    _hasShownUnsupportedFormatWarning = true;
    _isShowingUnsupportedFormatWarning = true;
    final doNotShowAgain = await _showUnsupportedFormatWarningDialog();
    _isShowingUnsupportedFormatWarning = false;

    if (doNotShowAgain) {
      await prefs.setBool(
        _unsupportedFormatWarningDismissedPreferenceKey,
        true,
      );
    }
  }

  Future<bool> _showUnsupportedFormatWarningDialog() async {
    var doNotShowAgain = false;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              key: const ValueKey('composer_unsupported_format_warning_dialog'),
              title: const Text('非兼容格式提示'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('这类格式在官方客户端及网页端可能无法正常显示'),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    key: const ValueKey(
                      'composer_unsupported_format_warning_do_not_show',
                    ),
                    value: doNotShowAgain,
                    onChanged: (value) {
                      setDialogState(() {
                        doNotShowAgain = value ?? false;
                      });
                    },
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('不再显示'),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  key: const ValueKey(
                    'composer_unsupported_format_warning_confirm_button',
                  ),
                  onPressed: () {
                    Navigator.of(dialogContext).pop(doNotShowAgain);
                  },
                  child: const Text('知道了'),
                ),
              ],
            );
          },
        );
      },
    );

    return result ?? false;
  }

  VoidCallback _wrapBlockEmbedInsertionForPlatform(VoidCallback action) {
    return () {
      if (Theme.of(context).platform == TargetPlatform.android) {
        FocusManager.instance.primaryFocus?.unfocus();
      }
      action();
    };
  }

  Future<void> _openEmotionPickerSheet() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final emotionController = _resolveEmotionCatalogController();
    await showComposerEmotionPickerSheet(
      context: context,
      catalogController: emotionController,
      onSelected: _insertEmotion,
      closeOnSelect: false,
    );
  }

  ComposerEmotionCatalogController _resolveEmotionCatalogController() {
    try {
      return context.read<ComposerEmotionCatalogController>();
    } on ProviderNotFoundException {
      return _fallbackEmotionCatalogController ??=
          ComposerEmotionCatalogController();
    }
  }

  void _insertEmotion(ComposerEmotion emotion) {
    final attachmentId = _createEmotionAttachmentId();
    _insertBlockEmbedWithLineBreaks(
      BluefishImagePlaceholderEmbed(
        BluefishImagePlaceholderEmbedData(
          attachmentId: attachmentId,
          label: emotion.title,
          sourceUrl: emotion.url,
        ),
      ),
    );
  }

  void _insertBlockEmbedWithLineBreaks(quill.Embeddable embed) {
    final selection = _normalizedSelection();
    final plainText = widget.controller.document.toPlainText();
    final replaceLength = selection.end - selection.start;
    final hasLeadingNewline =
        selection.start == 0 || plainText[selection.start - 1] == '\n';
    final hasTrailingNewline =
        selection.end >= plainText.length || plainText[selection.end] == '\n';

    widget.controller.replaceText(
      selection.start,
      replaceLength,
      '',
      TextSelection.collapsed(offset: selection.start),
    );

    var insertOffset = selection.start;
    if (!hasLeadingNewline) {
      widget.controller.replaceText(
        insertOffset,
        0,
        '\n',
        TextSelection.collapsed(offset: insertOffset + 1),
      );
      insertOffset += 1;
    }

    widget.controller.replaceText(
      insertOffset,
      0,
      embed,
      TextSelection.collapsed(offset: insertOffset + 1),
    );
    insertOffset += 1;

    if (!hasTrailingNewline) {
      widget.controller.replaceText(
        insertOffset,
        0,
        '\n',
        TextSelection.collapsed(offset: insertOffset + 1),
      );
      insertOffset += 1;
    }

    widget.controller.updateSelection(
      TextSelection.collapsed(offset: insertOffset),
      quill.ChangeSource.local,
    );
  }

  TextSelection _normalizedSelection() {
    final documentLength = widget.controller.document.length;
    final maxOffset = (documentLength - 1).clamp(0, documentLength).toInt();
    final selection = widget.controller.selection;
    if (!selection.isValid) {
      return TextSelection.collapsed(offset: maxOffset);
    }

    final start = selection.start.clamp(0, maxOffset).toInt();
    final end = selection.end.clamp(start, maxOffset).toInt();
    return TextSelection(
      baseOffset: start,
      extentOffset: end,
      affinity: selection.affinity,
      isDirectional: selection.isDirectional,
    );
  }

  String _createEmotionAttachmentId() {
    _composerEmotionAttachmentCounter += 1;
    return 'emotion-attachment-${DateTime.now().microsecondsSinceEpoch}-$_composerEmotionAttachmentCounter';
  }

  Widget _buildToggleStyleButton({
    required quill.Attribute attribute,
    required quill.QuillToolbarToggleStyleButtonOptions options,
  }) {
    return quill.QuillToolbarToggleStyleButton(
      controller: widget.controller,
      attribute: attribute,
      options: options,
      baseOptions: _toolbarButtonOptions.base,
    );
  }

  Widget _buildHistoryButton({
    required bool isUndo,
    required quill.QuillToolbarHistoryButtonOptions options,
  }) {
    return quill.QuillToolbarHistoryButton(
      controller: widget.controller,
      isUndo: isUndo,
      options: options,
      baseOptions: _toolbarButtonOptions.base,
    );
  }

  Widget _buildIndentButton({
    required bool isIncrease,
    required quill.QuillToolbarIndentButtonOptions options,
  }) {
    return quill.QuillToolbarIndentButton(
      controller: widget.controller,
      isIncrease: isIncrease,
      options: options,
      baseOptions: _toolbarButtonOptions.base,
    );
  }

  Widget _buildCustomActionButton({
    required VoidCallback onPressed,
    required IconData icon,
    required String tooltip,
  }) {
    return quill.QuillToolbarCustomButton(
      controller: widget.controller,
      options: quill.QuillToolbarCustomButtonOptions(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: Icon(icon, size: 18),
      ),
      baseOptions: _toolbarButtonOptions.base,
    );
  }

  Widget _buildPrimaryFormattingStrip() {
    return Wrap(
      spacing: _toolbarButtonSpacing,
      runSpacing: _toolbarButtonSpacing,
      children: [
        _buildCustomActionButton(
          onPressed: () {
            unawaited(_openEmotionPickerSheet());
          },
          icon: Icons.emoji_emotions_outlined,
          tooltip: '表情',
        ),
        _buildToggleStyleButton(
          attribute: quill.Attribute.bold,
          options: _toolbarButtonOptions.bold,
        ),
        _buildToggleStyleButton(
          attribute: quill.Attribute.italic,
          options: _toolbarButtonOptions.italic,
        ),
        quill.QuillToolbarSelectHeaderStyleButtons(
          controller: widget.controller,
          options: const quill.QuillToolbarSelectHeaderStyleButtonsOptions(
            attributes: [quill.Attribute.h1, quill.Attribute.h2],
          ),
          baseOptions: _toolbarButtonOptions.base,
        ),
        _buildToggleStyleButton(
          attribute: quill.Attribute.underline,
          options: _toolbarButtonOptions.underLine,
        ),
        _buildToggleStyleButton(
          attribute: quill.Attribute.strikeThrough,
          options: _toolbarButtonOptions.strikeThrough,
        ),
        _buildToggleStyleButton(
          attribute: quill.Attribute.ol,
          options: _toolbarButtonOptions.listNumbers,
        ),
        _buildToggleStyleButton(
          attribute: quill.Attribute.ul,
          options: _toolbarButtonOptions.listBullets,
        ),
        _buildToggleStyleButton(
          attribute: quill.Attribute.leftAlignment,
          options: const quill.QuillToolbarToggleStyleButtonOptions(),
        ),
        _buildToggleStyleButton(
          attribute: quill.Attribute.centerAlignment,
          options: const quill.QuillToolbarToggleStyleButtonOptions(),
        ),
        _buildToggleStyleButton(
          attribute: quill.Attribute.rightAlignment,
          options: const quill.QuillToolbarToggleStyleButtonOptions(),
        ),
        quill.QuillToolbarColorButton(
          controller: widget.controller,
          isBackground: false,
          options: quill.QuillToolbarColorButtonOptions(
            customOnPressedCallback: _openColorPicker,
          ),
          baseOptions: _toolbarButtonOptions.base,
        ),
        if (widget.showBackgroundColorButton)
          quill.QuillToolbarColorButton(
            controller: widget.controller,
            isBackground: true,
            options: quill.QuillToolbarColorButtonOptions(
              customOnPressedCallback: _openColorPicker,
            ),
            baseOptions: _toolbarButtonOptions.base,
          ),
        _buildCustomActionButton(
          onPressed: widget.onInsertDivider,
          icon: Icons.horizontal_rule_rounded,
          tooltip: '分割线',
        ),
        _buildCustomActionButton(
          onPressed: widget.onInsertImagePlaceholder,
          icon: Icons.image_outlined,
          tooltip: '图片',
        ),
        _buildCustomActionButton(
          onPressed: () {
            _openLinkEditorDialog();
          },
          icon: Icons.link,
          tooltip: '链接',
        ),
        if (widget.onInsertVote != null)
          _buildCustomActionButton(
            onPressed: widget.onInsertVote!,
            icon: Icons.bar_chart_rounded,
            tooltip: '投票',
          ),
        if (widget.onInsertVideoPlaceholder != null)
          _buildCustomActionButton(
            onPressed: widget.onInsertVideoPlaceholder!,
            icon: Icons.smart_display_outlined,
            tooltip: '视频',
          ),
        _buildHistoryButton(
          isUndo: true,
          options: _toolbarButtonOptions.undoHistory,
        ),
        _buildHistoryButton(
          isUndo: false,
          options: _toolbarButtonOptions.redoHistory,
        ),
      ],
    );
  }

  Widget _buildExpandedFormattingPanel() {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.28),
        ),
      ),
      child: Wrap(
        spacing: _toolbarButtonSpacing,
        runSpacing: _toolbarButtonSpacing,
        children: [
          quill.QuillToolbarClearFormatButton(
            controller: widget.controller,
            options: _toolbarButtonOptions.clearFormat,
            baseOptions: _toolbarButtonOptions.base,
          ),
          _buildToggleStyleButton(
            attribute: quill.Attribute.blockQuote,
            options: _toolbarButtonOptions.quote,
          ),
          _buildIndentButton(
            isIncrease: true,
            options: _toolbarButtonOptions.indentIncrease,
          ),
          _buildIndentButton(
            isIncrease: false,
            options: _toolbarButtonOptions.indentDecrease,
          ),
          if (widget.onInsertDetails != null)
            _buildCustomActionButton(
              onPressed: _wrapBlockEmbedInsertionForPlatform(
                widget.onInsertDetails!,
              ),
              icon: Icons.unfold_more_rounded,
              tooltip: '折叠说明',
            ),
          if (widget.onInsertDice != null)
            _buildCustomActionButton(
              onPressed: _wrapBlockEmbedInsertionForPlatform(
                widget.onInsertDice!,
              ),
              icon: Icons.casino_outlined,
              tooltip: '骰子',
            ),
        ],
      ),
    );
  }

  Future<void> _openLinkEditorDialog() async {
    final initialTextLink = quill.QuillTextLink.prepare(widget.controller);
    final decodedHref = ComposerLinkTypeCodec.decodeHref(initialTextLink.link);
    final dialogResult = await showComposerLinkEditorDialog(
      context: context,
      initialText: initialTextLink.text,
      initialHref: decodedHref.href,
      initialType: decodedHref.type,
    );

    if (dialogResult == null) {
      return;
    }

    if (dialogResult.type == ComposerLinkNodeType.cardLink) {
      _insertBlockEmbedWithLineBreaks(
        BluefishCardLinkEmbed(
          BluefishCardLinkEmbedData(
            title: dialogResult.text,
            href: dialogResult.href,
          ),
        ),
      );
      return;
    }

    quill.QuillTextLink(
      dialogResult.text,
      dialogResult.href,
    ).submit(widget.controller);
  }

  @override
  void dispose() {
    _fallbackEmotionCatalogController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '编辑工具',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              TextButton.icon(
                onPressed: _toggleExpanded,
                icon: AnimatedRotation(
                  turns: _isExpanded ? 0.5 : 0,
                  duration: _toolbarAnimationDuration,
                  curve: _toolbarAnimationCurve,
                  child: const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                  ),
                ),
                label: AnimatedSwitcher(
                  duration: _toolbarAnimationDuration,
                  switchInCurve: _toolbarAnimationCurve,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    return FadeTransition(opacity: animation, child: child);
                  },
                  child: Text(
                    _isExpanded ? '收起非兼容格式' : '展开非兼容格式',
                    key: ValueKey<bool>(_isExpanded),
                  ),
                ),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _buildPrimaryFormattingStrip(),
          const SizedBox(height: 12),
          AnimatedCrossFade(
            firstChild: const SizedBox.shrink(),
            secondChild: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _buildExpandedFormattingPanel(),
            ),
            crossFadeState: _isExpanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: _toolbarAnimationDuration,
            firstCurve: _toolbarAnimationCurve,
            secondCurve: _toolbarAnimationCurve,
            sizeCurve: _toolbarAnimationCurve,
            alignment: Alignment.topLeft,
          ),
        ],
      ),
    );
  }
}

int _composerEmotionAttachmentCounter = 0;
