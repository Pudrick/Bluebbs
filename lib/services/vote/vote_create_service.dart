import 'dart:convert';

import 'package:bluefish/models/composer/composer_attachment.dart';
import 'package:bluefish/models/composer/thread_draft.dart';
import 'package:bluefish/models/model_parsing.dart';
import 'package:bluefish/network/api_config.dart';
import 'package:bluefish/services/composer/composer_image_upload_service.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

@immutable
class VoteCreationResult {
  final int voteId;
  final ThreadVoteDraft draft;

  const VoteCreationResult({required this.voteId, required this.draft});
}

class VoteCreateException implements Exception {
  final String message;

  const VoteCreateException(this.message);

  @override
  String toString() => message;
}

abstract class VoteCreateService {
  Future<VoteCreationResult> createVote(ThreadVoteDraft draft);
}

class NoopVoteCreateService implements VoteCreateService {
  final String message;

  const NoopVoteCreateService([this.message = '投票创建服务未配置。']);

  @override
  Future<VoteCreationResult> createVote(ThreadVoteDraft draft) {
    return Future<VoteCreationResult>.error(VoteCreateException(message));
  }
}

class HupuVoteCreateService implements VoteCreateService {
  static final Uri _createVoteUri = Uri.parse(
    ApiConfig.apiPath('bbsintapi/vote/v1/createVote'),
  );

  final http.Client _client;
  final ComposerImageUploadService _imageUploadService;

  HupuVoteCreateService({
    required http.Client client,
    required ComposerImageUploadService imageUploadService,
  }) : _client = client,
       _imageUploadService = imageUploadService;

  @override
  Future<VoteCreationResult> createVote(ThreadVoteDraft draft) async {
    _validateDraft(draft);

    final resolvedDraft = await _ensureImageAttachmentsReady(draft);
    final response = await _client.post(
      _createVoteUri,
      headers: <String, String>{
        'accept': 'application/json, text/plain, */*',
        'content-type': 'application/json;charset=UTF-8',
        'user-agent': ApiConfig.userAgent,
      },
      body: jsonEncode(_buildRequestBody(resolvedDraft)),
    );

    if (response.statusCode != 200) {
      throw VoteCreateException('投票发送失败（${response.statusCode}）。');
    }

    final payload = _decodeResponseBody(response.body);
    if (parseInt(payload['code']) != 200) {
      final message = parseNullableString(payload['msg'])?.trim();
      throw VoteCreateException(
        message == null || message.isEmpty ? '投票发送失败。' : message,
      );
    }

    final voteId = parseNullableInt(payload['data']);
    if (voteId == null || voteId <= 0) {
      throw const VoteCreateException('投票发送失败，服务端未返回有效 voteId。');
    }

    return VoteCreationResult(voteId: voteId, draft: resolvedDraft);
  }

  void _validateDraft(ThreadVoteDraft draft) {
    if (draft.type != ThreadVoteType.dualImage) {
      throw const VoteCreateException('当前仅支持创建双图投票。');
    }
    if (draft.title.trim().isEmpty) {
      throw const VoteCreateException('请填写投票标题。');
    }
    if (draft.options.length != 2) {
      throw const VoteCreateException('双图投票必须包含 2 个选项。');
    }
    for (var index = 0; index < draft.options.length; index += 1) {
      final option = draft.options[index];
      if (option.content.trim().isEmpty) {
        throw VoteCreateException('请填写选项 ${index + 1} 的描述。');
      }

      final attachment = option.imageAttachment;
      if (attachment == null) {
        throw VoteCreateException('请为选项 ${index + 1} 选择图片。');
      }
      if (attachment.type != ComposerAttachmentType.image) {
        throw VoteCreateException('选项 ${index + 1} 的附件不是图片。');
      }
    }

    final deadlineDays = draft.deadlineDays;
    if (deadlineDays != null && (deadlineDays < 1 || deadlineDays > 7)) {
      throw const VoteCreateException('投票截止天数必须在 1 到 7 天之间。');
    }
  }

  Future<ThreadVoteDraft> _ensureImageAttachmentsReady(
    ThreadVoteDraft draft,
  ) async {
    var nextDraft = draft;
    for (var index = 0; index < draft.options.length; index += 1) {
      final option = nextDraft.options[index];
      final attachment = option.imageAttachment;
      if (attachment == null) {
        throw VoteCreateException('请为选项 ${index + 1} 选择图片。');
      }

      final normalizedRemoteUrl = attachment.remoteUrl?.trim();
      if (normalizedRemoteUrl != null && normalizedRemoteUrl.isNotEmpty) {
        nextDraft = nextDraft.copyOption(
          index,
          option.copyWith(
            imageAttachment: attachment.copyWith(
              uploadState: ComposerUploadState.uploaded,
              progress: 1,
            ),
          ),
        );
        continue;
      }

      try {
        final uploadedAttachment = await _imageUploadService.uploadImage(
          attachment,
        );
        nextDraft = nextDraft.copyOption(
          index,
          option.copyWith(
            imageAttachment: uploadedAttachment.copyWith(
              uploadState: ComposerUploadState.uploaded,
              progress: 1,
            ),
          ),
        );
      } on ComposerImageUploadException catch (error) {
        throw VoteCreateException(error.message);
      }
    }

    return nextDraft;
  }

  Map<String, Object?> _buildRequestBody(ThreadVoteDraft draft) {
    final optionList = draft.options
        .map((option) => option.content.trim())
        .toList(growable: false);

    final optionVoteList = draft.options
        .map(
          (option) => <String, Object?>{
            'content': option.content.trim(),
            'attachment': option.imageAttachment!.remoteUrl!.trim(),
          },
        )
        .toList(growable: false);

    return <String, Object?>{
      'optionList': optionList,
      'title': draft.title.trim(),
      'userOptionLimit': draft.userOptionLimit,
      'votingType': 1,
      if (draft.deadlineDays != null) 'deadLine': draft.deadlineDays,
      'optionVoteList': optionVoteList,
    };
  }

  Map<String, dynamic> _decodeResponseBody(String responseBody) {
    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is! Map<String, dynamic>) {
        throw const VoteCreateException('投票发送失败，服务端返回格式不正确。');
      }
      return decoded;
    } on FormatException {
      throw const VoteCreateException('投票发送失败，服务端返回格式不正确。');
    }
  }
}
