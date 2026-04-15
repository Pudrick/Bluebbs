import 'package:bluefish/models/search/single_result.dart';
import 'package:flutter/material.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:intl/intl.dart';

class ThreadSearchResultCard extends StatelessWidget {
  final SingleResult result;
  final VoidCallback? onTap;

  const ThreadSearchResultCard({super.key, required this.result, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final titleText = _plainTextFromHtml(result.titleHtml);
    final contentPreview = _plainTextFromHtml(result.contentPeek ?? '');
    final displayTime = _buildDisplayTimeText(result);

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      color: colorScheme.surfaceContainerHigh,
      child: InkWell(
        onTap: onTap,
        splashColor: colorScheme.primary.withValues(alpha: 0.08),
        highlightColor: colorScheme.primary.withValues(alpha: 0.04),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if ((result.badge ?? const <ResultBadge>[]).isNotEmpty) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final badge in result.badge!)
                      _ResultBadgePill(badge: badge),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              Text(
                titleText.isEmpty ? '无标题' : titleText,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: textTheme.titleMedium?.copyWith(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
              if (contentPreview.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  contentPreview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  _MetaItem(
                    icon: Icons.chat_bubble_outline_rounded,
                    label: '${result.replies}回复',
                  ),
                  _MetaItem(
                    icon: Icons.flash_on_rounded,
                    label: '${result.lights}亮',
                  ),
                  _MetaItem(
                    icon: Icons.thumb_up_alt_outlined,
                    label: '${result.recommends}推荐',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _MetaItem(
                          icon: Icons.account_circle_outlined,
                          label: result.posterName,
                          expandText: true,
                        ),
                        const SizedBox(height: 6),
                        _MetaItem(
                          icon: Icons.schedule_outlined,
                          label: displayTime,
                          expandText: true,
                        ),
                      ],
                    ),
                  ),
                  if (result.forumName.trim().isNotEmpty)
                    _ForumPill(
                      label: result.forumName,
                      emphasize: !result.fidCorrect,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _buildDisplayTimeText(SingleResult result) {
  final preciseTime = DateFormat('yyyy-MM-dd HH:mm:ss').format(result.postTime);
  final readable = result.publishTimeReadable.trim();
  if (readable.isEmpty || !_looksLikeReadableRelativeText(readable)) {
    return preciseTime;
  }

  return '$preciseTime ($readable)';
}

bool _looksLikeReadableRelativeText(String text) {
  return RegExp(
        r'[\u4e00-\u9fa5]|ago|just now',
        caseSensitive: false,
      ).hasMatch(text) ||
      text.contains('刚刚') ||
      text.contains('秒') ||
      text.contains('分钟') ||
      text.contains('小时') ||
      text.contains('天') ||
      text.contains('周') ||
      text.contains('月') ||
      text.contains('年') ||
      text.contains('后');
}

class _ResultBadgePill extends StatelessWidget {
  final ResultBadge badge;

  const _ResultBadgePill({required this.badge});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final resolvedColor = _parseHexColor(badge.color) ?? colorScheme.primary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: resolvedColor.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        badge.name,
        style: textTheme.labelMedium?.copyWith(
          color: resolvedColor,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _ForumPill extends StatelessWidget {
  final String label;
  final bool emphasize;

  const _ForumPill({required this.label, required this.emphasize});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final backgroundColor = emphasize
        ? colorScheme.errorContainer
        : colorScheme.surfaceContainerHighest;
    final foregroundColor = emphasize
        ? colorScheme.onErrorContainer
        : colorScheme.onSurfaceVariant;

    return Container(
      margin: const EdgeInsets.only(left: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: textTheme.labelMedium?.copyWith(
          color: foregroundColor,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _MetaItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool expandText;

  const _MetaItem({
    required this.icon,
    required this.label,
    this.expandText = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Row(
      mainAxisSize: expandText ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: colorScheme.onSurfaceVariant),
        const SizedBox(width: 6),
        if (expandText)
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          Text(
            label,
            style: textTheme.labelMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

String _plainTextFromHtml(String html) {
  final normalizedHtml = html
      .replaceAll(RegExp(r'<br\\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p\\s*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</div\\s*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</li\\s*>', caseSensitive: false), '\n');

  final rawText = html_parser.parseFragment(normalizedHtml).text ?? '';
  return rawText.replaceAll(RegExp(r'\\s+'), ' ').trim();
}

Color? _parseHexColor(String rawValue) {
  var value = rawValue.trim();
  if (value.isEmpty) {
    return null;
  }

  if (value.startsWith('0x')) {
    value = '#${value.substring(2)}';
  }
  if (!value.startsWith('#')) {
    return null;
  }

  final hex = value.substring(1);
  if (hex.length != 6 && hex.length != 8) {
    return null;
  }

  final normalized = hex.length == 6 ? 'FF$hex' : hex;

  try {
    return Color(int.parse(normalized, radix: 16));
  } on FormatException {
    return null;
  }
}
