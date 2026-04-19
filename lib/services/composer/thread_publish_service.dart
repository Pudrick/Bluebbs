import 'dart:async';
import 'dart:convert';

import 'package:bluefish/auth/auth_cookie_jar.dart';
import 'package:bluefish/auth/auth_session_manager.dart';
import 'package:bluefish/models/model_parsing.dart';
import 'package:bluefish/auth/web_login_session_service.dart';
import 'package:bluefish/models/internal_settings.dart';
import 'package:bluefish/network/api_config.dart';
import 'package:bluefish/services/composer/content_export_service.dart';
import 'package:bluefish/services/composer/html_export_service.dart';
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

String formatReplySubmitContent(
  String content, {
  HtmlExportService htmlExportService = const HtmlExportService(),
  ContentExportService contentExportService = const ContentExportService(),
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
    RichTextThreadDraft draft,
  );

  Future<ComposerSubmissionReceipt> publishVideoThread(VideoThreadDraft draft);
}

class HupuReplyPublishService implements ThreadPublishService {
  static final Uri _createReplyUri = Uri.parse(
    'https://bbs.hupu.com/pcmapi/pc/bbs/v1/createReply',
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

    final requestContext = await _prepareRequestContext();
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
        'videoCover': '',
        'videoUrl': '',
        'videoSource': '',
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
    RichTextThreadDraft draft,
  ) {
    return _fallbackPublishService.publishRichTextThread(draft);
  }

  @override
  Future<ComposerSubmissionReceipt> publishVideoThread(VideoThreadDraft draft) {
    return _fallbackPublishService.publishVideoThread(draft);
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
    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is! Map<String, dynamic>) {
        throw const ReplyPublishException('回复发送失败，服务端返回格式不正确。');
      }
      return decoded;
    } on FormatException {
      throw const ReplyPublishException('回复发送失败，服务端返回格式不正确。');
    }
  }

  String _buildReplyReferer() {
    return 'https://bbs.hupu.com/reply/$mainTopicID/$_threadId?quoteId=';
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
    RichTextThreadDraft draft,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 480));
    return ComposerSubmissionReceipt(
      channel: 'thread.rich_text',
      summary: '图文主贴草稿已通过 stub 服务提交',
      submittedAt: DateTime.now(),
    );
  }

  @override
  Future<ComposerSubmissionReceipt> publishVideoThread(
    VideoThreadDraft draft,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 520));
    return ComposerSubmissionReceipt(
      channel: 'thread.video_only',
      summary: '视频主贴草稿已通过 stub 服务提交',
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
