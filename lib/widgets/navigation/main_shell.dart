import 'package:bluefish/models/message/unread_message_badge.dart';
import 'package:bluefish/viewModels/unread_message_badge_view_model.dart';
import 'package:bluefish/widgets/navigation/messages_nav_badge_icon.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

/// Responsive navigation shell that wraps the main content.
/// Uses NavigationBar on narrow screens (<600dp) and NavigationRail on wider screens.
class MainShell extends StatelessWidget {
  final StatefulNavigationShell navigationShell;

  const MainShell({super.key, required this.navigationShell});

  static const double _breakpoint = 600;

  @override
  Widget build(BuildContext context) {
    final badgeEntries =
        Provider.of<UnreadMessageBadgeViewModel?>(context)?.visibleBadges ??
        const <UnreadMessageBadgeEntry>[];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= _breakpoint;

        if (isWide) {
          return _buildWideLayout(context, badgeEntries);
        } else {
          return _buildNarrowLayout(context, badgeEntries);
        }
      },
    );
  }

  /// Narrow layout with bottom NavigationBar
  Widget _buildNarrowLayout(
    BuildContext context,
    List<UnreadMessageBadgeEntry> badgeEntries,
  ) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: _onDestinationSelected,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.forum_outlined),
            selectedIcon: Icon(Icons.forum),
            label: '贴子列表',
          ),
          NavigationDestination(
            icon: MessagesNavBadgeIcon(selected: false, badges: badgeEntries),
            selectedIcon: MessagesNavBadgeIcon(
              selected: true,
              badges: badgeEntries,
            ),
            label: '消息',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: '我',
          ),
        ],
      ),
    );
  }

  /// Wide layout with side NavigationRail
  Widget _buildWideLayout(
    BuildContext context,
    List<UnreadMessageBadgeEntry> badgeEntries,
  ) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: navigationShell.currentIndex,
            onDestinationSelected: _onDestinationSelected,
            labelType: NavigationRailLabelType.all,
            backgroundColor: colorScheme.surfaceContainerLow,
            destinations: [
              const NavigationRailDestination(
                icon: Icon(Icons.forum_outlined),
                selectedIcon: Icon(Icons.forum),
                label: Text('贴子列表'),
              ),
              NavigationRailDestination(
                icon: MessagesNavBadgeIcon(
                  selected: false,
                  badges: badgeEntries,
                ),
                selectedIcon: MessagesNavBadgeIcon(
                  selected: true,
                  badges: badgeEntries,
                ),
                label: const Text('消息'),
              ),
              const NavigationRailDestination(
                icon: Icon(Icons.person_outline),
                selectedIcon: Icon(Icons.person),
                label: Text('我'),
              ),
            ],
          ),
          const VerticalDivider(thickness: 1, width: 1),
          Expanded(child: navigationShell),
        ],
      ),
    );
  }

  void _onDestinationSelected(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }
}
