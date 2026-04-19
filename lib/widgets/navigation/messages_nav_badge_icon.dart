import 'package:bluefish/models/message/unread_message_badge.dart';
import 'package:flutter/material.dart';

class MessagesNavBadgeIcon extends StatelessWidget {
  final bool selected;
  final List<UnreadMessageBadgeEntry> badges;

  const MessagesNavBadgeIcon({
    super.key,
    required this.selected,
    required this.badges,
  });

  @override
  Widget build(BuildContext context) {
    final icon = Icon(selected ? Icons.mail : Icons.mail_outline, size: 24);
    if (badges.isEmpty) {
      return icon;
    }
    final badgeBoxWidth = badges.length > 2 ? 40.0 : 22.0;

    return SizedBox(
      width: 42,
      height: 34,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: 0, bottom: 0, child: icon),
          Positioned(
            top: badges.length > 2 ? -4 : -1,
            right: -3,
            child: SizedBox(
              width: badgeBoxWidth,
              child: Wrap(
                spacing: 2,
                runSpacing: 2,
                alignment: WrapAlignment.end,
                children: [
                  for (final badge in badges)
                    _MessagesNavBadgePill(entry: badge),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MessagesNavBadgePill extends StatelessWidget {
  final UnreadMessageBadgeEntry entry;

  const _MessagesNavBadgePill({required this.entry});

  @override
  Widget build(BuildContext context) {
    const foregroundColor = Colors.white;

    return Container(
      key: ValueKey<String>('messages-nav-badge-${entry.kind.name}'),
      constraints: const BoxConstraints(minWidth: 15),
      height: 13,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: _backgroundColorFor(entry.kind),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.8)),
      ),
      alignment: Alignment.center,
      child: Text(
        entry.label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: foregroundColor,
          fontWeight: FontWeight.w800,
          fontSize: 8,
          height: 1,
        ),
      ),
    );
  }

  Color _backgroundColorFor(UnreadMessageBadgeKind kind) {
    return switch (kind) {
      UnreadMessageBadgeKind.reply => const Color(0xFFD32F2F),
      UnreadMessageBadgeKind.light => const Color(0xFFEF6C00),
      UnreadMessageBadgeKind.follow => const Color(0xFF1976D2),
      UnreadMessageBadgeKind.privateMessage => const Color(0xFF6B7280),
    };
  }
}
