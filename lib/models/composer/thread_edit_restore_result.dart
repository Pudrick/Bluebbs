import 'package:flutter/foundation.dart';

import 'rich_text_composer_content.dart';
import 'thread_draft.dart';

@immutable
class ThreadEditPostData {
  final String tid;
  final String title;
  final String content;
  final String htmlV3;
  final Map<String, dynamic> jsonV3;
  final Map<String, dynamic>? appJsonV3;
  final List<Map<String, dynamic>> imgList;
  final Map<String, dynamic> videoInfo;
  final int topicId;
  final String topicName;
  final List<Map<String, dynamic>> tagList;
  final int zoneId;
  final String visibleRange;

  const ThreadEditPostData({
    required this.tid,
    required this.title,
    required this.content,
    required this.htmlV3,
    required this.jsonV3,
    required this.appJsonV3,
    required this.imgList,
    required this.videoInfo,
    required this.topicId,
    required this.topicName,
    required this.tagList,
    required this.zoneId,
    required this.visibleRange,
  });
}

@immutable
class ThreadEditRestoreResult {
  final String tid;
  final int topicId;
  final String title;
  final RichTextComposerContent composerContent;
  final int? createdVoteId;
  final ThreadPublishOptions publishOptions;

  const ThreadEditRestoreResult({
    required this.tid,
    required this.topicId,
    required this.title,
    required this.composerContent,
    required this.createdVoteId,
    required this.publishOptions,
  });
}
