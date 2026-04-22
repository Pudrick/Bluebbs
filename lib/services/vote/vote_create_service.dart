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
  final bool isUserInputError;
  final bool shouldRetryWithLegacyVersion;

  const VoteCreateException(
    this.message, {
    this.isUserInputError = false,
    this.shouldRetryWithLegacyVersion = false,
  });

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
  static const String _legacyCreateVoteApiVersion = '8.0.0';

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

    final resolvedDraft = draft.type == ThreadVoteType.dualImage
        ? await _ensureImageAttachmentsReady(draft)
        : draft;
    try {
      return await _createVoteOnce(resolvedDraft);
    } on VoteCreateException catch (error) {
      if (!error.shouldRetryWithLegacyVersion ||
          ApiConfig.apiVersion == _legacyCreateVoteApiVersion) {
        rethrow;
      }
      return _createVoteOnce(
        resolvedDraft,
        apiVersionOverride: _legacyCreateVoteApiVersion,
      );
    }
  }

  Future<VoteCreationResult> _createVoteOnce(
    ThreadVoteDraft draft, {
    String? apiVersionOverride,
  }) async {
    http.Response response;
    try {
      response = await _client.post(
        _buildCreateVoteUri(apiVersionOverride: apiVersionOverride),
        headers: <String, String>{
          'accept': 'application/json, text/plain, */*',
          'content-type': 'application/json;charset=UTF-8',
          'user-agent': ApiConfig.userAgent,
        },
        body: jsonEncode(_buildRequestBody(draft)),
      );
    } on http.ClientException {
      throw const VoteCreateException(
        '投票发送失败，请稍后再试。',
        shouldRetryWithLegacyVersion: true,
      );
    } catch (_) {
      throw const VoteCreateException(
        '投票发送失败，请稍后再试。',
        shouldRetryWithLegacyVersion: true,
      );
    }

    if (response.statusCode != 200) {
      throw VoteCreateException(
        '投票发送失败（${response.statusCode}）。',
        shouldRetryWithLegacyVersion: true,
      );
    }

    final payload = _decodeResponseBody(response.body);
    if (parseInt(payload['code']) != 200) {
      final message = parseNullableString(payload['msg'])?.trim();
      final resolvedMessage =
          message == null || message.isEmpty ? '投票发送失败。' : message;
      final isUserInputError = _isUserInputFailureMessage(resolvedMessage);
      throw VoteCreateException(
        resolvedMessage,
        isUserInputError: isUserInputError,
        shouldRetryWithLegacyVersion: !isUserInputError,
      );
    }

    final voteId = parseNullableInt(payload['data']);
    if (voteId == null || voteId <= 0) {
      throw const VoteCreateException(
        '投票发送失败，服务端未返回有效 voteId。',
        shouldRetryWithLegacyVersion: true,
      );
    }

    return VoteCreationResult(voteId: voteId, draft: draft);
  }

  void _validateDraft(ThreadVoteDraft draft) {
    if (draft.title.trim().isEmpty) {
      throw const VoteCreateException(
        '请填写投票标题。',
        isUserInputError: true,
      );
    }
    if (draft.options.length < 2) {
      throw const VoteCreateException(
        '投票至少需要 2 个选项。',
        isUserInputError: true,
      );
    }
    for (var index = 0; index < draft.options.length; index += 1) {
      final option = draft.options[index];
      if (option.content.trim().isEmpty) {
        throw VoteCreateException(
          '请填写选项 ${index + 1} 的描述。',
          isUserInputError: true,
        );
      }
    }

    final deadlineDays = draft.deadlineDays;
    if (deadlineDays != null && (deadlineDays < 1 || deadlineDays > 7)) {
      throw const VoteCreateException(
        '投票截止天数必须在 1 到 7 天之间。',
        isUserInputError: true,
      );
    }

    if (draft.userOptionLimit < 1 ||
        draft.userOptionLimit > draft.maxSelectableOptions) {
      throw VoteCreateException(
        '最多可选数量必须在 1 到 ${draft.maxSelectableOptions} 之间。',
        isUserInputError: true,
      );
    }

    if (draft.type == ThreadVoteType.normal) {
      return;
    }

    if (draft.options.length != 2) {
      throw const VoteCreateException(
        '双图投票必须包含 2 个选项。',
        isUserInputError: true,
      );
    }
    if (draft.userOptionLimit != 1) {
      throw const VoteCreateException(
        '图片投票固定为单选。',
        isUserInputError: true,
      );
    }

    for (var index = 0; index < draft.options.length; index += 1) {
      final attachment = draft.options[index].imageAttachment;
      if (attachment == null) {
        throw VoteCreateException(
          '请为选项 ${index + 1} 选择图片。',
          isUserInputError: true,
        );
      }
      if (attachment.type != ComposerAttachmentType.image) {
        throw VoteCreateException(
          '选项 ${index + 1} 的附件不是图片。',
          isUserInputError: true,
        );
      }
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
        throw VoteCreateException(
          '请为选项 ${index + 1} 选择图片。',
          isUserInputError: true,
        );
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

    final requestBody = <String, Object?>{
      'optionList': optionList,
      'title': draft.title.trim(),
      'userOptionLimit': draft.userOptionLimit,
      'votingType': draft.type == ThreadVoteType.dualImage ? 1 : 0,
      if (draft.deadlineDays != null) 'deadLine': draft.deadlineDays,
    };

    if (draft.type == ThreadVoteType.dualImage) {
      requestBody['optionVoteList'] = draft.options
          .map(
            (option) => <String, Object?>{
              'content': option.content.trim(),
              'attachment': option.imageAttachment!.remoteUrl!.trim(),
            },
          )
          .toList(growable: false);
    }

    return requestBody;
  }

  Map<String, dynamic> _decodeResponseBody(String responseBody) {
    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is! Map<String, dynamic>) {
        throw const VoteCreateException(
          '投票发送失败，服务端返回格式不正确。',
          shouldRetryWithLegacyVersion: true,
        );
      }
      return decoded;
    } on FormatException {
      throw const VoteCreateException(
        '投票发送失败，服务端返回格式不正确。',
        shouldRetryWithLegacyVersion: true,
      );
    }
  }

  Uri _buildCreateVoteUri({String? apiVersionOverride}) {
    final apiVersion = (apiVersionOverride?.trim().isNotEmpty ?? false)
        ? apiVersionOverride!.trim()
        : ApiConfig.apiVersion;
    return Uri.parse(
      '${ApiConfig.baseUrl}/1/$apiVersion/bbsintapi/vote/v1/createVote',
    );
  }

  bool _isUserInputFailureMessage(String message) {
    final normalizedMessage = message.trim();
    if (normalizedMessage.isEmpty) {
      return false;
    }

    const userInputPatterns = <String>[
      '请填写',
      '请选择',
      '标题重复',
      '选项重复',
      '选项不能为空',
      '投票标题',
      '不能少于',
      '不能超过',
      '最多可选数量',
      '截止',
      '单选',
    ];
    for (final pattern in userInputPatterns) {
      if (normalizedMessage.contains(pattern)) {
        return true;
      }
    }
    return false;
  }
}
