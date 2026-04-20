import 'dart:convert';
import 'dart:io' as io;

import 'package:bluefish/auth/auth_session_manager.dart';
import 'package:bluefish/models/composer/composer_attachment.dart';
import 'package:bluefish/models/composer/video_upload_config.dart';
import 'package:bluefish/network/api_config.dart';
import 'package:bluefish/services/composer/composer_video_picker_service.dart';
import 'package:bluefish/services/composer/video_upload_config_service.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

abstract class ThreadVideoUploadService {
  Future<ComposerAttachment> uploadVideo(ComposerAttachment attachment);
}

class ThreadVideoUploadException implements Exception {
  final String message;

  const ThreadVideoUploadException(this.message);

  @override
  String toString() => message;
}

class ThreadVideoUploadCanceledException extends ThreadVideoUploadException {
  const ThreadVideoUploadCanceledException(super.message);
}

class StubThreadVideoUploadService implements ThreadVideoUploadService {
  const StubThreadVideoUploadService();

  @override
  Future<ComposerAttachment> uploadVideo(ComposerAttachment attachment) async {
    await Future<void>.delayed(const Duration(milliseconds: 760));
    return attachment.copyWith(
      uploadState: ComposerUploadState.uploaded,
      progress: 1,
      remoteUrl: 'stub://video/${attachment.id}',
      signedRemoteUrl: 'stub://video/${attachment.id}?auth_key=stub',
      thumbnailUrl:
          attachment.thumbnailUrl ?? 'stub://video/${attachment.id}/cover',
      bytes: attachment.bytes ?? 16 * 1024 * 1024,
    );
  }
}

class HupuThreadVideoUploadService implements ThreadVideoUploadService {
  static final Uri _credentialsUri = Uri.parse(
    'https://hss.hupu.com/kaleido/hss/app/file/credentials',
  );
  static final Uri _uploadStatusUri = Uri.parse(
    'https://hss.hupu.com/kaleido/hss/uploadStatus',
  );
  static final Uri _videoAuthUri = Uri.parse(
    'https://bbs.hupu.com/pcmapi/pc/bbs/v1/video/auth',
  );

  final http.Client _client;
  final AuthSessionManager _authSessionManager;
  final VideoUploadConfigService _videoUploadConfigService;
  final ComposerVideoPickerService _videoPickerService;
  final DateTime Function() _clock;

  HupuThreadVideoUploadService({
    required http.Client client,
    required AuthSessionManager authSessionManager,
    required VideoUploadConfigService videoUploadConfigService,
    ComposerVideoPickerService? videoPickerService,
    DateTime Function()? clock,
  }) : _client = client,
       _authSessionManager = authSessionManager,
       _videoUploadConfigService = videoUploadConfigService,
       _videoPickerService =
           videoPickerService ?? DeviceComposerVideoPickerService(),
       _clock = clock ?? DateTime.now;

  @override
  Future<ComposerAttachment> uploadVideo(ComposerAttachment attachment) async {
    if (attachment.type != ComposerAttachmentType.video) {
      throw const ThreadVideoUploadException('当前附件不是视频，无法上传。');
    }

    final existingRemoteUrl = attachment.remoteUrl?.trim();
    if (existingRemoteUrl != null && existingRemoteUrl.isNotEmpty) {
      return _buildUploadedAttachment(
        attachment: attachment,
        remoteUrl: existingRemoteUrl,
      );
    }

    final uploadAttachment = await _resolveUploadAttachment(attachment);
    final localPath = uploadAttachment.localPath?.trim();
    if (localPath == null || localPath.isEmpty) {
      throw const ThreadVideoUploadException('当前视频缺少本地路径，无法上传。');
    }

    final file = io.File(localPath);
    if (!await file.exists()) {
      throw const ThreadVideoUploadException('当前视频文件不存在，无法上传。');
    }

    final fileBytes = await file.readAsBytes();
    if (fileBytes.isEmpty) {
      throw const ThreadVideoUploadException('当前视频文件为空，无法上传。');
    }

    final fileName = _resolveUploadFileName(file, uploadAttachment.label);
    final extension = _resolveVideoExtension(fileName);
    final contentType = _resolveVideoContentType(extension);
    final fileHash = md5.convert(fileBytes).toString();

    final initialConfig = await _videoUploadConfigService.getConfig();
    final credentials = await _requestCredentialsWithRefresh(
      config: initialConfig,
      fileHash: fileHash,
      extension: extension,
    );

    final existingFileSrc = credentials.fileSrc?.trim();
    if (existingFileSrc != null && existingFileSrc.isNotEmpty) {
      return _buildUploadedAttachment(
        attachment: uploadAttachment,
        remoteUrl: existingFileSrc,
      );
    }

    final temporaryCredentials = credentials.temporaryCredentials;
    if (temporaryCredentials == null) {
      throw const ThreadVideoUploadException('视频上传凭证缺失，暂时无法继续上传。');
    }

    await _putObjectToOss(
      credentials: temporaryCredentials,
      contentType: contentType,
      fileBytes: fileBytes,
    );
    final uploadStatusFileSrc = await _notifyUploadStatus(fileHash);
    final normalizedUploadStatusFileSrc = uploadStatusFileSrc?.trim();
    if (normalizedUploadStatusFileSrc != null &&
        normalizedUploadStatusFileSrc.isNotEmpty) {
      return _buildUploadedAttachment(
        attachment: uploadAttachment,
        remoteUrl: normalizedUploadStatusFileSrc,
      );
    }

    final refreshedConfig =
        _videoUploadConfigService.cachedConfig ?? initialConfig;
    final refreshedCredentials = await _requestCredentialsWithRefresh(
      config: refreshedConfig,
      fileHash: fileHash,
      extension: extension,
    );
    final refreshedFileSrc = refreshedCredentials.fileSrc?.trim();
    final resolvedRemoteUrl =
        (refreshedFileSrc != null && refreshedFileSrc.isNotEmpty)
        ? refreshedFileSrc
        : _buildHostedFileUrl(
            config: refreshedConfig,
            objectKey: temporaryCredentials.objectKey,
            fallbackRegion: temporaryCredentials.region,
            fallbackBucket: temporaryCredentials.bucket,
          );

    return _buildUploadedAttachment(
      attachment: uploadAttachment,
      remoteUrl: resolvedRemoteUrl,
    );
  }

  Future<ComposerAttachment> _resolveUploadAttachment(
    ComposerAttachment attachment,
  ) async {
    final localPath = attachment.localPath?.trim();
    if (localPath != null && localPath.isNotEmpty) {
      return attachment;
    }

    final pickedVideo = await _videoPickerService.pickVideo();
    if (pickedVideo == null) {
      throw const ThreadVideoUploadCanceledException('已取消选择视频。');
    }

    final pickedName = pickedVideo.name.trim();
    return attachment.copyWith(
      label: pickedName.isEmpty ? attachment.label : pickedName,
      localPath: pickedVideo.path,
      bytes: pickedVideo.bytes,
      duration: pickedVideo.duration,
      progress: 0.12,
      errorMessage: null,
    );
  }

  Future<_HssCredentialsPayload> _requestCredentialsWithRefresh({
    required VideoUploadConfig config,
    required String fileHash,
    required String extension,
  }) async {
    try {
      return await _requestCredentials(
        config: config,
        fileHash: fileHash,
        extension: extension,
      );
    } on _InvalidVideoUploadSignatureException {
      final refreshedConfig = await _videoUploadConfigService
          .refreshAfterInvalidSignature();
      return _requestCredentials(
        config: refreshedConfig,
        fileHash: fileHash,
        extension: extension,
      );
    }
  }

  Future<_HssCredentialsPayload> _requestCredentials({
    required VideoUploadConfig config,
    required String fileHash,
    required String extension,
  }) async {
    final timestamp = _clock().millisecondsSinceEpoch.toString();
    final queryParameters = <String, String>{
      'action': config.action,
      'appId': config.appId,
      'extension': extension,
      'fileHash': fileHash,
      'module': config.module,
      'path': config.path,
      'timestamp': timestamp,
      'hss_sign': _buildHssSign(
        action: config.action,
        appId: config.appId,
        extension: extension,
        fileHash: fileHash,
        module: config.module,
        path: config.path,
        timestamp: timestamp,
        sk: config.sk,
      ),
    };
    final request = http.Request(
      'GET',
      _credentialsUri.replace(queryParameters: queryParameters),
    );
    _applyAuthenticatedHeaders(
      request,
      referer: Uri.tryParse(config.sourcePageUrl),
    );
    final response = await _client.send(request);
    final responseBody = await response.stream.bytesToString();
    if (response.statusCode != 200) {
      throw ThreadVideoUploadException('视频上传凭证请求失败（${response.statusCode}）。');
    }

    final payload = _decodeJsonMap(
      responseBody,
      failureMessage: '视频上传凭证返回格式不正确。',
    );
    final code = payload['code']?.toString().trim() ?? '';
    if (code == '481') {
      throw const _InvalidVideoUploadSignatureException();
    }
    if (code != '0') {
      final message = payload['msg']?.toString().trim() ?? '视频上传凭证请求失败。';
      throw ThreadVideoUploadException(
        message.isEmpty ? '视频上传凭证请求失败。' : message,
      );
    }

    final data = payload['data'];
    if (data is! Map) {
      throw const ThreadVideoUploadException('视频上传凭证返回格式不正确。');
    }
    return _HssCredentialsPayload.fromJson(Map<String, dynamic>.from(data));
  }

  Future<void> _putObjectToOss({
    required _HssTemporaryCredentials credentials,
    required String contentType,
    required List<int> fileBytes,
  }) async {
    final requestTime = _clock().toUtc();
    final httpDate = io.HttpDate.format(requestTime);
    final canonicalHeaders =
        'x-oss-security-token:${credentials.securityToken}\n';
    final canonicalResource = '/${credentials.bucket}/${credentials.objectKey}';
    final stringToSign =
        'PUT\n\n$contentType\n$httpDate\n$canonicalHeaders$canonicalResource';
    final signature = base64.encode(
      Hmac(
        sha1,
        utf8.encode(credentials.secretKey),
      ).convert(utf8.encode(stringToSign)).bytes,
    );

    final request =
        http.Request(
            'PUT',
            Uri.parse(
              'https://${credentials.bucket}.${credentials.region}.aliyuncs.com',
            ).replace(path: credentials.objectKey),
          )
          ..headers.addAll(<String, String>{
            'accept': '*/*',
            'authorization': 'OSS ${credentials.accessKey}:$signature',
            'content-type': contentType,
            'date': httpDate,
            'x-oss-security-token': credentials.securityToken,
            'user-agent': ApiConfig.userAgent,
          })
          ..bodyBytes = fileBytes;

    final response = await _client.send(request);
    final responseBody = await response.stream.bytesToString();
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw ThreadVideoUploadException(
        '视频文件上传失败（${response.statusCode}）：${responseBody.trim()}',
      );
    }
  }

  Future<String?> _notifyUploadStatus(String fileHash) async {
    final request = http.Request('POST', _uploadStatusUri)
      ..headers['content-type'] = 'application/json;charset=UTF-8'
      ..body = jsonEncode(<String, String>{'fileHash': fileHash});
    _applyAuthenticatedHeaders(
      request,
      referer: Uri.parse(
        'https://bbs.hupu.com/newpost/${VideoUploadConfigService.defaultTopicId}',
      ),
      includeCsrfToken: false,
    );

    final response = await _client.send(request);
    final responseBody = await response.stream.bytesToString();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ThreadVideoUploadException(
        '视频上传状态更新失败（${response.statusCode}）：${responseBody.trim()}',
      );
    }

    final normalizedBody = responseBody.trim();
    if (normalizedBody.isEmpty) {
      return null;
    }

    final payload = _decodeJsonMap(
      normalizedBody,
      failureMessage: '视频上传状态更新返回格式不正确。',
    );
    final code = payload['code']?.toString().trim() ?? '';
    if (code.isNotEmpty && code != '0') {
      final message = payload['msg']?.toString().trim() ?? '视频上传状态更新失败。';
      throw ThreadVideoUploadException(
        message.isEmpty ? '视频上传状态更新失败。' : message,
      );
    }

    final data = payload['data'];
    if (data is! Map) {
      return null;
    }

    final fileSrc = data['fileSrc']?.toString().trim();
    if (fileSrc == null || fileSrc.isEmpty) {
      return null;
    }
    return fileSrc;
  }

  Future<ComposerAttachment> _buildUploadedAttachment({
    required ComposerAttachment attachment,
    required String remoteUrl,
  }) async {
    final normalizedRemoteUrl = remoteUrl.trim();
    final currentRemoteUrl = attachment.remoteUrl?.trim();
    final existingSignedRemoteUrl = currentRemoteUrl == normalizedRemoteUrl
        ? attachment.signedRemoteUrl?.trim()
        : null;
    final signedRemoteUrl =
        existingSignedRemoteUrl != null && existingSignedRemoteUrl.isNotEmpty
        ? existingSignedRemoteUrl
        : await _tryResolveSignedRemoteUrl(normalizedRemoteUrl);

    return attachment.copyWith(
      uploadState: ComposerUploadState.uploaded,
      remoteUrl: normalizedRemoteUrl,
      signedRemoteUrl: signedRemoteUrl,
      progress: 1,
      errorMessage: null,
    );
  }

  Future<String?> _tryResolveSignedRemoteUrl(String remoteUrl) async {
    final normalizedRemoteUrl = remoteUrl.trim();
    if (normalizedRemoteUrl.isEmpty) {
      return null;
    }

    final remoteUri = Uri.tryParse(normalizedRemoteUrl);
    if (remoteUri == null) {
      return null;
    }

    if (remoteUri.queryParameters.containsKey('auth_key')) {
      return normalizedRemoteUrl;
    }

    try {
      final request = http.Request(
        'GET',
        _videoAuthUri.replace(
          queryParameters: <String, String>{
            'url': normalizedRemoteUrl,
            'h5Nosign': '1',
            'scene': 'pcpreview',
          },
        ),
      );
      _applyAuthenticatedHeaders(
        request,
        referer: Uri.parse(
          'https://bbs.hupu.com/newpost/${VideoUploadConfigService.defaultTopicId}',
        ),
        includeCsrfToken: true,
      );

      final response = await _client.send(request);
      final responseBody = await response.stream.bytesToString();
      if (response.statusCode != 200) {
        return null;
      }

      final payload = _decodeJsonMap(
        responseBody,
        failureMessage: '视频鉴权返回格式不正确。',
      );
      final code = payload['code']?.toString().trim() ?? '';
      if (code != '1') {
        return null;
      }

      final data = payload['data'];
      if (data is! Map) {
        return null;
      }

      final signedRemoteUrl = data['src']?.toString().trim();
      if (signedRemoteUrl == null || signedRemoteUrl.isEmpty) {
        return null;
      }
      return signedRemoteUrl;
    } catch (_) {
      // video/auth is an optional enrichment step and should not block upload.
      return null;
    }
  }

  void _applyAuthenticatedHeaders(
    http.BaseRequest request, {
    Uri? referer,
    bool includeCsrfToken = false,
  }) {
    request.headers['accept'] = 'application/json, text/plain, */*';
    request.headers['user-agent'] = ApiConfig.userAgent;

    final cookieHeader = _authSessionManager
        .getCookieHeaderForUriSync(request.url)
        .trim();
    if (cookieHeader.isEmpty) {
      throw const ThreadVideoUploadException('当前登录态缺少视频上传所需 Cookie。');
    }

    request.headers['cookie'] = cookieHeader;
    if (referer != null) {
      request.headers['referer'] = referer.toString();
    }

    if (!includeCsrfToken) {
      return;
    }

    final csrfToken = _extractCookieValueFromHeader(cookieHeader, 'csrfToken');
    if (csrfToken == null || csrfToken.isEmpty) {
      return;
    }
    request.headers['x-csrf-token'] = csrfToken;
  }

  Map<String, dynamic> _decodeJsonMap(
    String source, {
    required String failureMessage,
  }) {
    try {
      final decoded = jsonDecode(source);
      if (decoded is! Map<String, dynamic>) {
        throw ThreadVideoUploadException(failureMessage);
      }
      return decoded;
    } on FormatException {
      throw ThreadVideoUploadException(failureMessage);
    }
  }

  String _buildHssSign({
    required String action,
    required String appId,
    required String extension,
    required String fileHash,
    required String module,
    required String path,
    required String timestamp,
    required String sk,
  }) {
    final params = <String, String>{
      'action': action,
      'appId': appId,
      'extension': extension,
      'fileHash': fileHash,
      'module': module,
      'path': path,
      'timestamp': timestamp,
    };
    final canonicalText = (params.keys.toList()..sort())
        .map((key) => '$key=${params[key]}')
        .join('&');
    final digest = Hmac(
      sha1,
      utf8.encode(sk),
    ).convert(utf8.encode(canonicalText));
    return base64
        .encode(digest.bytes)
        .replaceAll('+', '-')
        .replaceAll('/', '_');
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

    return 'reply-video.mp4';
  }

  String _resolveVideoExtension(String fileName) {
    final normalizedName = fileName.trim();
    final separatorIndex = normalizedName.lastIndexOf('.');
    if (separatorIndex < 0 || separatorIndex == normalizedName.length - 1) {
      return 'mp4';
    }
    return normalizedName.substring(separatorIndex + 1).toLowerCase();
  }

  String _resolveVideoContentType(String extension) {
    return switch (extension.trim().toLowerCase()) {
      'mov' => 'video/quicktime',
      'webm' => 'video/webm',
      'avi' => 'video/x-msvideo',
      'mkv' => 'video/x-matroska',
      _ => 'video/mp4',
    };
  }

  String _buildHostedFileUrl({
    required VideoUploadConfig config,
    required String objectKey,
    required String fallbackRegion,
    required String fallbackBucket,
  }) {
    final host = config.host?.trim();
    final normalizedObjectKey = objectKey.trim();
    if (host != null && host.isNotEmpty && normalizedObjectKey.isNotEmpty) {
      return 'https://$host/$normalizedObjectKey';
    }

    return Uri.parse(
      'https://$fallbackBucket.$fallbackRegion.aliyuncs.com',
    ).replace(path: normalizedObjectKey).toString();
  }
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

class _InvalidVideoUploadSignatureException extends ThreadVideoUploadException {
  const _InvalidVideoUploadSignatureException() : super('视频上传签名失效。');
}

class _HssCredentialsPayload {
  final String? fileSrc;
  final _HssTemporaryCredentials? temporaryCredentials;

  const _HssCredentialsPayload({
    required this.fileSrc,
    required this.temporaryCredentials,
  });

  factory _HssCredentialsPayload.fromJson(Map<String, dynamic> json) {
    final fileSrc = json['fileSrc']?.toString().trim();
    final accessKey = json['accessKey']?.toString().trim() ?? '';
    final secretKey = json['secretKey']?.toString().trim() ?? '';
    final securityToken = json['token']?.toString().trim() ?? '';
    final bucket = json['bucket']?.toString().trim() ?? '';
    final region = json['region']?.toString().trim() ?? '';
    final objectKey = json['objectKey']?.toString().trim() ?? '';

    final temporaryCredentials =
        accessKey.isNotEmpty &&
            secretKey.isNotEmpty &&
            securityToken.isNotEmpty &&
            bucket.isNotEmpty &&
            region.isNotEmpty &&
            objectKey.isNotEmpty
        ? _HssTemporaryCredentials(
            accessKey: accessKey,
            secretKey: secretKey,
            securityToken: securityToken,
            bucket: bucket,
            region: region,
            objectKey: objectKey,
          )
        : null;

    return _HssCredentialsPayload(
      fileSrc: fileSrc == null || fileSrc.isEmpty ? null : fileSrc,
      temporaryCredentials: temporaryCredentials,
    );
  }
}

class _HssTemporaryCredentials {
  final String accessKey;
  final String secretKey;
  final String securityToken;
  final String bucket;
  final String region;
  final String objectKey;

  const _HssTemporaryCredentials({
    required this.accessKey,
    required this.secretKey,
    required this.securityToken,
    required this.bucket,
    required this.region,
    required this.objectKey,
  });
}
