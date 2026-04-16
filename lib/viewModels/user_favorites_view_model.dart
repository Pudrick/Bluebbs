import 'package:bluefish/models/user_home/user_home.dart';
import 'package:bluefish/models/user_home/user_home_thread_title.dart';
import 'package:bluefish/services/user_home/user_home_service.dart';
import 'package:flutter/foundation.dart';

class UserFavoritesViewModel extends ChangeNotifier {
  final UserHomeService _service;
  final int? _currentUserEuid;
  final int? _profileEuid;
  final String? _currentUserPuid;

  List<UserHomeThreadTitle> _threads = const [];
  bool _isLoading = false;
  bool _isLastPage = false;
  String? _errorMessage;
  int _nextPage = 1;
  String? _resolvedEuid;
  bool _hasAttemptedInitialLoad = false;

  UserFavoritesViewModel({
    required UserHomeService service,
    required int? currentUserEuid,
    required int? profileEuid,
    required String? currentUserPuid,
  }) : _service = service,
       _currentUserEuid = currentUserEuid,
       _profileEuid = profileEuid,
       _currentUserPuid = currentUserPuid;

  List<UserHomeThreadTitle> get threads => _threads;
  bool get isLoading => _isLoading;
  bool get isLastPage => _isLastPage;
  String? get errorMessage => _errorMessage;
  bool get hasInitialLoadError => _threads.isEmpty && _errorMessage != null;
  bool get isInitialLoading => _threads.isEmpty && _isLoading;
  bool get hasAttemptedInitialLoad => _hasAttemptedInitialLoad;

  Future<void> init() async {
    if (_hasAttemptedInitialLoad) {
      return;
    }

    _hasAttemptedInitialLoad = true;
    await refresh();
  }

  Future<void> refresh() async {
    if (_isLoading) {
      return;
    }

    _threads = const [];
    _isLastPage = false;
    _errorMessage = null;
    _nextPage = 1;
    _resolvedEuid = null;
    notifyListeners();

    await loadMore();
  }

  Future<void> retryInitialLoad() {
    return refresh();
  }

  Future<void> loadMore() async {
    if (_isLoading || _isLastPage) {
      return;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final authorEuid = await _resolveAuthorEuid();
      if (authorEuid == null) {
        _errorMessage = '未能解析当前用户身份，无法加载收藏列表。';
        _isLastPage = true;
        return;
      }

      final (
        threads: loadedThreads,
        rawCount: rawCount,
        totalElements: totalElements,
        page: page,
        pageSize: pageSize,
        totalPage: totalPage,
      ) = await _service.loadFavoritesPage(
        authorEuid: authorEuid,
        page: _nextPage,
      );

      _threads = [..._threads, ...loadedThreads];

      final hasNextPage = _hasNextPage(
        page: page,
        pageSize: pageSize,
        totalElements: totalElements,
        totalPage: totalPage,
        rawCount: rawCount,
      );

      if (hasNextPage) {
        _nextPage = page + 1;
      } else {
        _isLastPage = true;
      }
    } catch (error, stackTrace) {
      debugPrint('Failed to load favorites page: $error');
      debugPrintStack(stackTrace: stackTrace);
      _errorMessage = '收藏列表加载失败，请稍后重试。';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<String?> _resolveAuthorEuid() async {
    final cached = _resolvedEuid;
    if (cached != null && cached.trim().isNotEmpty) {
      return cached;
    }

    if (_currentUserEuid != null) {
      _resolvedEuid = _currentUserEuid.toString();
      return _resolvedEuid;
    }

    if (_profileEuid != null) {
      _resolvedEuid = _profileEuid.toString();
      return _resolvedEuid;
    }

    final puid = _currentUserPuid?.trim();
    if (puid == null || puid.isEmpty) {
      return null;
    }

    try {
      final home = await _service.getAuthorHomeByPuid(puid);
      _resolvedEuid = home.euid;
      return _resolvedEuid;
    } catch (error, stackTrace) {
      debugPrint('Failed to resolve euid from puid: $error');
      debugPrintStack(stackTrace: stackTrace);
      return null;
    }
  }

  bool _hasNextPage({
    required int page,
    required int pageSize,
    required int totalElements,
    required int totalPage,
    required int rawCount,
  }) {
    final hasValidMeta =
        page > 0 && pageSize > 0 && totalElements >= 0 && totalPage > 0;
    if (hasValidMeta) {
      return page < totalPage && page * pageSize < totalElements;
    }

    // Fallback to page-size-based strategy when response metadata is invalid.
    return rawCount >= UserHome.threadPageSize;
  }
}
