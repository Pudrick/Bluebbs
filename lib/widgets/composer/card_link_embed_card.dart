import 'package:flutter/material.dart';

import '../../models/composer/quill_embed_models.dart';
import '../../services/composer/composer_link_type_codec.dart';
import 'composer_link_editor_dialog.dart';

class CardLinkEmbedCard extends StatelessWidget {
  final BluefishCardLinkEmbedData data;
  final bool readOnly;
  final ValueChanged<BluefishCardLinkEmbedData>? onChanged;
  final VoidCallback? onRemove;

  const CardLinkEmbedCard({
    super.key,
    required this.data,
    required this.readOnly,
    this.onChanged,
    this.onRemove,
  });

  Future<void> _editCardLink(BuildContext context) async {
    final result = await showComposerLinkEditorDialog(
      context: context,
      title: '编辑卡片链接',
      initialText: data.normalizedTitle,
      initialHref: data.normalizedHref,
      initialType: ComposerLinkNodeType.cardLink,
      allowedTypes: const <ComposerLinkNodeType>[ComposerLinkNodeType.cardLink],
    );
    if (result == null) {
      return;
    }

    onChanged?.call(
      data.copyWith(
        title: result.text,
        href: result.href,
        target: data.normalizedTarget,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      key: const ValueKey('composer-card-link-embed'),
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.34),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.link_rounded,
              color: colorScheme.onPrimaryContainer,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  data.normalizedTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  data.normalizedHref,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          if (!readOnly && (onChanged != null || onRemove != null)) ...[
            const SizedBox(width: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onChanged != null)
                  IconButton(
                    tooltip: '编辑卡片链接',
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      _editCardLink(context);
                    },
                    icon: const Icon(Icons.edit_outlined, size: 18),
                  ),
                if (onRemove != null)
                  IconButton(
                    tooltip: '移除卡片链接',
                    visualDensity: VisualDensity.compact,
                    onPressed: onRemove,
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
