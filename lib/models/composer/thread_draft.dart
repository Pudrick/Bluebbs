import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../internal_settings.dart';
import 'composer_attachment.dart';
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
    ThreadVoteType.normal => false,
    ThreadVoteType.dualImage =>
      title.trim().isNotEmpty &&
          options.length == 2 &&
          options.every(
            (option) =>
                option.content.trim().isNotEmpty &&
                option.imageAttachment != null,
          ),
  };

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

  const RichTextThreadDraft({
    required super.title,
    required this.deltaJson,
    this.attachments = const <ComposerAttachment>[],
    this.bodyHtml,
    this.voteDraft,
    this.createdVoteId,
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
  }) {
    return RichTextThreadDraft(
      title: title,
      deltaJson: content.deltaJson,
      attachments: content.attachments,
      bodyHtml: content.bodyHtml,
      voteDraft: voteDraft,
      createdVoteId: createdVoteId,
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
    bool clearBodyHtml = false,
    bool clearVoteDraft = false,
    bool clearCreatedVoteId = false,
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
    );
  }

  RichTextThreadDraft clearedBodyPreservingTitle() {
    return RichTextThreadDraft.fromComposerContent(
      title: title,
      content: composerContent.clearedBody(),
      voteDraft: voteDraft,
      createdVoteId: createdVoteId,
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
