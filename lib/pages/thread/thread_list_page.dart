import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:bluefish/models/search/search_results.dart';
import 'package:bluefish/models/search/single_result.dart';
import 'package:bluefish/models/search/thread_search_sort.dart';
import 'package:bluefish/router/app_routes.dart';
import 'package:bluefish/services/thread/thread_list_service.dart';
import 'package:bluefish/services/thread/thread_search_service.dart';
import 'package:bluefish/theme/bluefish_semantic_colors.dart';
import 'package:bluefish/viewModels/thread_list_view_model.dart';

import 'package:bluefish/widgets/thread/thread_list_body.dart';
import 'package:bluefish/widgets/thread/thread_search_results_body.dart';
import 'package:bluefish/widgets/thread/top_bar.dart';

class ThreadListPage extends StatelessWidget {
  final ThreadListViewModel? viewModel;

  const ThreadListPage({super.key, this.viewModel});

  @override
  Widget build(BuildContext context) {
    const child = _ThreadListPageScaffold();

    final currentViewModel = viewModel;
    if (currentViewModel != null) {
      return ChangeNotifierProvider<ThreadListViewModel>.value(
        value: currentViewModel,
        child: child,
      );
    }

    return ChangeNotifierProvider<ThreadListViewModel>(
      create: (context) => ThreadListViewModel.defaultList(
        service: context.read<ThreadListService>(),
      ),
      child: child,
    );
  }
}

class _DismissSearchIntent extends Intent {
  const _DismissSearchIntent();
}

class _ThreadListPageScaffold extends StatefulWidget {
  const _ThreadListPageScaffold();

  @override
  State<_ThreadListPageScaffold> createState() =>
      _ThreadListPageScaffoldState();
}

class _ThreadListPageScaffoldState extends State<_ThreadListPageScaffold> {
  final TextEditingController _searchTextController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode(
    debugLabel: 'thread_list_search',
  );

  bool _isSearchExpanded = false;
  bool _isSearchResultMode = false;
  bool _isSearchLoading = false;

  int _searchRequestToken = 0;
  int _currentSearchPage = 1;
  String? _searchKeyword;
  String? _searchErrorMessage;
  SearchResults? _searchResults;
  ThreadSearchSort _currentSearchSort = ThreadSearchSort.general;

  @override
  void dispose() {
    _searchTextController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _expandSearch() {
    if (_isSearchExpanded) {
      return;
    }

    setState(() {
      _isSearchExpanded = true;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _searchFocusNode.requestFocus();
    });
  }

  void _collapseSearch() {
    if (!_isSearchExpanded && !_isSearchResultMode) {
      return;
    }

    _searchRequestToken++;
    _searchFocusNode.unfocus();
    setState(() {
      _isSearchExpanded = false;
      _isSearchResultMode = false;
      _isSearchLoading = false;
      _currentSearchPage = 1;
      _searchKeyword = null;
      _searchErrorMessage = null;
      _searchResults = null;
      _currentSearchSort = ThreadSearchSort.general;
    });
    _searchTextController.clear();
  }

  void _toggleSearch() {
    if (_isSearchExpanded || _isSearchResultMode) {
      _collapseSearch();
      return;
    }

    _expandSearch();
  }

  Future<void> _runSearch({
    required String keyword,
    ThreadSearchSort? sort,
    int? page,
  }) async {
    final normalizedKeyword = keyword.trim();
    if (normalizedKeyword.isEmpty) {
      return;
    }

    final appliedSort = sort ?? _currentSearchSort;
    final appliedPage = page ?? _currentSearchPage;
    final requestToken = ++_searchRequestToken;

    setState(() {
      _isSearchExpanded = true;
      _isSearchResultMode = true;
      _searchKeyword = normalizedKeyword;
      _searchErrorMessage = null;
      _isSearchLoading = true;
      _currentSearchSort = appliedSort;
      _currentSearchPage = appliedPage;
    });

    final result = await context.read<ThreadSearchService>().searchThreads(
      keyword: normalizedKeyword,
      sortBy: appliedSort,
      page: appliedPage,
    );

    if (!mounted || requestToken != _searchRequestToken) {
      return;
    }

    setState(() {
      _isSearchLoading = false;
      result.when(
        success: (data) {
          _searchResults = data;
          _currentSearchPage = data.currentPage;
          _searchErrorMessage = null;
        },
        failure: (message, exception) {
          _searchResults = null;
          _searchErrorMessage = message;
        },
      );
    });
  }

  void _submitSearch(String rawKeyword) {
    final keyword = rawKeyword.trim();
    if (keyword.isEmpty) {
      return;
    }

    _searchTextController.value = TextEditingValue(
      text: keyword,
      selection: TextSelection.collapsed(offset: keyword.length),
    );
    unawaited(_runSearch(keyword: keyword, page: 1));
  }

  void _onSearchSortChanged(ThreadSearchSort nextSort) {
    if (_currentSearchSort == nextSort) {
      return;
    }

    final keyword = _searchKeyword ?? _searchTextController.text.trim();
    if (keyword.isEmpty) {
      setState(() {
        _currentSearchSort = nextSort;
        _currentSearchPage = 1;
      });
      return;
    }

    unawaited(_runSearch(keyword: keyword, sort: nextSort, page: 1));
  }

  Future<void> _refreshSearchResults() async {
    final keyword = _searchKeyword ?? _searchTextController.text.trim();
    if (keyword.isEmpty) {
      return;
    }

    await _runSearch(keyword: keyword, sort: _currentSearchSort);
  }

  void _onSearchPageRequested(int page) {
    if (_isSearchLoading) {
      return;
    }

    final keyword = _searchKeyword ?? _searchTextController.text.trim();
    final searchResults = _searchResults;
    if (keyword.isEmpty || searchResults == null) {
      return;
    }

    final totalPages = searchResults.totalPages;
    if (totalPages < 1) {
      return;
    }

    final targetPage = page.clamp(1, totalPages).toInt();
    if (targetPage == searchResults.currentPage) {
      return;
    }

    unawaited(
      _runSearch(keyword: keyword, sort: _currentSearchSort, page: targetPage),
    );
  }

  void _openSearchResultDetail(SingleResult result) {
    context.pushThreadDetail(tid: result.tid);
  }

  @override
  Widget build(BuildContext context) {
    final isSearchOverlayVisible = _isSearchExpanded && !_isSearchResultMode;
    final isSearchUiVisible = _isSearchExpanded || _isSearchResultMode;
    final scrimColor = context.semanticColors.modalBarrier.withValues(
      alpha: 0.18,
    );

    return PopScope<void>(
      canPop: !isSearchUiVisible,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && isSearchUiVisible) {
          _collapseSearch();
        }
      },
      child: Shortcuts(
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.escape): _DismissSearchIntent(),
        },
        child: Actions(
          actions: <Type, Action<Intent>>{
            _DismissSearchIntent: CallbackAction<_DismissSearchIntent>(
              onInvoke: (intent) {
                if (isSearchUiVisible) {
                  _collapseSearch();
                }
                return null;
              },
            ),
          },
          child: Scaffold(
            body: SafeArea(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      return FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(
                          scale: Tween<double>(
                            begin: 0.94,
                            end: 1,
                          ).animate(animation),
                          child: child,
                        ),
                      );
                    },
                    layoutBuilder: (currentChild, previousChildren) {
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          ...previousChildren,
                          if (currentChild != null) currentChild,
                        ],
                      );
                    },
                    child: _isSearchResultMode
                        ? ThreadSearchResultsBody(
                            key: const ValueKey(
                              'thread-list-search-results-body',
                            ),
                            keyword: _searchKeyword,
                            selectedSort: _currentSearchSort,
                            isLoading: _isSearchLoading,
                            errorMessage: _searchErrorMessage,
                            results: _searchResults,
                            onSortChanged: _onSearchSortChanged,
                            onRefresh: _refreshSearchResults,
                            onOpenResult: _openSearchResultDetail,
                            onPageRequested: _onSearchPageRequested,
                          )
                        : const TitleListPageBody(
                            key: ValueKey('thread-list-default-body'),
                          ),
                  ),
                  IgnorePointer(
                    ignoring: !isSearchOverlayVisible,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      opacity: isSearchOverlayVisible ? 1 : 0,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _collapseSearch,
                        child: ClipRect(
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
                            child: ColoredBox(color: scrimColor),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            appBar: TopBar(
              isSearchExpanded: _isSearchExpanded,
              isSearchResultMode: _isSearchResultMode,
              onSearchTap: _toggleSearch,
              onDismissSearch: _collapseSearch,
              onSearchSubmitted: _submitSearch,
              searchTextController: _searchTextController,
              searchFocusNode: _searchFocusNode,
            ),
            floatingActionButton: AnimatedSlide(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              offset: isSearchUiVisible ? const Offset(0, 1.5) : Offset.zero,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 130),
                opacity: isSearchUiVisible ? 0 : 1,
                child: IgnorePointer(
                  ignoring: isSearchUiVisible,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: FloatingActionButton(
                      key: const ValueKey('thread_list_create_thread_fab'),
                      onPressed: () {
                        context.pushCreateThread();
                      },
                      tooltip: '发表新主贴',
                      elevation: 0,
                      child: const Icon(Icons.edit_outlined, size: 20),
                    ),
                  ),
                ),
              ),
            ),
            floatingActionButtonLocation:
                FloatingActionButtonLocation.endContained,
            //TODO: add a drawer
          ),
        ),
      ),
    );
  }
}
