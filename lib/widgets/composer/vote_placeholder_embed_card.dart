import 'package:flutter/material.dart';

import '../../models/composer/quill_embed_models.dart';
import 'composer_image_preview_provider.dart';

class VotePlaceholderEmbedCard extends StatelessWidget {
  final BluefishVoteEmbedData data;
  final bool readOnly;
  final VoidCallback? onRemove;

  const VotePlaceholderEmbedCard({
    super.key,
    required this.data,
    required this.readOnly,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final metaLabels = <String>[
      data.typeLabel,
      '${data.options.length} 个选项',
      data.normalizedUserOptionLimit == 1
          ? '单选'
          : '最多 ${data.normalizedUserOptionLimit} 项',
      if (data.deadlineDays != null) '${data.deadlineDays} 天后截止',
    ];

    return Container(
      key: const ValueKey('composer-vote-embed'),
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.title.trim().isEmpty ? '未命名投票' : data.title.trim(),
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: metaLabels
                          .map((label) => _VoteMetaChip(label: label))
                          .toList(growable: false),
                    ),
                  ],
                ),
              ),
              if (!readOnly && onRemove != null) ...[
                const SizedBox(width: 8),
                IconButton(
                  key: const ValueKey('composer-vote-remove-button'),
                  tooltip: '移除投票',
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          if (data.type == BluefishVoteType.image)
            Column(
              children: [
                for (var index = 0; index < data.options.length; index += 1)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: index == data.options.length - 1 ? 0 : 12,
                    ),
                    child: _ImageVoteOptionPreview(
                      index: index,
                      option: data.options[index],
                    ),
                  ),
              ],
            )
          else
            Column(
              children: [
                for (var index = 0; index < data.options.length; index += 1)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: index == data.options.length - 1 ? 0 : 10,
                    ),
                    child: _TextVoteOptionPreview(
                      index: index,
                      option: data.options[index],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _VoteMetaChip extends StatelessWidget {
  final String label;

  const _VoteMetaChip({required this.label});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: colorScheme.onSecondaryContainer,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _TextVoteOptionPreview extends StatelessWidget {
  final int index;
  final BluefishVoteOptionEmbedData option;

  const _TextVoteOptionPreview({required this.index, required this.option});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: colorScheme.primaryContainer,
            child: Text(
              '${index + 1}',
              style: textTheme.labelLarge?.copyWith(
                color: colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              option.text.trim().isEmpty ? '未填写选项内容' : option.text.trim(),
              style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _ImageVoteOptionPreview extends StatelessWidget {
  final int index;
  final BluefishVoteOptionEmbedData option;

  const _ImageVoteOptionPreview({required this.index, required this.option});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final imageUrl = option.imageUrl?.trim();
    final previewProvider = imageUrl == null || imageUrl.isEmpty
        ? null
        : resolveComposerImageProvider(imageUrl);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 72,
              height: 72,
              child: previewProvider == null
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHighest,
                      ),
                      child: Icon(
                        Icons.image_outlined,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    )
                  : Image(
                      image: previewProvider,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) {
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest,
                          ),
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        );
                      },
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '选项 ${index + 1}',
                  style: textTheme.labelLarge?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  option.text.trim().isEmpty ? '未填写选项内容' : option.text.trim(),
                  style: textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (option.imageLabel?.trim().isNotEmpty == true) ...[
                  const SizedBox(height: 6),
                  Text(
                    option.imageLabel!.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
