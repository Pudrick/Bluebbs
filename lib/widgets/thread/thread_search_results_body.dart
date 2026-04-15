import 'package:bluefish/models/search/search_results.dart';
import 'package:bluefish/models/search/single_result.dart';
import 'package:bluefish/models/search/thread_search_sort.dart';
import 'package:bluefish/widgets/thread/thread_pagination_bar.dart';
import 'package:bluefish/widgets/thread/thread_search_result_card.dart';
import 'package:flutter/material.dart';

class ThreadSearchResultsBody extends StatelessWidget {
  final String? keyword;
  final ThreadSearchSort selectedSort;
  final bool isLoading;
  final String? errorMessage;
  final SearchResults? results;
  final ValueChanged<ThreadSearchSort> onSortChanged;
  final Future<void> Function() onRefresh;
  final ValueChanged<SingleResult> onOpenResult;
  final ValueChanged<int> onPageRequested;

  const ThreadSearchResultsBody({
    super.key,
    required this.keyword,
    required this.selectedSort,
    required this.isLoading,
    required this.errorMessage,
    required this.results,
    required this.onSortChanged,
    required this.onRefresh,
    required this.onOpenResult,
    required this.onPageRequested,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final resultItems = results?.metadata.results ?? const <SingleResult>[];
    final currentPage = results?.currentPage ?? 1;
    final totalPages = results?.totalPages ?? 0;
    final canPrev = !isLoading && currentPage > 1;
    final canNext = !isLoading && currentPage < totalPages;
    final hasItems = resultItems.isNotEmpty;

    return ColoredBox(
      color: colorScheme.surface,
      child: RefreshIndicator(
        onRefresh: onRefresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: _SearchSortStrip(
                  selectedSort: selectedSort,
                  onSortChanged: onSortChanged,
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                child: _ResultSummary(keyword: keyword, results: results),
              ),
            ),
            if (isLoading && !hasItems)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: _SearchLoadingState(),
              )
            else if (!hasItems && errorMessage != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _SearchErrorState(
                  message: errorMessage!,
                  onRetry: () {
                    onRefresh();
                  },
                ),
              )
            else if (!hasItems)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _SearchEmptyState(
                  keyword: keyword,
                  onRefresh: () {
                    onRefresh();
                  },
                ),
              )
            else ...[
              if (isLoading)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 6, 16, 6),
                    child: LinearProgressIndicator(
                      borderRadius: BorderRadius.all(Radius.circular(999)),
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final item = resultItems[index];

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: ThreadSearchResultCard(
                        result: item,
                        onTap: () {
                          onOpenResult(item);
                        },
                      ),
                    );
                  }, childCount: resultItems.length),
                ),
              ),
              if (totalPages > 1)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  sliver: SliverToBoxAdapter(
                    child: ThreadPaginationBar(
                      currentPage: currentPage,
                      totalPages: totalPages,
                      firstButtonLabel: '跳至首页',
                      lastButtonLabel: '跳至末页',
                      onFirst: canPrev
                          ? () {
                              onPageRequested(1);
                            }
                          : null,
                      onPrev: canPrev
                          ? () {
                              onPageRequested(currentPage - 1);
                            }
                          : null,
                      onNext: canNext
                          ? () {
                              onPageRequested(currentPage + 1);
                            }
                          : null,
                      onLast: canNext
                          ? () {
                              onPageRequested(totalPages);
                            }
                          : null,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SearchSortStrip extends StatelessWidget {
  final ThreadSearchSort selectedSort;
  final ValueChanged<ThreadSearchSort> onSortChanged;

  const _SearchSortStrip({
    required this.selectedSort,
    required this.onSortChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: ThreadSearchSort.values.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final sort = ThreadSearchSort.values[index];
          final selected = sort == selectedSort;

          return ChoiceChip(
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            showCheckmark: false,
            selected: selected,
            onSelected: (_) {
              onSortChanged(sort);
            },
            label: Text(
              _shortLabelFor(sort),
              style: textTheme.labelMedium?.copyWith(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.onSurfaceVariant,
              ),
            ),
            selectedColor: colorScheme.primaryContainer,
            backgroundColor: colorScheme.surfaceContainerHighest,
            side: BorderSide(
              color: selected
                  ? colorScheme.primary.withValues(alpha: 0.55)
                  : colorScheme.outlineVariant,
            ),
          );
        },
      ),
    );
  }

  String _shortLabelFor(ThreadSearchSort sort) {
    return switch (sort) {
      ThreadSearchSort.general => '综合',
      ThreadSearchSort.newestPublishTime => '发布时间最新',
      ThreadSearchSort.oldestPublishTime => '发布时间最早',
      ThreadSearchSort.replyTime => '回复时间',
      ThreadSearchSort.lightsInLastMonth => '亮回复数最多（近一月）',
      ThreadSearchSort.repliesInLastMonth => '回复数最多（近一月）',
    };
  }
}

class _ResultSummary extends StatelessWidget {
  final String? keyword;
  final SearchResults? results;

  const _ResultSummary({required this.keyword, required this.results});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final totalResults = results?.totalResults;
    final currentPage = results?.currentPage;
    final totalPages = results?.totalPages;

    final summaryParts = <String>[];
    if (keyword != null && keyword!.isNotEmpty) {
      summaryParts.add('"$keyword"');
    }
    if (totalResults != null) {
      summaryParts.add('共 $totalResults 条');
    }
    if (currentPage != null && totalPages != null) {
      summaryParts.add('第 $currentPage/$totalPages 页');
    }

    final summaryText = summaryParts.isEmpty
        ? '请输入关键词并搜索'
        : summaryParts.join(' · ');

    return Text(
      summaryText,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: textTheme.labelLarge?.copyWith(
        color: colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _SearchLoadingState extends StatelessWidget {
  const _SearchLoadingState();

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
              '正在搜索帖子',
              style: textTheme.titleSmall?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _SearchErrorState({required this.message, required this.onRetry});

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
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(
                Icons.search_off_rounded,
                size: 30,
                color: colorScheme.onErrorContainer,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '搜索暂时不可用',
              style: textTheme.titleSmall?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchEmptyState extends StatelessWidget {
  final String? keyword;
  final VoidCallback onRefresh;

  const _SearchEmptyState({required this.keyword, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hasKeyword = keyword != null && keyword!.isNotEmpty;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(
                Icons.manage_search_rounded,
                size: 30,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              hasKeyword ? '没有找到相关帖子' : '请输入关键词后搜索',
              style: textTheme.titleSmall?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hasKeyword ? '换个关键词，或者切换排序再试试' : '支持在标题和内容中搜索',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: onRefresh,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重新搜索'),
            ),
          ],
        ),
      ),
    );
  }
}
