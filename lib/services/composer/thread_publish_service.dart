import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:bluefish/auth/auth_cookie_jar.dart';
import 'package:bluefish/auth/auth_session_manager.dart';
import 'package:bluefish/models/composer/composer_normalized_rich_text_document.dart';
import 'package:bluefish/models/model_parsing.dart';
import 'package:bluefish/auth/web_login_session_service.dart';
import 'package:bluefish/models/composer/composer_attachment.dart';
import 'package:bluefish/models/internal_settings.dart';
import 'package:bluefish/network/api_config.dart';
import 'package:bluefish/services/composer/content_export_service.dart';
import 'package:bluefish/services/composer/html_export_service.dart';
import 'package:bluefish/services/composer/json_v3_export_service.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:bluefish/models/composer/reply_draft.dart';
import 'package:bluefish/models/composer/thread_draft.dart';

@immutable
class ComposerSubmissionReceipt {
  final String channel;
  final String summary;
  final DateTime submittedAt;
  final ReplySubmissionPayload? replyPayload;

  const ComposerSubmissionReceipt({
    required this.channel,
    required this.summary,
    required this.submittedAt,
    this.replyPayload,
  });
}

@immutable
class ReplySubmissionPayload {
  final int? auditStatus;
  final String? content;
  final String? pid;
  final int? postdate;
  final String? uid;

  const ReplySubmissionPayload({
    required this.auditStatus,
    required this.content,
    required this.pid,
    required this.postdate,
    required this.uid,
  });
}

String _buildCookieHeaderForUri(AuthCookieJar cookieJar, Uri uri) {
  final comparisonInstant = DateTime.now();
  final allCookieHeader = cookieJar.buildAllCookiesHeader(
    now: comparisonInstant,
  );
  var cookieHeader = cookieJar.buildCookieHeaderForUri(
    uri,
    now: comparisonInstant,
  );

  if (cookieHeader.trim().isEmpty && allCookieHeader.trim().isNotEmpty) {
    cookieHeader = allCookieHeader;
  }

  return cookieHeader;
}

String? _findCookieValueInJar(AuthCookieJar cookieJar, String name) {
  final normalizedName = name.trim();
  if (normalizedName.isEmpty) {
    return null;
  }

  for (final cookie in cookieJar.cookies) {
    if (cookie.name != normalizedName) {
      continue;
    }

    final normalizedValue = cookie.value.trim();
    if (normalizedValue.isNotEmpty) {
      return normalizedValue;
    }
  }

  return null;
}

String? _extractCookieValueFromHeader(String cookieHeader, String name) {
  final normalizedName = name.trim();
  if (cookieHeader.trim().isEmpty || normalizedName.isEmpty) {
    return null;
  }

  for (final segment in cookieHeader.split(';')) {
    final separatorIndex = segment.indexOf('=');
    if (separatorIndex <= 0) {
      continue;
    }

    final cookieName = segment.substring(0, separatorIndex).trim();
    if (cookieName != normalizedName) {
      continue;
    }

    final cookieValue = segment.substring(separatorIndex + 1).trim();
    if (cookieValue.isNotEmpty) {
      return cookieValue;
    }
  }

  return null;
}

class ReplyPublishException implements Exception {
  final String message;

  const ReplyPublishException(this.message);

  @override
  String toString() => message;
}

class ThreadPublishException implements Exception {
  final String message;

  const ThreadPublishException(this.message);

  @override
  String toString() => message;
}

String formatReplySubmitContent(
  String content, {
  HtmlExportService htmlExportService = const HtmlExportService(),
  ContentExportService contentExportService = const ContentExportService(),
  VoteContentExportMode voteMode = VoteContentExportMode.replySpan,
}) {
  if (content.trim().isEmpty) {
    return '';
  }

  try {
    final normalizedDocument = htmlExportService.normalizeRichTextHtml(content);
    final formatted = contentExportService.exportDocument(
      normalizedDocument,
      blockSeparator: '\n',
      mergeAdjacentParagraphs: true,
      voteMode: voteMode,
    );
    if (formatted.trim().isNotEmpty) {
      return formatted;
    }
  } catch (_) {
    // Fall back to the original string when normalization cannot recover it.
  }

  return content;
}

abstract class ThreadPublishService {
  Future<ComposerSubmissionReceipt> publishReply(ReplyDraft draft);

  Future<ComposerSubmissionReceipt> publishRichTextThread(
    RichTextThreadDraft draft, {
    required ThreadPublishOptions options,
  });

  Future<ComposerSubmissionReceipt> publishVideoThread(
    VideoThreadDraft draft, {
    required ThreadPublishOptions options,
  });
}

class HupuReplyPublishService implements ThreadPublishService {
  static final Uri _createReplyUri = Uri.parse(
    'https://bbs.hupu.com/pcmapi/pc/bbs/v1/createReply',
  );
  static final Uri _checkUploadLimitUri = Uri.parse(
    ApiConfig.apiPath('video/v1/checkUploadLimit'),
  );

  final http.Client _client;
  final AuthSessionManager _authSessionManager;
  final BbsCommunityCookieBootstrapService _communityCookieBootstrapService;
  final String _threadId;
  final String? _quotePid;
  final StubThreadPublishService _fallbackPublishService;

  HupuReplyPublishService({
    required http.Client client,
    required AuthSessionManager authSessionManager,
    required String threadId,
    String? quotePid,
    BbsCommunityCookieBootstrapService? communityCookieBootstrapService,
    StubThreadPublishService? fallbackPublishService,
  }) : _client = client,
       _authSessionManager = authSessionManager,
       _threadId = threadId.trim(),
       _quotePid = quotePid?.trim(),
       _communityCookieBootstrapService =
           communityCookieBootstrapService ??
           BbsCommunityCookieBootstrapService(),
       _fallbackPublishService =
           fallbackPublishService ?? const StubThreadPublishService();

  @override
  Future<ComposerSubmissionReceipt> publishReply(ReplyDraft draft) async {
    if (_threadId.isEmpty) {
      throw const ReplyPublishException('当前回复缺少 tid，暂时无法发送。');
    }

    final rawContent = draft.content?.trim();
    if (rawContent == null || rawContent.isEmpty) {
      throw const ReplyPublishException('当前回复缺少发送内容。');
    }
    final content = formatReplySubmitContent(rawContent);
    final videoPayload = _resolveReplyVideoPayload(draft.attachments);

    final requestContext = await _prepareRequestContext();
    await _ensureReplyVideoWithinUploadLimit(
      attachment: videoPayload.attachment,
      cookieHeader: requestContext.cookieHeader,
    );
    final response = await _client.post(
      _createReplyUri,
      headers: <String, String>{
        'accept': 'application/json, text/plain, */*',
        'content-type': 'application/json;charset=UTF-8',
        'cookie': requestContext.cookieHeader,
        'origin': 'https://bbs.hupu.com',
        'referer': _buildReplyReferer(),
        'user-agent': ApiConfig.userAgent,
        'x-csrf-token': requestContext.csrfToken,
      },
      body: jsonEncode(<String, Object?>{
        'topicId': '$mainTopicID',
        'videoCover': videoPayload.videoCover,
        'videoUrl': videoPayload.videoUrl,
        'videoSource': videoPayload.videoSource,
        'content': content,
        'shumeiId': '',
        'deviceid': '',
        'quoteId': _quotePid?.isNotEmpty == true ? _quotePid : '',
        'tid': _threadId,
      }),
    );

    if (response.statusCode != 200) {
      throw ReplyPublishException('回复发送失败（${response.statusCode}）。');
    }

    final payload = _decodeResponseBody(response.body);
    final code = payload['code'];
    final data = payload['data'];
    if (code != 1 || data is! Map<String, dynamic>) {
      final message =
          (payload['msg'] as String?)?.trim() ?? '回复发送失败，服务端未返回成功结果。';
      throw ReplyPublishException(message.isEmpty ? '回复发送失败。' : message);
    }

    final pid = data['pid']?.toString().trim();
    final toastMessage = (data['toastMsg'] as String?)?.trim();
    final summary = switch ((toastMessage, pid)) {
      (final message?, _) when message.isNotEmpty => message,
      (_, final replyPid?) when replyPid.isNotEmpty => '回复已发送（pid: $replyPid）',
      _ => '回复已发送',
    };

    return ComposerSubmissionReceipt(
      channel: 'reply',
      summary: summary,
      submittedAt: DateTime.now(),
      replyPayload: ReplySubmissionPayload(
        auditStatus: parseNullableInt(data['audit_status']),
        content: parseNullableString(data['content'])?.trim(),
        pid: data['pid']?.toString().trim(),
        postdate: parseNullableInt(data['postdate']),
        uid: data['uid']?.toString().trim(),
      ),
    );
  }

  @override
  Future<ComposerSubmissionReceipt> publishRichTextThread(
    RichTextThreadDraft draft, {
    required ThreadPublishOptions options,
  }) {
    return _fallbackPublishService.publishRichTextThread(
      draft,
      options: options,
    );
  }

  @override
  Future<ComposerSubmissionReceipt> publishVideoThread(
    VideoThreadDraft draft, {
    required ThreadPublishOptions options,
  }) {
    return _fallbackPublishService.publishVideoThread(draft, options: options);
  }

  Future<_ReplyPublishRequestContext> _prepareRequestContext() async {
    if (_authSessionManager.activeSource == AuthCookieSource.login) {
      return _prepareLoginRequestContext();
    }

    final cookieHeader = _authSessionManager
        .getCookieHeaderForUriSync(_createReplyUri)
        .trim();
    if (cookieHeader.isEmpty) {
      throw const ReplyPublishException('当前登录态缺少回复所需 Cookie。');
    }

    final csrfToken = _extractCookieValueFromHeader(cookieHeader, 'csrfToken');
    if (csrfToken == null || csrfToken.isEmpty) {
      throw const ReplyPublishException('当前会话缺少 csrfToken，请重新登录后再试。');
    }

    return _ReplyPublishRequestContext(
      cookieHeader: cookieHeader,
      csrfToken: csrfToken,
    );
  }

  Future<_ReplyPublishRequestContext> _prepareLoginRequestContext() async {
    var cookieJar = AuthCookieJar.fromCookies(
      _authSessionManager.loginCookieEntries,
    );
    if (cookieJar.isEmpty) {
      throw const ReplyPublishException('当前登录态缺少回复所需 Cookie。');
    }

    var csrfToken = _findCookieValueInJar(cookieJar, 'csrfToken');
    if (csrfToken == null || csrfToken.isEmpty) {
      final enrichedCookieJar = await _communityCookieBootstrapService.enrich(
        cookieJar,
      );
      final enrichedCsrfToken = _findCookieValueInJar(
        enrichedCookieJar,
        'csrfToken',
      );
      if (enrichedCsrfToken != null && enrichedCsrfToken.isNotEmpty) {
        cookieJar = enrichedCookieJar;
        csrfToken = enrichedCsrfToken;
        await _authSessionManager.saveLoginCookieEntries(cookieJar.cookies);
      }
    }

    final cookieHeader = _buildCookieHeaderForUri(
      cookieJar,
      _createReplyUri,
    ).trim();
    if (cookieHeader.isEmpty) {
      throw const ReplyPublishException('当前登录态缺少回复所需 Cookie。');
    }
    if (csrfToken == null || csrfToken.isEmpty) {
      throw const ReplyPublishException('当前登录态缺少 csrfToken，请重新登录后再试。');
    }

    return _ReplyPublishRequestContext(
      cookieHeader: cookieHeader,
      csrfToken: csrfToken,
    );
  }

  Map<String, dynamic> _decodeResponseBody(String responseBody) {
    return _decodeJsonMap(responseBody, failureMessage: '回复发送失败，服务端返回格式不正确。');
  }

  Map<String, dynamic> _decodeJsonMap(
    String responseBody, {
    required String failureMessage,
  }) {
    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is! Map<String, dynamic>) {
        throw ReplyPublishException(failureMessage);
      }
      return decoded;
    } on FormatException {
      throw ReplyPublishException(failureMessage);
    }
  }

  String _buildReplyReferer() {
    return 'https://bbs.hupu.com/reply/$mainTopicID/$_threadId?quoteId=';
  }

  Future<void> _ensureReplyVideoWithinUploadLimit({
    required ComposerAttachment? attachment,
    required String cookieHeader,
  }) async {
    if (attachment == null) {
      return;
    }

    final uploadLimit = await _fetchReplyVideoUploadLimit(cookieHeader);
    if (!uploadLimit.uploadPrivilege) {
      throw const ReplyPublishException('当前账号暂无视频上传权限。');
    }

    final duration = attachment.duration;
    if (duration == null || duration <= Duration.zero) {
      throw const ReplyPublishException('当前视频缺少时长信息，无法校验发送限制，请重新选择视频后再试。');
    }

    final durationSeconds =
        duration.inMilliseconds / Duration.millisecondsPerSecond;
    if (durationSeconds > uploadLimit.videoTimeMaxSeconds) {
      throw ReplyPublishException(
        '当前视频时长不能超过 ${uploadLimit.videoTimeMaxSeconds} 秒。',
      );
    }

    final bytes = await _resolveReplyVideoBytes(attachment);
    if (bytes == null || bytes <= 0) {
      throw const ReplyPublishException('当前视频缺少大小信息，无法校验发送限制，请重新选择视频后再试。');
    }
    if (bytes > uploadLimit.uploadVideoMaxBytes) {
      throw ReplyPublishException(
        '当前视频大小不能超过 ${uploadLimit.uploadVideoMaxMb} MB。',
      );
    }
  }

  Future<_ReplyVideoUploadLimit> _fetchReplyVideoUploadLimit(
    String cookieHeader,
  ) async {
    final response = await _client.get(
      _checkUploadLimitUri,
      headers: <String, String>{
        'accept': 'application/json, text/plain, */*',
        'cookie': cookieHeader,
        'user-agent': ApiConfig.userAgent,
      },
    );
    if (response.statusCode != 200) {
      throw ReplyPublishException('视频发送限制检查失败（${response.statusCode}）。');
    }

    final payload = _decodeJsonMap(
      response.body,
      failureMessage: '视频发送限制检查失败，服务端返回格式不正确。',
    );
    final code = payload['code'];
    final success = parseBool(payload['success'], fallback: code == 1);
    final message = parseNullableString(payload['msg'])?.trim();
    if (!success || code != 1) {
      throw ReplyPublishException(
        message == null || message.isEmpty ? '视频发送限制检查失败。' : message,
      );
    }

    final data = payload['data'];
    if (data is! Map) {
      throw const ReplyPublishException('视频发送限制检查失败，服务端返回格式不正确。');
    }

    return _ReplyVideoUploadLimit.fromJson(Map<String, dynamic>.from(data));
  }

  Future<int?> _resolveReplyVideoBytes(ComposerAttachment attachment) async {
    final existingBytes = attachment.bytes;
    if (existingBytes != null && existingBytes > 0) {
      return existingBytes;
    }

    final localPath = attachment.localPath?.trim();
    if (localPath == null || localPath.isEmpty) {
      return null;
    }

    final file = io.File(localPath);
    if (!await file.exists()) {
      return null;
    }

    final bytes = await file.length();
    return bytes > 0 ? bytes : null;
  }

  _ReplyVideoPayload _resolveReplyVideoPayload(
    List<ComposerAttachment> attachments,
  ) {
    ComposerAttachment? readyVideoAttachment;
    for (final attachment in attachments) {
      if (attachment.type != ComposerAttachmentType.video) {
        continue;
      }

      if (attachment.uploadState == ComposerUploadState.failed) {
        throw const ReplyPublishException('视频附件上传失败，请移除后重试。');
      }
      if (attachment.uploadState != ComposerUploadState.uploaded) {
        throw const ReplyPublishException('视频附件仍在上传，请稍候再发。');
      }

      final remoteUrl = attachment.remoteUrl?.trim();
      if (remoteUrl == null || remoteUrl.isEmpty) {
        throw const ReplyPublishException('视频附件还未生成可用地址，请稍候再试。');
      }

      readyVideoAttachment ??= attachment;
    }

    if (readyVideoAttachment == null) {
      return const _ReplyVideoPayload(
        attachment: null,
        videoCover: '',
        videoSource: '',
        videoUrl: '',
      );
    }

    return _ReplyVideoPayload(
      attachment: readyVideoAttachment,
      videoCover: '',
      videoSource: '',
      videoUrl: readyVideoAttachment.remoteUrl!.trim(),
    );
  }
}

class HupuThreadPublishService implements ThreadPublishService {
  static final Uri _createThreadUri = Uri.parse(
    'https://bbs.hupu.com/pcmapi/pc/bbs/v1/createThread',
  );
  static final Uri _editThreadUri = Uri.parse(
    'https://bbs.hupu.com/pcmapi/pc/bbs/v1/editThread',
  );

  final http.Client _client;
  final AuthSessionManager _authSessionManager;
  final BbsCommunityCookieBootstrapService _communityCookieBootstrapService;
  final HtmlExportService _htmlExportService;
  final ContentExportService _contentExportService;
  final JsonV3ExportService _jsonV3ExportService;

  HupuThreadPublishService({
    required http.Client client,
    required AuthSessionManager authSessionManager,
    BbsCommunityCookieBootstrapService? communityCookieBootstrapService,
    HtmlExportService? htmlExportService,
    ContentExportService? contentExportService,
    JsonV3ExportService? jsonV3ExportService,
  }) : _client = client,
       _authSessionManager = authSessionManager,
       _communityCookieBootstrapService =
           communityCookieBootstrapService ??
           BbsCommunityCookieBootstrapService(),
       _htmlExportService = htmlExportService ?? const HtmlExportService(),
       _contentExportService =
           contentExportService ?? const ContentExportService(),
       _jsonV3ExportService =
           jsonV3ExportService ?? const JsonV3ExportService();

  @override
  Future<ComposerSubmissionReceipt> publishReply(ReplyDraft draft) {
    return Future<ComposerSubmissionReceipt>.error(
      UnsupportedError('Thread publisher does not publish replies.'),
    );
  }

  @override
  Future<ComposerSubmissionReceipt> publishRichTextThread(
    RichTextThreadDraft draft, {
    required ThreadPublishOptions options,
  }) async {
    final title = draft.title.trim();
    if (title.isEmpty) {
      throw const ThreadPublishException('当前主贴缺少标题。');
    }
    if (title.runes.length < 4) {
      throw const ThreadPublishException('标题不能少于4个字。');
    }

    final normalizedDocument = _buildNormalizedDocument(draft);
    if (normalizedDocument.isEmpty) {
      throw const ThreadPublishException('当前主贴缺少发送内容。');
    }

    final htmlV3 = normalizedDocument.toHtml();
    final content = _contentExportService.exportDocument(normalizedDocument);
    if (content.trim().isEmpty) {
      throw const ThreadPublishException('当前主贴缺少发送内容。');
    }
    if (draft.voteDraft != null &&
        (draft.createdVoteId == null || draft.createdVoteId! <= 0)) {
      throw const ThreadPublishException('当前投票尚未创建完成，请稍后重试。');
    }

    final normalizedEditThreadId = draft.editThreadId?.trim();
    final topicId = draft.topicId ?? mainTopicID;
    final requestUri =
        normalizedEditThreadId == null || normalizedEditThreadId.isEmpty
        ? _createThreadUri
        : _editThreadUri.replace(
            queryParameters: <String, String>{'tid': normalizedEditThreadId},
          );
    final isEditMode =
        normalizedEditThreadId != null && normalizedEditThreadId.isNotEmpty;
    final requestContext = await _prepareRequestContext(requestUri);
    final response = await _client.post(
      requestUri,
      headers: <String, String>{
        'accept': 'application/json, text/plain, */*',
        'content-type': 'application/json;charset=UTF-8',
        'cookie': requestContext.cookieHeader,
        'origin': 'https://bbs.hupu.com',
        'referer': _buildThreadComposerReferer(
          topicId: topicId,
          editThreadId: normalizedEditThreadId,
        ),
        'user-agent': ApiConfig.userAgent,
        'x-csrf-token': requestContext.csrfToken,
      },
      body: jsonEncode(<String, Object?>{
        'title': title,
        'content': content,
        'format': jsonEncode(<String, Object?>{
          'htmlV3': htmlV3,
          'jsonV3': _jsonV3ExportService.exportDocumentMap(normalizedDocument),
          'imgList': const <Object>[],
          'videoInfo': const <String, int>{'extra': 1},
        }),
        'topicId': topicId,
        'tagIdList': options.tagIdList,
        'shumeiId': '',
        'zoneId': options.zoneId,
        'visibleRange': options.visibleRange,
        if (draft.createdVoteId != null) 'voteId': draft.createdVoteId,
      }),
    );

    if (response.statusCode != 200) {
      throw ThreadPublishException(
        isEditMode
            ? '主贴保存失败（${response.statusCode}）。'
            : '主贴发送失败（${response.statusCode}）。',
      );
    }

    final payload = _decodeResponseBody(response.body);
    final code = payload['code'];
    final data = payload['data'];
    if (code != 1) {
      final message =
          (payload['msg'] as String?)?.trim() ??
          (isEditMode ? '主贴修改失败，服务端未返回成功结果。' : '主贴发送失败，服务端未返回成功结果。');
      throw ThreadPublishException(
        message.isEmpty ? (isEditMode ? '主贴修改失败。' : '主贴发送失败。') : message,
      );
    }

    if (isEditMode) {
      return ComposerSubmissionReceipt(
        channel: 'thread.rich_text.edit',
        summary: '主贴修改已保存',
        submittedAt: DateTime.now(),
      );
    }

    if (data is! Map<String, dynamic>) {
      throw const ThreadPublishException('主贴发送失败，服务端返回格式不正确。');
    }

    final tid = data['tid']?.toString().trim();
    final shortTitle = parseNullableString(data['shortTitle'])?.trim();
    final summary = switch ((shortTitle, tid)) {
      (final responseTitle?, final createdTid?)
          when responseTitle.isNotEmpty && createdTid.isNotEmpty =>
        '主贴已发送：$responseTitle（tid: $createdTid）',
      (_, final createdTid?) when createdTid.isNotEmpty =>
        '主贴已发送（tid: $createdTid）',
      (final responseTitle?, _) when responseTitle.isNotEmpty =>
        '主贴已发送：$responseTitle',
      _ => '主贴已发送',
    };

    return ComposerSubmissionReceipt(
      channel: 'thread.rich_text',
      summary: summary,
      submittedAt: DateTime.now(),
    );
  }

  @override
  Future<ComposerSubmissionReceipt> publishVideoThread(
    VideoThreadDraft draft, {
    required ThreadPublishOptions options,
  }) {
    return Future<ComposerSubmissionReceipt>.error(
      const ThreadPublishException('当前发送接口暂不支持视频主贴。'),
    );
  }

  Future<_ReplyPublishRequestContext> _prepareRequestContext(
    Uri requestUri,
  ) async {
    if (_authSessionManager.activeSource == AuthCookieSource.login) {
      return _prepareLoginRequestContext(requestUri);
    }

    final cookieHeader = _authSessionManager
        .getCookieHeaderForUriSync(requestUri)
        .trim();
    if (cookieHeader.isEmpty) {
      throw const ThreadPublishException('当前登录态缺少主贴发送所需 Cookie。');
    }

    final csrfToken = _extractCookieValueFromHeader(cookieHeader, 'csrfToken');
    if (csrfToken == null || csrfToken.isEmpty) {
      throw const ThreadPublishException('当前会话缺少 csrfToken，请重新登录后再试。');
    }

    return _ReplyPublishRequestContext(
      cookieHeader: cookieHeader,
      csrfToken: csrfToken,
    );
  }

  Future<_ReplyPublishRequestContext> _prepareLoginRequestContext(
    Uri requestUri,
  ) async {
    var cookieJar = AuthCookieJar.fromCookies(
      _authSessionManager.loginCookieEntries,
    );
    if (cookieJar.isEmpty) {
      throw const ThreadPublishException('当前登录态缺少主贴发送所需 Cookie。');
    }

    var csrfToken = _findCookieValueInJar(cookieJar, 'csrfToken');
    if (csrfToken == null || csrfToken.isEmpty) {
      final enrichedCookieJar = await _communityCookieBootstrapService.enrich(
        cookieJar,
      );
      final enrichedCsrfToken = _findCookieValueInJar(
        enrichedCookieJar,
        'csrfToken',
      );
      if (enrichedCsrfToken != null && enrichedCsrfToken.isNotEmpty) {
        cookieJar = enrichedCookieJar;
        csrfToken = enrichedCsrfToken;
        await _authSessionManager.saveLoginCookieEntries(cookieJar.cookies);
      }
    }

    final cookieHeader = _buildCookieHeaderForUri(cookieJar, requestUri).trim();
    if (cookieHeader.isEmpty) {
      throw const ThreadPublishException('当前登录态缺少主贴发送所需 Cookie。');
    }
    if (csrfToken == null || csrfToken.isEmpty) {
      throw const ThreadPublishException('当前登录态缺少 csrfToken，请重新登录后再试。');
    }

    return _ReplyPublishRequestContext(
      cookieHeader: cookieHeader,
      csrfToken: csrfToken,
    );
  }

  Map<String, dynamic> _decodeResponseBody(String responseBody) {
    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is! Map<String, dynamic>) {
        throw const ThreadPublishException('主贴发送失败，服务端返回格式不正确。');
      }
      return decoded;
    } on FormatException {
      throw const ThreadPublishException('主贴发送失败，服务端返回格式不正确。');
    }
  }

  String _buildThreadComposerReferer({
    required int topicId,
    String? editThreadId,
  }) {
    final normalizedEditThreadId = editThreadId?.trim();
    if (normalizedEditThreadId != null && normalizedEditThreadId.isNotEmpty) {
      return 'https://bbs.hupu.com/newpost/$topicId/$normalizedEditThreadId';
    }
    return 'https://bbs.hupu.com/newpost/$topicId';
  }

  ComposerNormalizedRichTextDocument _buildNormalizedDocument(
    RichTextThreadDraft draft,
  ) {
    final bodyHtml = draft.bodyHtml?.trim();
    if (bodyHtml != null && bodyHtml.isNotEmpty) {
      return _htmlExportService.normalizeRichTextHtml(bodyHtml);
    }
    return _htmlExportService.buildNormalizedRichTextDocument(draft.deltaJson);
  }
}

class StubThreadPublishService implements ThreadPublishService {
  const StubThreadPublishService();

  @override
  Future<ComposerSubmissionReceipt> publishReply(ReplyDraft draft) async {
    await Future<void>.delayed(const Duration(milliseconds: 420));
    return ComposerSubmissionReceipt(
      channel: 'reply',
      summary: '回复草稿已通过 stub 服务提交',
      submittedAt: DateTime.now(),
    );
  }

  @override
  Future<ComposerSubmissionReceipt> publishRichTextThread(
    RichTextThreadDraft draft, {
    required ThreadPublishOptions options,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 480));
    final isEditMode = draft.editThreadId?.trim().isNotEmpty == true;
    return ComposerSubmissionReceipt(
      channel: isEditMode ? 'thread.rich_text.edit' : 'thread.rich_text',
      summary: isEditMode
          ? '图文主贴修改草稿已通过 stub 服务保存到${options.destinationLabel}（${options.visibilityLabel}）'
          : '图文主贴草稿已通过 stub 服务提交到${options.destinationLabel}（${options.visibilityLabel}）',
      submittedAt: DateTime.now(),
    );
  }

  @override
  Future<ComposerSubmissionReceipt> publishVideoThread(
    VideoThreadDraft draft, {
    required ThreadPublishOptions options,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 520));
    return ComposerSubmissionReceipt(
      channel: 'thread.video_only',
      summary:
          '视频主贴草稿已通过 stub 服务提交到${options.destinationLabel}（${options.visibilityLabel}）',
      submittedAt: DateTime.now(),
    );
  }
}

class _ReplyPublishRequestContext {
  final String cookieHeader;
  final String csrfToken;

  const _ReplyPublishRequestContext({
    required this.cookieHeader,
    required this.csrfToken,
  });
}

class _ReplyVideoPayload {
  final ComposerAttachment? attachment;
  final String videoCover;
  final String videoSource;
  final String videoUrl;

  const _ReplyVideoPayload({
    required this.attachment,
    required this.videoCover,
    required this.videoSource,
    required this.videoUrl,
  });
}

class _ReplyVideoUploadLimit {
  final int videoTimeMaxSeconds;
  final bool uploadPrivilege;
  final int uploadVideoMaxMb;

  const _ReplyVideoUploadLimit({
    required this.videoTimeMaxSeconds,
    required this.uploadPrivilege,
    required this.uploadVideoMaxMb,
  });

  int get uploadVideoMaxBytes => uploadVideoMaxMb * 1024 * 1024;

  factory _ReplyVideoUploadLimit.fromJson(Map<String, dynamic> json) {
    final videoTimeMaxSeconds = parseNullableInt(json['video_time_max']);
    final uploadVideoMaxMb = parseNullableInt(json['upload_video_max']);
    if (videoTimeMaxSeconds == null ||
        videoTimeMaxSeconds <= 0 ||
        uploadVideoMaxMb == null ||
        uploadVideoMaxMb <= 0) {
      throw const ReplyPublishException('视频发送限制检查失败，服务端返回内容不完整。');
    }

    return _ReplyVideoUploadLimit(
      videoTimeMaxSeconds: videoTimeMaxSeconds,
      uploadPrivilege: parseBool(json['upload_privilege']),
      uploadVideoMaxMb: uploadVideoMaxMb,
    );
  }
}
