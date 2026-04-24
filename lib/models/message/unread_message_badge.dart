import 'package:flutter/foundation.dart';

enum UnreadMessageBadgeKind {
  light,
  follow,
  reply,
  privateMessage;

  String get label => switch (this) {
    UnreadMessageBadgeKind.light => '点亮/推荐',
    UnreadMessageBadgeKind.follow => '新增关注',
    UnreadMessageBadgeKind.reply => '提到我的',
    UnreadMessageBadgeKind.privateMessage => '私信',
  };
}

@immutable
class UnreadMessageBadgeCounts {
  static const UnreadMessageBadgeCounts empty = UnreadMessageBadgeCounts();

  final int lightCount;
  final int followCount;
  final int replyCount;
  final int privateMessageCount;

  const UnreadMessageBadgeCounts({
    this.lightCount = 0,
    this.followCount = 0,
    this.replyCount = 0,
    this.privateMessageCount = 0,
  });

  int countFor(UnreadMessageBadgeKind kind) {
    return switch (kind) {
      UnreadMessageBadgeKind.light => lightCount,
      UnreadMessageBadgeKind.follow => followCount,
      UnreadMessageBadgeKind.reply => replyCount,
      UnreadMessageBadgeKind.privateMessage => privateMessageCount,
    };
  }

  bool get isEmpty =>
      lightCount == 0 &&
      followCount == 0 &&
      replyCount == 0 &&
      privateMessageCount == 0;

  UnreadMessageBadgeCounts copyWith({
    int? lightCount,
    int? followCount,
    int? replyCount,
    int? privateMessageCount,
  }) {
    return UnreadMessageBadgeCounts(
      lightCount: lightCount ?? this.lightCount,
      followCount: followCount ?? this.followCount,
      replyCount: replyCount ?? this.replyCount,
      privateMessageCount: privateMessageCount ?? this.privateMessageCount,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }

    return other is UnreadMessageBadgeCounts &&
        other.lightCount == lightCount &&
        other.followCount == followCount &&
        other.replyCount == replyCount &&
        other.privateMessageCount == privateMessageCount;
  }

  @override
  int get hashCode =>
      Object.hash(lightCount, followCount, replyCount, privateMessageCount);
}

@immutable
class UnreadMessageBadgeEntry {
  final UnreadMessageBadgeKind kind;
  final int count;

  const UnreadMessageBadgeEntry({required this.kind, required this.count});

  String get label => count > 99 ? '99+' : '$count';
}
