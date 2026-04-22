import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../internal_settings.dart';
import 'composer_attachment.dart';
import 'quill_embed_models.dart';
import 'rich_text_composer_content.dart';

enum ThreadPublishDestination { mainBoard, theater }

enum ThreadPublishVisibility { publicVisible, selfOnly }

enum ThreadVoteType { normal, dualImage }

const String _theaterTagIdList = '50771,';
const String _publicVisibleRange = 'ALL_SEE';
const String _selfOnlyVisibleRange = 'SELF_SEE';

@immutable
class ThreadPublishOptions {
  final ThreadPublishDestination destination;
  final ThreadPublishVisibility visibility;

  const ThreadPublishOptions({
    this.destination = ThreadPublishDestination.mainBoard,
    this.visibility = ThreadPublishVisibility.publicVisible,
  });

  factory ThreadPublishOptions.fromServerState({
    int? zoneId,
    String? visibleRange,
    String? tagIdList,
  }) {
    final normalizedTagIds = _normalizeTagIdList(tagIdList);
    final destination =
        zoneId == theaterZoneID || normalizedTagIds.contains('50771')
        ? ThreadPublishDestination.theater
        : ThreadPublishDestination.mainBoard;
    final visibility = switch (visibleRange?.trim()) {
      _selfOnlyVisibleRange => ThreadPublishVisibility.selfOnly,
      _ => ThreadPublishVisibility.publicVisible,
    };
    return ThreadPublishOptions(
      destination: destination,
      visibility: visibility,
    );
  }

  int get zoneId => switch (destination) {
    ThreadPublishDestination.mainBoard => mainZoneID,
    ThreadPublishDestination.theater => theaterZoneID,
  };

  String get tagIdList => switch (destination) {
    ThreadPublishDestination.mainBoard => '',
    ThreadPublishDestination.theater => _theaterTagIdList,
  };

  String get destinationLabel => switch (destination) {
    ThreadPublishDestination.mainBoard => '主版',
    ThreadPublishDestination.theater => '剧场',
  };

  String get visibleRange => switch (visibility) {
    ThreadPublishVisibility.publicVisible => _publicVisibleRange,
    ThreadPublishVisibility.selfOnly => _selfOnlyVisibleRange,
  };

  String get visibilityLabel => switch (visibility) {
    ThreadPublishVisibility.publicVisible => '公开可见',
    ThreadPublishVisibility.selfOnly => '仅自己可见',
  };

  String get summaryLabel => '$destinationLabel · $visibilityLabel';

  ThreadPublishOptions copyWith({
    ThreadPublishDestination? destination,
    ThreadPublishVisibility? visibility,
  }) {
    return ThreadPublishOptions(
      destination: destination ?? this.destination,
      visibility: visibility ?? this.visibility,
    );
  }

  static List<String> _normalizeTagIdList(String? rawValue) {
    final normalized = rawValue?.trim();
    if (normalized == null || normalized.isEmpty) {
      return const <String>[];
    }

    return normalized
        .split(',')
        .map((segment) => segment.trim())
        .where((segment) => segment.isNotEmpty)
        .toList(growable: false);
  }
}

@immutable
sealed class ThreadDraft {
  final String title;

  const ThreadDraft({required this.title});
}

@immutable
class ThreadVoteOptionDraft {
  final String content;
  final ComposerAttachment? imageAttachment;

  const ThreadVoteOptionDraft({this.content = '', this.imageAttachment});

  bool get hasContent => content.trim().isNotEmpty;

  bool get hasImage => imageAttachment != null;

  ThreadVoteOptionDraft copyWith({
    String? content,
    ComposerAttachment? imageAttachment,
    bool clearImageAttachment = false,
  }) {
    return ThreadVoteOptionDraft(
      content: content ?? this.content,
      imageAttachment: clearImageAttachment
          ? null
          : imageAttachment ?? this.imageAttachment,
    );
  }

  String get configurationSignature => jsonEncode(<String, Object?>{
    'content': content.trim(),
    'imageSource': imageAttachment?.localPath?.trim().isNotEmpty == true
        ? imageAttachment!.localPath!.trim()
        : imageAttachment?.remoteUrl?.trim(),
  });
}

@immutable
class ThreadVoteDraft {
  final ThreadVoteType type;
  final String title;
  final int userOptionLimit;
  final int? deadlineDays;
  final List<ThreadVoteOptionDraft> options;

  const ThreadVoteDraft({
    required this.type,
    required this.title,
    required this.userOptionLimit,
    required this.options,
    this.deadlineDays,
  });

  factory ThreadVoteDraft.dualImage() {
    return const ThreadVoteDraft(
      type: ThreadVoteType.dualImage,
      title: '',
      userOptionLimit: 1,
      options: <ThreadVoteOptionDraft>[
        ThreadVoteOptionDraft(),
        ThreadVoteOptionDraft(),
      ],
    );
  }

  factory ThreadVoteDraft.normal() {
    return const ThreadVoteDraft(
      type: ThreadVoteType.normal,
      title: '',
      userOptionLimit: 1,
      options: <ThreadVoteOptionDraft>[
        ThreadVoteOptionDraft(),
        ThreadVoteOptionDraft(),
      ],
    );
  }

  factory ThreadVoteDraft.fromEmbedData(BluefishVoteEmbedData embedData) {
    final voteType = switch (embedData.type) {
      BluefishVoteType.normal => ThreadVoteType.normal,
      BluefishVoteType.image => ThreadVoteType.dualImage,
    };
    return ThreadVoteDraft(
      type: voteType,
      title: embedData.title,
      userOptionLimit: embedData.normalizedUserOptionLimit,
      deadlineDays: embedData.deadlineDays,
      options: embedData.options
          .map((option) {
            final imageUrl = option.imageUrl?.trim();
            final isRemoteImage = _looksLikeRemoteVoteImageUrl(imageUrl);
            return ThreadVoteOptionDraft(
              content: option.text,
              imageAttachment: imageUrl == null || imageUrl.isEmpty
                  ? null
                  : ComposerAttachment(
                      id: 'vote-option-${voteType.name}-${option.text.hashCode}-${imageUrl.hashCode}',
                      type: ComposerAttachmentType.image,
                      uploadState: isRemoteImage
                          ? ComposerUploadState.uploaded
                          : ComposerUploadState.pending,
                      label: option.imageLabel?.trim().isNotEmpty == true
                          ? option.imageLabel!.trim()
                          : option.text.trim().isNotEmpty
                          ? option.text.trim()
                          : '投票图片',
                      localPath: isRemoteImage ? null : imageUrl,
                      remoteUrl: isRemoteImage ? imageUrl : null,
                      thumbnailUrl: imageUrl,
                    ),
            );
          })
          .toList(growable: false),
    );
  }

  bool get hasDraftContent {
    if (title.trim().isNotEmpty || deadlineDays != null) {
      return true;
    }

    return options.any(
      (option) =>
          option.content.trim().isNotEmpty || option.imageAttachment != null,
    );
  }

  bool get isReadyForSubmit => switch (type) {
    ThreadVoteType.normal =>
      title.trim().isNotEmpty &&
          options.length >= 2 &&
          userOptionLimit >= 1 &&
          userOptionLimit <= maxSelectableOptions &&
          options.every((option) => option.content.trim().isNotEmpty),
    ThreadVoteType.dualImage =>
      title.trim().isNotEmpty &&
          options.length == 2 &&
          userOptionLimit == 1 &&
          options.every(
            (option) =>
                option.content.trim().isNotEmpty &&
                option.imageAttachment != null,
          ),
  };

  int get maxSelectableOptions {
    if (type == ThreadVoteType.dualImage) {
      return 1;
    }
    if (options.length <= 2) {
      return 1;
    }
    return options.length - 1;
  }

  ThreadVoteDraft copyWith({
    ThreadVoteType? type,
    String? title,
    int? userOptionLimit,
    List<ThreadVoteOptionDraft>? options,
    int? deadlineDays,
    bool clearDeadlineDays = false,
  }) {
    return ThreadVoteDraft(
      type: type ?? this.type,
      title: title ?? this.title,
      userOptionLimit: userOptionLimit ?? this.userOptionLimit,
      options: options ?? this.options,
      deadlineDays: clearDeadlineDays
          ? null
          : deadlineDays ?? this.deadlineDays,
    );
  }

  ThreadVoteDraft copyOption(int index, ThreadVoteOptionDraft option) {
    final nextOptions = List<ThreadVoteOptionDraft>.from(
      options,
      growable: false,
    );
    if (index < 0 || index >= nextOptions.length) {
      return this;
    }

    nextOptions[index] = option;
    return copyWith(options: nextOptions);
  }

  String get configurationSignature => jsonEncode(<String, Object?>{
    'type': type.name,
    'title': title.trim(),
    'userOptionLimit': userOptionLimit,
    'deadlineDays': deadlineDays,
    'options': options
        .map((option) => jsonDecode(option.configurationSignature))
        .toList(growable: false),
  });
}

@immutable
class RichTextThreadDraft extends ThreadDraft {
  final List<Map<String, dynamic>> deltaJson;
  final List<ComposerAttachment> attachments;
  final String? bodyHtml;
  final ThreadVoteDraft? voteDraft;
  final int? createdVoteId;
  final String? editThreadId;
  final int? topicId;

  const RichTextThreadDraft({
    required super.title,
    required this.deltaJson,
    this.attachments = const <ComposerAttachment>[],
    this.bodyHtml,
    this.voteDraft,
    this.createdVoteId,
    this.editThreadId,
    this.topicId,
  });

  factory RichTextThreadDraft.empty() =>
      RichTextThreadDraft.fromComposerContent(
        title: '',
        content: RichTextComposerContent.empty(),
      );

  factory RichTextThreadDraft.fromComposerContent({
    required String title,
    required RichTextComposerContent content,
    ThreadVoteDraft? voteDraft,
    int? createdVoteId,
    String? editThreadId,
    int? topicId,
  }) {
    return RichTextThreadDraft(
      title: title,
      deltaJson: content.deltaJson,
      attachments: content.attachments,
      bodyHtml: content.bodyHtml,
      voteDraft: voteDraft,
      createdVoteId: createdVoteId,
      editThreadId: editThreadId,
      topicId: topicId,
    );
  }

  RichTextComposerContent get composerContent {
    return RichTextComposerContent(
      deltaJson: deltaJson,
      attachments: attachments,
      bodyHtml: bodyHtml,
    );
  }

  bool get hasPublishableContent {
    return composerContent.hasPublishableContent;
  }

  RichTextThreadDraft copyWith({
    String? title,
    List<Map<String, dynamic>>? deltaJson,
    List<ComposerAttachment>? attachments,
    String? bodyHtml,
    ThreadVoteDraft? voteDraft,
    int? createdVoteId,
    String? editThreadId,
    int? topicId,
    bool clearBodyHtml = false,
    bool clearVoteDraft = false,
    bool clearCreatedVoteId = false,
    bool clearEditThreadId = false,
    bool clearTopicId = false,
  }) {
    return RichTextThreadDraft.fromComposerContent(
      title: title ?? this.title,
      content: composerContent.copyWith(
        deltaJson: deltaJson,
        attachments: attachments,
        bodyHtml: bodyHtml,
        clearBodyHtml: clearBodyHtml,
      ),
      voteDraft: clearVoteDraft ? null : voteDraft ?? this.voteDraft,
      createdVoteId: clearCreatedVoteId
          ? null
          : createdVoteId ?? this.createdVoteId,
      editThreadId: clearEditThreadId
          ? null
          : editThreadId ?? this.editThreadId,
      topicId: clearTopicId ? null : topicId ?? this.topicId,
    );
  }

  RichTextThreadDraft clearedBodyPreservingTitle() {
    return RichTextThreadDraft.fromComposerContent(
      title: title,
      content: composerContent.clearedBody(),
      voteDraft: voteDraft,
      createdVoteId: createdVoteId,
      editThreadId: editThreadId,
      topicId: topicId,
    );
  }
}

@immutable
class VideoThreadDraft extends ThreadDraft {
  final ComposerAttachment? video;

  const VideoThreadDraft({required super.title, this.video});

  factory VideoThreadDraft.empty() => const VideoThreadDraft(title: '');

  bool get hasReadyVideo => video?.isReady ?? false;

  VideoThreadDraft copyWith({String? title, ComposerAttachment? video}) {
    return VideoThreadDraft(
      title: title ?? this.title,
      video: video ?? this.video,
    );
  }

  VideoThreadDraft clearedVideoPreservingTitle() {
    return VideoThreadDraft(title: title);
  }
}

bool _looksLikeRemoteVoteImageUrl(String? value) {
  final normalizedValue = value?.trim();
  if (normalizedValue == null || normalizedValue.isEmpty) {
    return false;
  }

  final uri = Uri.tryParse(normalizedValue);
  if (uri == null) {
    return false;
  }

  final scheme = uri.scheme.toLowerCase();
  return scheme == 'http' ||
      scheme == 'https' ||
      scheme == 'data' ||
      scheme == 'blob';
}
