enum ThreadSearchSort {
  general,
  newestPublishTime,
  oldestPublishTime,
  replyTime,
  lightsInLastMonth,
  repliesInLastMonth,
}

extension ThreadSearchSortX on ThreadSearchSort {
  String get queryValue {
    return switch (this) {
      ThreadSearchSort.general => 'general',
      ThreadSearchSort.newestPublishTime => 'createtime',
      ThreadSearchSort.oldestPublishTime => 'createtimeasc',
      ThreadSearchSort.replyTime => 'replytime',
      ThreadSearchSort.lightsInLastMonth => 'light',
      ThreadSearchSort.repliesInLastMonth => 'reply',
    };
  }

  String get label {
    return switch (this) {
      ThreadSearchSort.general => '综合排序',
      ThreadSearchSort.newestPublishTime => '按发布时间最新排序',
      ThreadSearchSort.oldestPublishTime => '按发布时间最早排序',
      ThreadSearchSort.replyTime => '按回复时间排序',
      ThreadSearchSort.lightsInLastMonth => '按亮回复数排序（近1月）',
      ThreadSearchSort.repliesInLastMonth => '按回复数排序（近1月）',
    };
  }
}
