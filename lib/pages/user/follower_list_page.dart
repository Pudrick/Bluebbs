import 'package:bluefish/auth/current_user_identity_controller.dart';
import 'package:bluefish/models/message/single_follower.dart';
import 'package:bluefish/router/app_navigation_extensions.dart';
import 'package:bluefish/services/message/message_follower_list_service.dart';
import 'package:bluefish/viewModels/message_follower_list_view_model.dart';
import 'package:bluefish/widgets/common/fullscreen_feedback_scaffold.dart';
import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class FollowerListPage extends StatelessWidget {
  const FollowerListPage({super.key});

  @override
  Widget build(BuildContext context) {
    final currentIdentity = context.watch<CurrentUserIdentityController>();
    if (!currentIdentity.isLoggedIn) {
      return const _FollowersLoginRequiredView();
    }

    final currentUserPuid = currentIdentity.currentUserPuid?.trim();
    if (currentUserPuid == null || currentUserPuid.isEmpty) {
      return const _FollowersIdentityMissingView();
    }

    return ChangeNotifierProvider<MessageFollowerListViewModel>(
      create: (context) => MessageFollowerListViewModel(
        service: context.read<MessageFollowerListService>(),
        puid: currentUserPuid,
      )..init(),
      child: const _FollowerListPageView(),
    );
  }
}

class _FollowersLoginRequiredView extends StatelessWidget {
  const _FollowersLoginRequiredView();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return FullscreenFeedbackScaffold(
      onBackPressed: () => context.popOrGoThreadList(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.person_add_alt_1_rounded,
            size: 44,
            color: colorScheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            '登录后可查看最近关注你的用户。',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () async {
              await context.pushLogin<void>();
            },
            icon: const Icon(Icons.login_rounded),
            label: const Text('去登录'),
          ),
        ],
      ),
    );
  }
}

class _FollowersIdentityMissingView extends StatelessWidget {
  const _FollowersIdentityMissingView();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return FullscreenFeedbackScaffold(
      onBackPressed: () => context.popOrGoThreadList(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.person_search_outlined,
            size: 44,
            color: colorScheme.error,
          ),
          const SizedBox(height: 12),
          Text(
            '当前账号信息不完整，暂时无法加载关注列表。',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ],
      ),
    );
  }
}

class _FollowerListPageView extends StatefulWidget {
  const _FollowerListPageView();

  @override
  State<_FollowerListPageView> createState() => _FollowerListPageViewState();
}

class _FollowerListPageViewState extends State<_FollowerListPageView> {
  static const double _loadMoreTriggerDistance = 180;

  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) {
      return;
    }

    final position = _scrollController.position;
    if (position.pixels < position.maxScrollExtent - _loadMoreTriggerDistance) {
      return;
    }

    final viewModel = context.read<MessageFollowerListViewModel>();
    if (!viewModel.isLoading && viewModel.hasNextPage) {
      viewModel.loadMore();
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<MessageFollowerListViewModel>();

    return Scaffold(
      appBar: AppBar(title: const Text('关注')),
      body: switch ((
        viewModel.isInitialLoading,
        viewModel.hasInitialLoadError,
        viewModel.totalCount,
      )) {
        (true, _, _) => const _FollowerLoadingState(),
        (_, true, _) => _FollowerErrorState(
          message: viewModel.errorMessage ?? '关注列表加载失败，请稍后重试。',
          onRetry: viewModel.retryInitialLoad,
        ),
        (_, _, 0) => _FollowerEmptyState(onRefresh: viewModel.refresh),
        _ => RefreshIndicator(
          onRefresh: viewModel.refresh,
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(
                child: _FollowerOverviewCard(viewModel: viewModel),
              ),
              if (viewModel.errorMessage != null)
                SliverToBoxAdapter(
                  child: _FollowerInlineError(
                    message: viewModel.errorMessage!,
                    onRetry: viewModel.refresh,
                  ),
                ),
              if (viewModel.newFollowers.isNotEmpty) ...[
                const SliverToBoxAdapter(
                  child: _FollowerSectionDivider(title: '新关注'),
                ),
                SliverList.builder(
                  itemCount: viewModel.newFollowers.length,
                  itemBuilder: (context, index) =>
                      _FollowerCard(follower: viewModel.newFollowers[index]),
                ),
              ],
              if (viewModel.oldFollowers.isNotEmpty) ...[
                const SliverToBoxAdapter(
                  child: _FollowerSectionDivider(title: '较早关注'),
                ),
                SliverList.builder(
                  itemCount: viewModel.oldFollowers.length,
                  itemBuilder: (context, index) =>
                      _FollowerCard(follower: viewModel.oldFollowers[index]),
                ),
              ],
              SliverToBoxAdapter(
                child: _FollowerFooter(
                  isLoading: viewModel.isLoading,
                  hasNextPage: viewModel.hasNextPage,
                ),
              ),
            ],
          ),
        ),
      },
    );
  }
}

class _FollowerOverviewCard extends StatelessWidget {
  final MessageFollowerListViewModel viewModel;

  const _FollowerOverviewCard({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final newFollowerCount = viewModel.newFollowers.length;
    final hasNextPage = viewModel.hasNextPage;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(28),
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
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Icon(
                    Icons.person_add_alt_1_rounded,
                    color: colorScheme.onPrimaryContainer,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        newFollowerCount > 0
                            ? '最近有 $newFollowerCount 位用户关注了你'
                            : '这里会显示最近关注你的用户',
                        style: textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        hasNextPage
                            ? '优先展示最近提醒，继续下滑还能加载更早的关注记录。'
                            : '当前已经展示到这次接口返回的最早关注记录了。',
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _FollowerMetricChip(
                  icon: Icons.notifications_active_outlined,
                  label: '新关注 ${viewModel.newFollowers.length}',
                ),
                _FollowerMetricChip(
                  icon: Icons.people_outline_rounded,
                  label: '已加载 ${viewModel.totalCount}',
                ),
                _FollowerMetricChip(
                  icon: Icons.sync_rounded,
                  label: '互关 ${viewModel.mutualFollowCount}',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FollowerMetricChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _FollowerMetricChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _FollowerInlineError extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const _FollowerInlineError({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colorScheme.errorContainer.withValues(alpha: 0.64),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, color: colorScheme.error),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onErrorContainer,
                ),
              ),
            ),
            const SizedBox(width: 10),
            TextButton(
              onPressed: () {
                onRetry();
              },
              child: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FollowerSectionDivider extends StatelessWidget {
  final String title;

  const _FollowerSectionDivider({required this.title});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Divider(color: colorScheme.outlineVariant, thickness: 1),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              title,
              style: textTheme.labelLarge?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Divider(color: colorScheme.outlineVariant, thickness: 1),
          ),
        ],
      ),
    );
  }
}

class _FollowerCard extends StatelessWidget {
  final SingleFollower follower;

  const _FollowerCard({required this.follower});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Material(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            context.pushUserHome(puid: follower.followerPuid);
          },
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.35),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  _FollowerAvatar(avatarUrl: follower.avatarUrlStr),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                follower.followerName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            _FollowerTimeBadge(
                              label: follower.relativeFollowTimeLabel,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _FollowerMetaChip(
                              icon: Icons.groups_2_outlined,
                              label: '粉丝 ${follower.theirFans}',
                            ),
                            if (follower.followedEachOther)
                              _FollowerMetaChip(
                                icon: Icons.sync_alt_rounded,
                                label: '互相关注',
                                foregroundColor:
                                    colorScheme.onTertiaryContainer,
                                backgroundColor: colorScheme.tertiaryContainer,
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '关注时间 ${follower.exactFollowTimeLabel}',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FollowerAvatar extends StatelessWidget {
  final String avatarUrl;

  const _FollowerAvatar({required this.avatarUrl});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final normalizedAvatarUrl = avatarUrl.trim();

    if (normalizedAvatarUrl.isEmpty) {
      return Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: colorScheme.primaryContainer,
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.person_rounded,
          size: 28,
          color: colorScheme.onPrimaryContainer,
        ),
      );
    }

    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: normalizedAvatarUrl,
        fit: BoxFit.cover,
        width: 56,
        height: 56,
        placeholder: (context, _) => ColoredBox(
          color: colorScheme.surfaceContainerHighest,
          child: Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colorScheme.primary,
              ),
            ),
          ),
        ),
        errorBuilder: (context, _, _) => Container(
          width: 56,
          height: 56,
          color: colorScheme.primaryContainer,
          child: Icon(
            Icons.person_rounded,
            size: 28,
            color: colorScheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}

class _FollowerTimeBadge extends StatelessWidget {
  final String label;

  const _FollowerTimeBadge({required this.label});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: colorScheme.onSecondaryContainer,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _FollowerMetaChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? foregroundColor;
  final Color? backgroundColor;

  const _FollowerMetaChip({
    required this.icon,
    required this.label,
    this.foregroundColor,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final resolvedForegroundColor =
        foregroundColor ?? colorScheme.onSurfaceVariant;
    final resolvedBackgroundColor =
        backgroundColor ?? colorScheme.surfaceContainerHighest;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: resolvedBackgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: resolvedForegroundColor),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: resolvedForegroundColor,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _FollowerFooter extends StatelessWidget {
  final bool isLoading;
  final bool hasNextPage;

  const _FollowerFooter({required this.isLoading, required this.hasNextPage});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Center(
        child: isLoading
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(
                hasNextPage ? '继续上滑加载更早关注' : '—— 后面没有了 ——',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.outline,
                ),
              ),
      ),
    );
  }
}

class _FollowerLoadingState extends StatelessWidget {
  const _FollowerLoadingState();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 30,
              height: 30,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(height: 16),
            Text(
              '正在加载关注列表',
              style: textTheme.titleSmall?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '稍等一下，最近关注你的用户马上就到。',
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FollowerErrorState extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const _FollowerErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 48,
              color: colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: textTheme.titleSmall?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () {
                onRetry();
              },
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FollowerEmptyState extends StatelessWidget {
  final Future<void> Function() onRefresh;

  const _FollowerEmptyState({required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 96),
          Icon(
            Icons.person_search_outlined,
            size: 48,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text(
            '暂时还没有关注提醒',
            textAlign: TextAlign.center,
            style: textTheme.titleSmall?.copyWith(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '下拉刷新后再来看看，也许马上就有新动态。',
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Align(
            child: FilledButton.tonalIcon(
              onPressed: () {
                onRefresh();
              },
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重新加载'),
            ),
          ),
          const SizedBox(height: 96),
        ],
      ),
    );
  }
}
