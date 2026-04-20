import 'dart:convert';
import 'dart:io' as io;

import '../../auth/auth_cookie_jar.dart';
import '../../auth/auth_session_manager.dart';
import '../../auth/web_login_session_service.dart';
import '../../models/composer/composer_attachment.dart';
import '../../models/internal_settings.dart';
import '../../network/api_config.dart';

final Uri _replyImageUploadUri = Uri.parse(
  'https://bbs.hupu.com/postnew/multiUpload',
);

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

class ComposerImageUploadException implements Exception {
  final String message;

  const ComposerImageUploadException(this.message);

  @override
  String toString() => message;
}

class ComposerImageUploadHttpResponse {
  final int statusCode;
  final String body;

  const ComposerImageUploadHttpResponse({
    required this.statusCode,
    required this.body,
  });
}

typedef ComposerImageUploadRequestExecutor =
    Future<ComposerImageUploadHttpResponse> Function({
      required Uri uri,
      required Map<String, String> headers,
      required String fieldName,
      required String filename,
      required String contentType,
      required List<int> fileBytes,
    });

abstract class ComposerImageUploadService {
  Future<ComposerAttachment> uploadImage(ComposerAttachment attachment);
}

class NoopComposerImageUploadService implements ComposerImageUploadService {
  const NoopComposerImageUploadService();

  @override
  Future<ComposerAttachment> uploadImage(ComposerAttachment attachment) {
    return Future<ComposerAttachment>.error(
      const ComposerImageUploadException('图片上传服务未配置。'),
    );
  }
}

class HupuComposerImageUploadService implements ComposerImageUploadService {
  final AuthSessionManager _authSessionManager;
  final BbsCommunityCookieBootstrapService _communityCookieBootstrapService;
  final ComposerImageUploadRequestExecutor _requestExecutor;
  final String? _replyThreadId;
  final String? _createThreadTopicId;

  HupuComposerImageUploadService({
    required AuthSessionManager authSessionManager,
    String? replyThreadId,
    String? createThreadTopicId,
    BbsCommunityCookieBootstrapService? communityCookieBootstrapService,
    ComposerImageUploadRequestExecutor? requestExecutor,
  }) : _authSessionManager = authSessionManager,
       _replyThreadId = replyThreadId?.trim(),
       _createThreadTopicId = createThreadTopicId?.trim(),
       _communityCookieBootstrapService =
           communityCookieBootstrapService ??
           BbsCommunityCookieBootstrapService(),
       _requestExecutor = requestExecutor ?? _defaultRequestExecutor;

  @override
  Future<ComposerAttachment> uploadImage(ComposerAttachment attachment) async {
    if (attachment.type != ComposerAttachmentType.image) {
      throw const ComposerImageUploadException('当前附件不是图片，无法上传。');
    }

    final existingRemoteUrl = attachment.remoteUrl?.trim();
    if (existingRemoteUrl != null && existingRemoteUrl.isNotEmpty) {
      return _rebuildAttachment(
        attachment,
        uploadState: ComposerUploadState.uploaded,
        remoteUrl: existingRemoteUrl,
        progress: 1,
      );
    }

    final localPath = attachment.localPath?.trim();
    if (localPath == null || localPath.isEmpty) {
      throw const ComposerImageUploadException('当前图片缺少本地路径，无法上传。');
    }

    final file = io.File(localPath);
    if (!await file.exists()) {
      throw const ComposerImageUploadException('当前图片文件不存在，无法上传。');
    }

    final fileBytes = await file.readAsBytes();
    if (fileBytes.isEmpty) {
      throw const ComposerImageUploadException('当前图片文件为空，无法上传。');
    }

    final filename = _resolveUploadFileName(file, attachment.label);
    final requestContext = await _prepareUploadRequestContext();
    final response = await _requestExecutor(
      uri: _replyImageUploadUri,
      headers: <String, String>{
        'accept': '*/*',
        'cookie': requestContext.cookieHeader,
        'origin': 'https://bbs.hupu.com',
        'referer': _buildUploadReferer(),
        'user-agent': ApiConfig.userAgent,
        'x-csrf-token': requestContext.csrfToken,
      },
      fieldName: filename,
      filename: filename,
      contentType: _resolveImageContentType(filename),
      fileBytes: fileBytes,
    );

    if (response.statusCode != 200) {
      throw ComposerImageUploadException('图片上传失败（${response.statusCode}）。');
    }

    final uploadedUrl = _parseUploadedUrl(response.body);
    return _rebuildAttachment(
      attachment,
      uploadState: ComposerUploadState.uploaded,
      remoteUrl: uploadedUrl,
      progress: 1,
    );
  }

  Future<_ComposerImageUploadRequestContext>
  _prepareUploadRequestContext() async {
    if (_authSessionManager.activeSource == AuthCookieSource.login) {
      return _prepareLoginUploadRequestContext();
    }

    final cookieHeader = _authSessionManager
        .getCookieHeaderForUriSync(_replyImageUploadUri)
        .trim();
    if (cookieHeader.isEmpty) {
      throw const ComposerImageUploadException('当前登录态缺少上传图片所需 Cookie。');
    }

    final csrfToken = _extractCookieValueFromHeader(cookieHeader, 'csrfToken');
    if (csrfToken == null || csrfToken.isEmpty) {
      throw const ComposerImageUploadException('当前会话缺少 csrfToken，请重新登录后再试。');
    }

    return _ComposerImageUploadRequestContext(
      cookieHeader: cookieHeader,
      csrfToken: csrfToken,
    );
  }

  Future<_ComposerImageUploadRequestContext>
  _prepareLoginUploadRequestContext() async {
    var cookieJar = AuthCookieJar.fromCookies(
      _authSessionManager.loginCookieEntries,
    );
    if (cookieJar.isEmpty) {
      throw const ComposerImageUploadException('当前登录态缺少上传图片所需 Cookie。');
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
      _replyImageUploadUri,
    ).trim();
    if (cookieHeader.isEmpty) {
      throw const ComposerImageUploadException('当前登录态缺少上传图片所需 Cookie。');
    }
    if (csrfToken == null || csrfToken.isEmpty) {
      throw const ComposerImageUploadException('当前登录态缺少 csrfToken，请重新登录后再试。');
    }

    return _ComposerImageUploadRequestContext(
      cookieHeader: cookieHeader,
      csrfToken: csrfToken,
    );
  }

  String _parseUploadedUrl(String responseBody) {
    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is! List) {
        throw const ComposerImageUploadException('图片上传返回结果格式不正确。');
      }

      final urls = <String>[];
      for (final item in decoded) {
        if (item is! String) {
          throw const ComposerImageUploadException('图片上传返回结果格式不正确。');
        }
        final normalizedUrl = item.trim();
        if (normalizedUrl.isEmpty) {
          throw const ComposerImageUploadException('图片上传返回了空地址。');
        }
        urls.add(normalizedUrl);
      }

      if (urls.isEmpty) {
        throw const ComposerImageUploadException('图片上传未返回可用地址。');
      }

      return urls.first;
    } on FormatException {
      throw const ComposerImageUploadException('图片上传返回结果格式不正确。');
    }
  }

  String _resolveUploadFileName(io.File file, String fallbackLabel) {
    final fileName = file.uri.pathSegments.isEmpty
        ? ''
        : file.uri.pathSegments.last.trim();
    if (fileName.isNotEmpty) {
      return fileName;
    }

    final normalizedLabel = fallbackLabel.trim();
    if (normalizedLabel.isNotEmpty) {
      return normalizedLabel;
    }

    return 'reply-image.png';
  }

  String _resolveImageContentType(String filename) {
    final normalizedFilename = filename.trim().toLowerCase();
    if (normalizedFilename.endsWith('.jpg') ||
        normalizedFilename.endsWith('.jpeg')) {
      return 'image/jpeg';
    }
    if (normalizedFilename.endsWith('.gif')) {
      return 'image/gif';
    }
    if (normalizedFilename.endsWith('.webp')) {
      return 'image/webp';
    }
    if (normalizedFilename.endsWith('.bmp')) {
      return 'image/bmp';
    }

    return 'image/png';
  }

  ComposerAttachment _rebuildAttachment(
    ComposerAttachment attachment, {
    required ComposerUploadState uploadState,
    String? remoteUrl,
    required double progress,
  }) {
    return ComposerAttachment(
      id: attachment.id,
      type: attachment.type,
      uploadState: uploadState,
      label: attachment.label,
      localPath: attachment.localPath,
      remoteUrl: remoteUrl ?? attachment.remoteUrl,
      thumbnailUrl: attachment.thumbnailUrl,
      duration: attachment.duration,
      bytes: attachment.bytes,
      progress: progress,
    );
  }

  String _buildUploadReferer() {
    final threadId = _replyThreadId;
    if (threadId == null || threadId.isEmpty) {
      final topicId = _createThreadTopicId;
      if (topicId == null || topicId.isEmpty) {
        return 'https://bbs.hupu.com/';
      }

      return 'https://bbs.hupu.com/newpost/$topicId';
    }

    return 'https://bbs.hupu.com/reply/$mainTopicID/$threadId?quoteId=';
  }

  static Future<ComposerImageUploadHttpResponse> _defaultRequestExecutor({
    required Uri uri,
    required Map<String, String> headers,
    required String fieldName,
    required String filename,
    required String contentType,
    required List<int> fileBytes,
  }) async {
    final client = io.HttpClient();
    final boundary =
        '----BlueFishBoundary${DateTime.now().microsecondsSinceEpoch}';

    try {
      final request = await client.postUrl(uri);
      headers.forEach(request.headers.set);
      request.headers.set(
        io.HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );

      request.add(utf8.encode('--$boundary\r\n'));
      request.add(
        utf8.encode(
          'Content-Disposition: form-data; name="${_escapeMultipartHeaderValue(fieldName)}"; filename="${_escapeMultipartHeaderValue(filename)}"\r\n',
        ),
      );
      request.add(utf8.encode('Content-Type: $contentType\r\n\r\n'));
      request.add(fileBytes);
      request.add(utf8.encode('\r\n--$boundary--\r\n'));

      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      return ComposerImageUploadHttpResponse(
        statusCode: response.statusCode,
        body: body,
      );
    } finally {
      client.close(force: true);
    }
  }
}

class _ComposerImageUploadRequestContext {
  final String cookieHeader;
  final String csrfToken;

  const _ComposerImageUploadRequestContext({
    required this.cookieHeader,
    required this.csrfToken,
  });
}

String _escapeMultipartHeaderValue(String value) {
  return value.replaceAll('\\', '\\\\').replaceAll('"', r'\"');
}
