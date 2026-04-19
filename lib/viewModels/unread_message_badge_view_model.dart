import 'dart:async';

import 'package:bluefish/auth/current_user_identity_controller.dart';
import 'package:bluefish/models/app_settings.dart';
import 'package:bluefish/models/message/unread_message_badge.dart';
import 'package:bluefish/services/message/unread_message_schema_service.dart';
import 'package:bluefish/viewModels/app_settings_view_model.dart';
import 'package:flutter/foundation.dart';

class UnreadMessageBadgeViewModel extends ChangeNotifier {
  UnreadMessageSchemaService? _service;
  CurrentUserIdentityController? _identityController;
  AppSettingsViewModel? _settingsViewModel;

  Future<void>? _inFlightRefresh;
  Timer? _refreshTimer;

  bool _isDisposed = false;
  bool _isLoading = false;
  int _nextRefreshRequestId = 0;
  int _ignoredRefreshResultsThroughRequestId = 0;
  String? _lastResolvedPuid;
  int? _lastRefreshIntervalSeconds;
  bool _lastHasVisibleBadgeSetting = false;
  String? _lastVisibleBadgeSelectionKey;
  String? _lastErrorMessage;
  UnreadMessageBadgeCounts _counts = UnreadMessageBadgeCounts.empty;

  bool get isLoading => _isLoading;

  String? get lastErrorMessage => _lastErrorMessage;

  UnreadMessageBadgeCounts get counts => _counts;

  List<UnreadMessageBadgeEntry> get visibleBadges {
    final settings = _settingsViewModel?.settings ?? AppSettings.defaults;
    final entries = <UnreadMessageBadgeEntry>[
      if (settings.showPrivateMessageUnreadBadge &&
          _counts.privateMessageCount > 0)
        UnreadMessageBadgeEntry(
          kind: UnreadMessageBadgeKind.privateMessage,
          count: _counts.privateMessageCount,
        ),
      if (settings.showReplyUnreadBadge && _counts.replyCount > 0)
        UnreadMessageBadgeEntry(
          kind: UnreadMessageBadgeKind.reply,
          count: _counts.replyCount,
        ),
      if (settings.showLightUnreadBadge && _counts.lightCount > 0)
        UnreadMessageBadgeEntry(
          kind: UnreadMessageBadgeKind.light,
          count: _counts.lightCount,
        ),
      if (settings.showFollowUnreadBadge && _counts.followCount > 0)
        UnreadMessageBadgeEntry(
          kind: UnreadMessageBadgeKind.follow,
          count: _counts.followCount,
        ),
    ];
    return List<UnreadMessageBadgeEntry>.unmodifiable(entries);
  }

  void update({
    required UnreadMessageSchemaService service,
    required CurrentUserIdentityController identityController,
    required AppSettingsViewModel settingsViewModel,
  }) {
    _service = service;

    if (!identical(_identityController, identityController)) {
      _identityController?.removeListener(_handleDependenciesChanged);
      _identityController = identityController;
      _identityController?.addListener(_handleDependenciesChanged);
    }

    if (!identical(_settingsViewModel, settingsViewModel)) {
      _settingsViewModel?.removeListener(_handleDependenciesChanged);
      _settingsViewModel = settingsViewModel;
      _settingsViewModel?.addListener(_handleDependenciesChanged);
    }

    _handleDependenciesChanged();
  }

  Future<void> refresh() async {
    final service = _service;
    final puid = _currentPuid;
    if (service == null || puid == null || !_hasVisibleBadgeSetting) {
      return;
    }

    final inFlightRefresh = _inFlightRefresh;
    if (inFlightRefresh != null) {
      await inFlightRefresh;
      return;
    }

    final requestId = ++_nextRefreshRequestId;
    final refreshFuture = _refreshInternal(
      service: service,
      requestedPuid: puid,
      requestId: requestId,
    );
    _inFlightRefresh = refreshFuture;
    await refreshFuture;
  }

  Future<void> _refreshInternal({
    required UnreadMessageSchemaService service,
    required String requestedPuid,
    required int requestId,
  }) async {
    final shouldNotifyLoading = !_isLoading;
    _isLoading = true;
    if (shouldNotifyLoading) {
      _safeNotifyListeners();
    }

    try {
      final freshCounts = await service.fetchUnreadMessageBadgeCounts(
        puid: requestedPuid,
      );
      if (_currentPuid != requestedPuid) {
        return;
      }
      if (_shouldIgnoreRefreshResult(requestId)) {
        return;
      }

      final shouldNotify = freshCounts != _counts || _lastErrorMessage != null;
      _counts = freshCounts;
      _lastErrorMessage = null;
      if (shouldNotify) {
        _safeNotifyListeners();
      }
    } catch (error, stackTrace) {
      if (_currentPuid != requestedPuid ||
          _shouldIgnoreRefreshResult(requestId)) {
        return;
      }
      _lastErrorMessage = '消息提醒刷新失败';
      debugPrint('Failed to refresh unread message badges: $error');
      debugPrintStack(stackTrace: stackTrace);
      _safeNotifyListeners();
    } finally {
      _isLoading = false;
      _inFlightRefresh = null;
      _safeNotifyListeners();
    }
  }

  void syncCountsFromMessagesPage({
    int? replyCount,
    int? lightCount,
    int? privateMessageCount,
  }) {
    _ignoredRefreshResultsThroughRequestId = _nextRefreshRequestId;

    final nextCounts = _counts.copyWith(
      replyCount: replyCount == null ? null : _sanitizeCount(replyCount),
      lightCount: lightCount == null ? null : _sanitizeCount(lightCount),
      privateMessageCount: privateMessageCount == null
          ? null
          : _sanitizeCount(privateMessageCount),
    );

    final shouldNotify = nextCounts != _counts || _lastErrorMessage != null;
    _counts = nextCounts;
    _lastErrorMessage = null;
    if (shouldNotify) {
      _safeNotifyListeners();
    }
  }

  void _handleDependenciesChanged() {
    final puid = _currentPuid;
    final refreshIntervalSeconds = _refreshIntervalSeconds;
    final hasVisibleBadgeSetting = _hasVisibleBadgeSetting;
    final visibleBadgeSelectionKey = _visibleBadgeSelectionKey;

    final didPuidChange = puid != _lastResolvedPuid;
    final didIntervalChange =
        refreshIntervalSeconds != _lastRefreshIntervalSeconds;
    final didVisibilityChange =
        hasVisibleBadgeSetting != _lastHasVisibleBadgeSetting;
    final didVisibilitySelectionChange =
        visibleBadgeSelectionKey != _lastVisibleBadgeSelectionKey;

    _lastResolvedPuid = puid;
    _lastRefreshIntervalSeconds = refreshIntervalSeconds;
    _lastHasVisibleBadgeSetting = hasVisibleBadgeSetting;
    _lastVisibleBadgeSelectionKey = visibleBadgeSelectionKey;

    if (puid == null) {
      _stopRefreshTimer();
      if (!_counts.isEmpty || _lastErrorMessage != null || _isLoading) {
        _counts = UnreadMessageBadgeCounts.empty;
        _lastErrorMessage = null;
        _isLoading = false;
        _safeNotifyListeners();
      }
      return;
    }

    if (!hasVisibleBadgeSetting) {
      _stopRefreshTimer();
      if (didVisibilityChange || didVisibilitySelectionChange) {
        _safeNotifyListeners();
      }
      return;
    }

    if (refreshIntervalSeconds > 0) {
      if (didPuidChange || didIntervalChange || !_hasActiveRefreshTimer) {
        _restartRefreshTimer(refreshIntervalSeconds);
      }
    } else {
      _stopRefreshTimer();
    }

    if (didPuidChange || didVisibilityChange) {
      unawaited(refresh());
      return;
    }

    if (didIntervalChange || didVisibilitySelectionChange) {
      _safeNotifyListeners();
    }
  }

  void _restartRefreshTimer(int refreshIntervalSeconds) {
    _stopRefreshTimer();
    _refreshTimer = Timer.periodic(Duration(seconds: refreshIntervalSeconds), (
      _,
    ) {
      unawaited(refresh());
    });
  }

  void _stopRefreshTimer() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
  }

  bool get _hasActiveRefreshTimer => _refreshTimer?.isActive == true;

  String? get _currentPuid {
    final normalizedPuid = _identityController?.currentUserPuid?.trim();
    if (normalizedPuid == null || normalizedPuid.isEmpty) {
      return null;
    }
    return normalizedPuid;
  }

  int get _refreshIntervalSeconds =>
      _settingsViewModel?.settings.unreadMessageBadgeRefreshIntervalSeconds ??
      AppSettings.defaultUnreadMessageBadgeRefreshIntervalSeconds;

  bool get _hasVisibleBadgeSetting {
    final settings = _settingsViewModel?.settings ?? AppSettings.defaults;
    return settings.showLightUnreadBadge ||
        settings.showFollowUnreadBadge ||
        settings.showReplyUnreadBadge ||
        settings.showPrivateMessageUnreadBadge;
  }

  String get _visibleBadgeSelectionKey {
    final settings = _settingsViewModel?.settings ?? AppSettings.defaults;
    return [
      settings.showLightUnreadBadge,
      settings.showFollowUnreadBadge,
      settings.showReplyUnreadBadge,
      settings.showPrivateMessageUnreadBadge,
    ].join('|');
  }

  bool _shouldIgnoreRefreshResult(int requestId) {
    return requestId <= _ignoredRefreshResultsThroughRequestId;
  }

  int _sanitizeCount(int count) => count < 0 ? 0 : count;

  void _safeNotifyListeners() {
    if (_isDisposed) {
      return;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _stopRefreshTimer();
    _identityController?.removeListener(_handleDependenciesChanged);
    _settingsViewModel?.removeListener(_handleDependenciesChanged);
    super.dispose();
  }
}
