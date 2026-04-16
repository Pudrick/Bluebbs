import 'package:bluefish/auth/current_user_identity_controller.dart';
import 'package:bluefish/router/app_routes.dart';
import 'package:bluefish/services/user_home/user_home_service.dart';
import 'package:bluefish/viewModels/current_user_profile_view_model.dart';
import 'package:bluefish/viewModels/user_favorites_view_model.dart';
import 'package:bluefish/widgets/common/fullscreen_feedback_scaffold.dart';
import 'package:bluefish/widgets/user_home/user_home_thread_list_widget.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class UserFavoritesPage extends StatelessWidget {
  const UserFavoritesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final currentIdentity = context.watch<CurrentUserIdentityController>();
    if (!currentIdentity.isLoggedIn) {
      return const _FavoritesLoginRequiredView();
    }

    final profileEuid = context.select<CurrentUserProfileViewModel, int?>(
      (viewModel) => viewModel.profile?.euid,
    );

    return ChangeNotifierProvider<UserFavoritesViewModel>(
      create: (context) => UserFavoritesViewModel(
        service: context.read<UserHomeService>(),
        currentUserEuid: currentIdentity.currentUserEuid,
        profileEuid: profileEuid,
        currentUserPuid: currentIdentity.currentUserPuid,
      )..init(),
      child: const _UserFavoritesPageView(),
    );
  }
}

class _FavoritesLoginRequiredView extends StatelessWidget {
  const _FavoritesLoginRequiredView();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return FullscreenFeedbackScaffold(
      onBackPressed: () => context.popOrGoThreadList(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.bookmark_outline_rounded,
            size: 44,
            color: colorScheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            '登录后可查看你的收藏内容。',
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

class _UserFavoritesPageView extends StatefulWidget {
  const _UserFavoritesPageView();

  @override
  State<_UserFavoritesPageView> createState() => _UserFavoritesPageViewState();
}

class _UserFavoritesPageViewState extends State<_UserFavoritesPageView> {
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

    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      final viewModel = context.read<UserFavoritesViewModel>();
      if (!viewModel.isLoading && !viewModel.isLastPage) {
        viewModel.loadMore();
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<UserFavoritesViewModel>();
    final colorScheme = Theme.of(context).colorScheme;

    if (!viewModel.hasAttemptedInitialLoad || viewModel.isInitialLoading) {
      return FullscreenFeedbackScaffold(
        onBackPressed: () => context.popOrGoThreadList(),
        child: CircularProgressIndicator(color: colorScheme.primary),
      );
    }

    if (viewModel.hasInitialLoadError) {
      return FullscreenFeedbackScaffold(
        onBackPressed: () => context.popOrGoThreadList(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 44,
              color: colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(
              viewModel.errorMessage ?? '收藏列表加载失败，请稍后重试。',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () {
                viewModel.retryInitialLoad();
              },
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重试'),
            ),
          ],
        ),
      );
    }

    if (viewModel.threads.isEmpty) {
      return FullscreenFeedbackScaffold(
        onBackPressed: () => context.popOrGoThreadList(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.bookmarks_outlined,
              size: 44,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text('暂无收藏内容', style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          controller: _scrollController,
          slivers: [
            SliverAppBar(
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.popOrGoThreadList(),
              ),
              floating: true,
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              surfaceTintColor: Colors.transparent,
              title: const Text('收藏'),
            ),
            UserHomeThreadListWidget(
              threadsList: viewModel.threads,
              isLoading: viewModel.isLoading,
              isLastPage: viewModel.isLastPage,
              enableTitleBlurMask: false,
            ),
          ],
        ),
      ),
    );
  }
}
