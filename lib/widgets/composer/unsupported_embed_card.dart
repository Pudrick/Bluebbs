import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;

import '../../models/composer/quill_embed_models.dart';

class UnsupportedEmbedCard extends StatelessWidget {
  final BluefishUnsupportedPlaceholderEmbedData data;
  final bool readOnly;
  final VoidCallback? onRemove;

  const UnsupportedEmbedCard({
    super.key,
    required this.data,
    required this.readOnly,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final title = data.title.trim().isEmpty ? '暂不支持的内容块' : data.title.trim();
    final message = data.message.trim().isEmpty
        ? '当前版本暂不支持直接编辑该内容，原始内容已保留。'
        : data.message.trim();

    return Container(
      key: ValueKey(
        'composer-unsupported-embed-${data.normalizedOriginalType}',
      ),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.tertiaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colorScheme.surface.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.extension_off_outlined,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      message,
                      style: textTheme.bodyMedium?.copyWith(height: 1.4),
                    ),
                  ],
                ),
              ),
              if (!readOnly && onRemove != null) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: '移除内容块',
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: BoxDecoration(
              color: colorScheme.surface.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Text(
                '类型: ${data.normalizedOriginalType}',
                style: textTheme.labelLarge?.copyWith(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class UnsupportedEmbedBuilder extends quill.EmbedBuilder {
  final bool readOnly;
  final ValueChanged<int>? onRemoved;

  const UnsupportedEmbedBuilder({required this.readOnly, this.onRemoved});

  @override
  String get key => bluefishUnsupportedPlaceholderEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final data = _resolveData(embedContext);
    final documentOffset = embedContext.node.documentOffset;
    final isReadOnly = readOnly || embedContext.readOnly;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: UnsupportedEmbedCard(
        data: data,
        readOnly: isReadOnly,
        onRemove: isReadOnly
            ? null
            : () {
                final callback = onRemoved;
                if (callback != null) {
                  callback(documentOffset);
                  return;
                }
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

  BluefishUnsupportedPlaceholderEmbedData _resolveData(
    quill.EmbedContext embedContext,
  ) {
    if (embedContext.node.value.type ==
        bluefishUnsupportedPlaceholderEmbedType) {
      final rawData = embedContext.node.value.data;
      if (rawData is String) {
        try {
          return BluefishUnsupportedPlaceholderEmbedData.fromJsonString(
            rawData,
          );
        } catch (_) {}
      }
    }

    return BluefishUnsupportedPlaceholderEmbedData.fromUnknownEmbed(
      embedContext.node.value.type,
      embedContext.node.value.data,
    );
  }
}
