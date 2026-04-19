import 'package:bluefish/models/message/single_follower.dart';
import 'package:bluefish/services/message/message_follower_list_service.dart';
import 'package:flutter/foundation.dart';

class MessageFollowerListViewModel extends ChangeNotifier {
  final MessageFollowerListService _service;
  final String puid;

  MessageFollowerListViewModel({
    required MessageFollowerListService service,
    required this.puid,
  }) : _service = service;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _hasAttemptedInitialLoad = false;
  bool get hasAttemptedInitialLoad => _hasAttemptedInitialLoad;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  bool _isLastPage = false;
  bool get isLastPage => _isLastPage;
  bool get hasNextPage => !_isLastPage;

  String? _nextPageStr;

  List<SingleFollower> _newFollowers = const <SingleFollower>[];
  List<SingleFollower> get newFollowers => _newFollowers;

  List<SingleFollower> _oldFollowers = const <SingleFollower>[];
  List<SingleFollower> get oldFollowers => _oldFollowers;

  int get totalCount => _newFollowers.length + _oldFollowers.length;

  int get mutualFollowCount => [
    ..._newFollowers,
    ..._oldFollowers,
  ].where((follower) => follower.followedEachOther).length;

  bool get isInitialLoading => _isLoading && !_hasAttemptedInitialLoad;

  bool get hasInitialLoadError =>
      _hasAttemptedInitialLoad &&
      _errorMessage != null &&
      totalCount == 0 &&
      !_isLoading;

  Future<void> init() async {
    await refresh();
  }

  Future<void> refresh() async {
    if (_isLoading) {
      return;
    }
    await _fetchPage(reset: true, pageStr: null);
  }

  Future<void> retryInitialLoad() async {
    await refresh();
  }

  Future<void> loadMore() async {
    if (_isLoading || _isLastPage) {
      return;
    }

    final nextPageStr = _nextPageStr?.trim();
    if (nextPageStr == null || nextPageStr.isEmpty) {
      _isLastPage = true;
      notifyListeners();
      return;
    }

    await _fetchPage(reset: false, pageStr: nextPageStr);
  }

  Future<void> _fetchPage({
    required bool reset,
    required String? pageStr,
  }) async {
    final hadExistingData = totalCount > 0;
    _isLoading = true;
    if (reset && !hadExistingData) {
      _errorMessage = null;
    }
    notifyListeners();

    try {
      final result = await _service.fetchList(puid: puid, pageStr: pageStr);
      final effectiveHasNextPage =
          result.hasNextPage && result.oldFollowers.isNotEmpty;
      final normalizedPageStr = result.pageStr.trim();

      if (reset) {
        _newFollowers = result.newFollowers;
        _oldFollowers = result.oldFollowers;
      } else {
        _newFollowers = _mergeFollowers(_newFollowers, result.newFollowers);
        _oldFollowers = _mergeFollowers(_oldFollowers, result.oldFollowers);
      }

      _nextPageStr = normalizedPageStr.isEmpty ? null : normalizedPageStr;
      _isLastPage = !effectiveHasNextPage || _nextPageStr == null;
      _errorMessage = null;
    } catch (error, stackTrace) {
      _errorMessage = switch ((reset, hadExistingData)) {
        (true, false) => '关注列表加载失败，请稍后重试。',
        (true, true) => '刷新关注列表失败，请稍后重试。',
        (false, _) => '加载更多关注失败，请稍后重试。',
      };
      debugPrint('Failed to fetch follower list: $error');
      debugPrintStack(stackTrace: stackTrace);
    } finally {
      _isLoading = false;
      _hasAttemptedInitialLoad = true;
      notifyListeners();
    }
  }

  List<SingleFollower> _mergeFollowers(
    List<SingleFollower> current,
    List<SingleFollower> incoming,
  ) {
    final seenIds = <int>{};
    final merged = <SingleFollower>[];

    for (final follower in [...current, ...incoming]) {
      if (seenIds.add(follower.id)) {
        merged.add(follower);
      }
    }

    return List<SingleFollower>.unmodifiable(merged);
  }
}
