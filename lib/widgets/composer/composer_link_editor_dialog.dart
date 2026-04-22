import 'package:flutter/material.dart';

import '../../services/composer/composer_link_type_codec.dart';

class ComposerLinkEditorResult {
  final String text;
  final String href;
  final ComposerLinkNodeType type;

  const ComposerLinkEditorResult({
    required this.text,
    required this.href,
    required this.type,
  });
}

Future<ComposerLinkEditorResult?> showComposerLinkEditorDialog({
  required BuildContext context,
  required String initialText,
  required String initialHref,
  required ComposerLinkNodeType initialType,
  String title = '插入链接',
  Iterable<ComposerLinkNodeType>? allowedTypes,
}) {
  return showDialog<ComposerLinkEditorResult>(
    context: context,
    builder: (dialogContext) {
      return _ComposerLinkEditorDialog(
        title: title,
        initialText: initialText,
        initialHref: initialHref,
        initialType: initialType,
        allowedTypes: (allowedTypes ?? ComposerLinkNodeType.values).toList(
          growable: false,
        ),
      );
    },
  );
}

class _ComposerLinkEditorDialog extends StatefulWidget {
  final String title;
  final String initialText;
  final String initialHref;
  final ComposerLinkNodeType initialType;
  final List<ComposerLinkNodeType> allowedTypes;

  const _ComposerLinkEditorDialog({
    required this.title,
    required this.initialText,
    required this.initialHref,
    required this.initialType,
    required this.allowedTypes,
  });

  @override
  State<_ComposerLinkEditorDialog> createState() =>
      _ComposerLinkEditorDialogState();
}

class _ComposerLinkEditorDialogState extends State<_ComposerLinkEditorDialog> {
  late final TextEditingController _textController;
  late final TextEditingController _hrefController;
  late ComposerLinkNodeType _selectedType;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: widget.initialText);
    _hrefController = TextEditingController(text: widget.initialHref);
    _selectedType = widget.allowedTypes.contains(widget.initialType)
        ? widget.initialType
        : widget.allowedTypes.first;
  }

  @override
  void dispose() {
    _textController.dispose();
    _hrefController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canSubmit =
        _textController.text.trim().isNotEmpty &&
        _hrefController.text.trim().isNotEmpty;
    final isCardLink = _selectedType == ComposerLinkNodeType.cardLink;
    final textLabel = isCardLink ? '链接标题' : '显示文本';
    final textHint = isCardLink ? '请输入链接标题' : '请输入链接文本';

    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('composer-link-text-field'),
            controller: _textController,
            decoration: InputDecoration(
              labelText: textLabel,
              hintText: textHint,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('composer-link-href-field'),
            controller: _hrefController,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: '链接地址',
              hintText: 'https://example.com',
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (widget.allowedTypes.length > 1) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '链接类型',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 240),
              child: SegmentedButton<ComposerLinkNodeType>(
                key: const ValueKey('composer-link-type-segmented'),
                showSelectedIcon: false,
                segments: widget.allowedTypes
                    .map(
                      (type) => ButtonSegment<ComposerLinkNodeType>(
                        value: type,
                        label: Text(
                          type == ComposerLinkNodeType.cardLink
                              ? '卡片链接'
                              : '文字链接',
                        ),
                        icon: Icon(
                          type == ComposerLinkNodeType.cardLink
                              ? Icons.view_agenda_outlined
                              : Icons.link_rounded,
                        ),
                      ),
                    )
                    .toList(growable: false),
                selected: <ComposerLinkNodeType>{_selectedType},
                onSelectionChanged: (selection) {
                  if (selection.isEmpty) {
                    return;
                  }

                  setState(() {
                    _selectedType = selection.first;
                  });
                },
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: canSubmit
              ? () {
                  Navigator.of(context).pop(
                    ComposerLinkEditorResult(
                      text: _textController.text.trim(),
                      href: _hrefController.text.trim(),
                      type: _selectedType,
                    ),
                  );
                }
              : null,
          child: const Text('确定'),
        ),
      ],
    );
  }
}
