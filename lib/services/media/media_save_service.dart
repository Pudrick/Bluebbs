import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

enum SavedMediaType { image, video }

const String androidImageRelativeDirectory = 'Pictures/BlueFish';
const String androidVideoRelativeDirectory = 'Movies/BlueFish';

class SavedMediaFile {
  final SavedMediaType type;
  final String path;
  final String fileName;

  const SavedMediaFile({
    required this.type,
    required this.path,
    required this.fileName,
  });
}

class MediaSaveException implements Exception {
  final String message;

  const MediaSaveException(this.message);

  @override
  String toString() => message;
}

abstract interface class AndroidMediaStoreSaveDelegate {
  Future<SavedMediaFile> saveMedia({
    required SavedMediaType type,
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  });
}

String describeMediaSaveDestination({
  required SavedMediaType type,
  String? preferredDirectoryPath,
}) {
  if (Platform.isAndroid) {
    return switch (type) {
      SavedMediaType.image => androidImageRelativeDirectory,
      SavedMediaType.video => androidVideoRelativeDirectory,
    };
  }

  final normalizedPreferredDirectoryPath = preferredDirectoryPath?.trim();
  if (normalizedPreferredDirectoryPath == null ||
      normalizedPreferredDirectoryPath.isEmpty) {
    return '默认下载目录';
  }

  return normalizedPreferredDirectoryPath;
}

class MediaSaveService {
  final http.Client _client;
  final AndroidMediaStoreSaveDelegate _androidMediaStoreSaveDelegate;
  final bool Function()? _isAndroidOverride;

  MediaSaveService({
    required http.Client client,
    AndroidMediaStoreSaveDelegate? androidMediaStoreSaveDelegate,
    bool Function()? isAndroidOverride,
  }) : _client = client,
       _androidMediaStoreSaveDelegate =
           androidMediaStoreSaveDelegate ??
           const _MethodChannelAndroidMediaStoreSaveDelegate(),
       _isAndroidOverride = isAndroidOverride;

  Future<SavedMediaFile> saveImage({
    required String url,
    String? preferredDirectoryPath,
  }) {
    return _saveNetworkMedia(
      type: SavedMediaType.image,
      url: url,
      preferredDirectoryPath: preferredDirectoryPath,
    );
  }

  Future<SavedMediaFile> saveVideo({
    required String url,
    String? preferredDirectoryPath,
  }) {
    return _saveNetworkMedia(
      type: SavedMediaType.video,
      url: url,
      preferredDirectoryPath: preferredDirectoryPath,
    );
  }

  Future<SavedMediaFile> _saveNetworkMedia({
    required SavedMediaType type,
    required String url,
    String? preferredDirectoryPath,
  }) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || (!uri.hasScheme && uri.scheme.isEmpty)) {
      throw const MediaSaveException('媒体地址无效，无法保存。');
    }

    final downloadUri = _resolveDownloadUri(uri, type: type);
    final metadataUri = _isGifImageUri(downloadUri) ? downloadUri : uri;

    http.StreamedResponse response;
    try {
      response = await _client.send(
        _buildDownloadRequest(uri: downloadUri, originalUri: uri, type: type),
      );
    } on Exception {
      throw const MediaSaveException('下载媒体失败，请稍后重试。');
    }

    if (response.statusCode != HttpStatus.ok) {
      throw MediaSaveException('下载媒体失败（HTTP ${response.statusCode}）。');
    }

    final contentType = response.headers[HttpHeaders.contentTypeHeader];
    final originalFileName = _resolveOriginalFileName(metadataUri);
    final extension = _resolveFileExtension(
      originalFileName: originalFileName,
      contentType: contentType,
      type: type,
    );
    final fileName = _sanitizeFileName(
      originalFileName ?? '${DateTime.now().millisecondsSinceEpoch}$extension',
      fallbackExtension: extension,
    );

    if (_isAndroid()) {
      return _saveAndroidMedia(
        type: type,
        response: response,
        fileName: fileName,
        contentType: contentType,
      );
    }

    final directory = await _resolveTargetDirectory(
      preferredDirectoryPath: preferredDirectoryPath,
    );
    final file = await _resolveUniqueFile(directory, fileName);

    IOSink? sink;
    try {
      sink = file.openWrite();
      await response.stream.pipe(sink);
      sink = null;
    } on Exception {
      await sink?.close();
      if (await file.exists()) {
        await file.delete();
      }
      throw const MediaSaveException('保存媒体到本地失败。');
    }

    return SavedMediaFile(type: type, path: file.path, fileName: fileName);
  }

  http.Request _buildDownloadRequest({
    required Uri uri,
    required Uri originalUri,
    required SavedMediaType type,
  }) {
    final request = http.Request('GET', uri);
    if (type == SavedMediaType.image && _looksLikeGifImage(originalUri)) {
      request.headers[HttpHeaders.acceptHeader] =
          'image/gif,image/*;q=0.8,*/*;q=0.5';
    }
    return request;
  }

  Uri _resolveDownloadUri(Uri uri, {required SavedMediaType type}) {
    if (type != SavedMediaType.image || !_looksLikeGifImage(uri)) {
      return uri;
    }

    return _stripGifLinkDecorations(uri) ??
        _stripGifPreviewTransformQuery(uri) ??
        uri;
  }

  bool _looksLikeGifImage(Uri uri) {
    return _gifExtensionEndIndex(Uri.decodeComponent(uri.path)) != null;
  }

  bool _isGifImageUri(Uri uri) {
    final path = Uri.decodeComponent(uri.path);
    final gifEndIndex = _gifExtensionEndIndex(path);
    return gifEndIndex != null && gifEndIndex == path.length;
  }

  Uri? _stripGifLinkDecorations(Uri uri) {
    final path = Uri.decodeComponent(uri.path);
    final gifEndIndex = _gifExtensionEndIndex(path);
    if (gifEndIndex == null) {
      return null;
    }

    final cleanedPath = path.substring(0, gifEndIndex);
    if (cleanedPath == path && !uri.hasQuery && !uri.hasFragment) {
      return null;
    }

    return _rebuildUriWithoutQueryOrFragment(uri, path: cleanedPath);
  }

  Uri? _rebuildUriWithoutQueryOrFragment(Uri uri, {required String path}) {
    final encodedPath = Uri(path: path).toString();
    final rebuiltUri = uri.hasAuthority
        ? '${uri.scheme}://${uri.authority}$encodedPath'
        : uri.hasScheme
        ? '${uri.scheme}:$encodedPath'
        : encodedPath;

    return Uri.tryParse(rebuiltUri);
  }

  int? _gifExtensionEndIndex(String path) {
    final normalizedPath = path.toLowerCase();
    var searchStart = 0;

    while (searchStart < normalizedPath.length) {
      final gifStartIndex = normalizedPath.indexOf('.gif', searchStart);
      if (gifStartIndex < 0) {
        return null;
      }

      final gifEndIndex = gifStartIndex + '.gif'.length;
      if (_isGifSuffixBoundary(normalizedPath, gifEndIndex)) {
        return gifEndIndex;
      }

      searchStart = gifEndIndex;
    }

    return null;
  }

  bool _isGifSuffixBoundary(String path, int index) {
    if (index >= path.length) {
      return true;
    }

    final codeUnit = path.codeUnitAt(index);
    final isAsciiLetter =
        codeUnit >= 'a'.codeUnitAt(0) && codeUnit <= 'z'.codeUnitAt(0);
    final isAsciiDigit =
        codeUnit >= '0'.codeUnitAt(0) && codeUnit <= '9'.codeUnitAt(0);

    return !isAsciiLetter && !isAsciiDigit;
  }

  Uri? _stripGifPreviewTransformQuery(Uri uri) {
    if (!uri.hasQuery || uri.query.isEmpty) {
      return null;
    }

    final retainedEntries = <MapEntry<String, String>>[];
    var removedTransform = false;

    for (final entry in uri.queryParametersAll.entries) {
      if (_isGifPreviewTransformQuery(entry.key, entry.value)) {
        removedTransform = true;
        continue;
      }

      for (final value in entry.value) {
        retainedEntries.add(MapEntry(entry.key, value));
      }
    }

    if (!removedTransform) {
      return null;
    }

    if (retainedEntries.isEmpty) {
      return _rebuildUriWithoutQueryOrFragment(
        uri,
        path: Uri.decodeComponent(uri.path),
      );
    }

    final nextQuery = retainedEntries
        .map(
          (entry) =>
              '${Uri.encodeQueryComponent(entry.key)}='
              '${Uri.encodeQueryComponent(entry.value)}',
        )
        .join('&');
    return uri.replace(query: nextQuery);
  }

  bool _isGifPreviewTransformQuery(String key, List<String> values) {
    final normalizedKey = key.trim().toLowerCase();
    if (normalizedKey == 'x-oss-process') {
      return true;
    }

    if (_containsWebpTransformMarker(normalizedKey)) {
      return true;
    }

    return values.any(_containsWebpTransformMarker);
  }

  bool _containsWebpTransformMarker(String value) {
    final normalizedValue = value.trim().toLowerCase();
    return normalizedValue.contains('format,webp') ||
        normalizedValue.contains('format/webp') ||
        normalizedValue.contains('format=webp') ||
        normalizedValue.contains('image/format,webp') ||
        normalizedValue.contains('image/format/webp') ||
        normalizedValue.startsWith('imagemogr2/') ||
        normalizedValue.startsWith('imageview2/');
  }

  Future<SavedMediaFile> _saveAndroidMedia({
    required SavedMediaType type,
    required http.StreamedResponse response,
    required String fileName,
    required String? contentType,
  }) async {
    Uint8List bytes;
    try {
      bytes = await response.stream.toBytes();
    } on Exception {
      throw const MediaSaveException('下载媒体失败，请稍后重试。');
    }

    final resolvedMetadata = _resolveAndroidMediaMetadata(
      fileName: fileName,
      contentType: contentType,
      type: type,
      bytes: bytes,
    );

    try {
      return await _androidMediaStoreSaveDelegate.saveMedia(
        type: type,
        fileName: resolvedMetadata.fileName,
        mimeType: resolvedMetadata.mimeType,
        bytes: bytes,
      );
    } on PlatformException catch (error) {
      throw MediaSaveException(error.message ?? '保存媒体到系统媒体库失败。');
    } on Exception {
      throw const MediaSaveException('保存媒体到系统媒体库失败。');
    }
  }

  Future<Directory> _resolveTargetDirectory({
    required String? preferredDirectoryPath,
  }) async {
    final normalizedPreferredDirectoryPath = preferredDirectoryPath?.trim();
    final targetDirectory =
        normalizedPreferredDirectoryPath != null &&
            normalizedPreferredDirectoryPath.isNotEmpty
        ? Directory(normalizedPreferredDirectoryPath)
        : _resolveDefaultDirectory();

    try {
      await targetDirectory.create(recursive: true);
    } on FileSystemException {
      throw MediaSaveException(
        normalizedPreferredDirectoryPath != null &&
                normalizedPreferredDirectoryPath.isNotEmpty
            ? '无法访问保存目录：$normalizedPreferredDirectoryPath'
            : '无法访问默认保存目录。',
      );
    }

    return targetDirectory;
  }

  Directory _resolveDefaultDirectory() {
    if (Platform.isWindows) {
      final userProfile = Platform.environment['USERPROFILE'];
      if (userProfile != null && userProfile.isNotEmpty) {
        return Directory('$userProfile\\Downloads');
      }
    }

    if (Platform.isMacOS || Platform.isLinux) {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        return Directory('$home${Platform.pathSeparator}Downloads');
      }
    }

    if (Platform.isAndroid) {
      return Directory('/storage/emulated/0/Download');
    }

    if (Platform.isIOS) {
      return Directory('${Platform.environment['HOME'] ?? '.'}/Documents');
    }

    return Directory.current;
  }

  String? _resolveOriginalFileName(Uri uri) {
    if (uri.pathSegments.isEmpty) {
      return null;
    }

    final lastSegment = uri.pathSegments.last.trim();
    if (lastSegment.isEmpty) {
      return null;
    }

    final decodedFileName = Uri.decodeComponent(lastSegment);
    return _extractExtension(decodedFileName) != null ? decodedFileName : null;
  }

  String _resolveFileExtension({
    required String? originalFileName,
    required String? contentType,
    required SavedMediaType type,
  }) {
    final originalExtension = _extractExtension(originalFileName);
    if (originalExtension != null) {
      return originalExtension;
    }

    final extensionFromContentType = _fileExtensionForMimeType(contentType);
    if (extensionFromContentType != null) {
      return extensionFromContentType;
    }

    return switch (type) {
      SavedMediaType.image => '.jpg',
      SavedMediaType.video => '.mp4',
    };
  }

  ({String fileName, String mimeType}) _resolveAndroidMediaMetadata({
    required String fileName,
    required String? contentType,
    required SavedMediaType type,
    required Uint8List bytes,
  }) {
    final detectedMimeType = _detectMimeTypeFromBytes(bytes);
    final resolvedMimeType =
        detectedMimeType ??
        _resolveMimeType(
          fileName: fileName,
          contentType: contentType,
          type: type,
        );
    final resolvedExtension = _fileExtensionForMimeType(resolvedMimeType);
    final resolvedFileName = resolvedExtension == null
        ? fileName
        : _replaceFileExtension(fileName, resolvedExtension);

    return (fileName: resolvedFileName, mimeType: resolvedMimeType);
  }

  String _resolveMimeType({
    required String fileName,
    required String? contentType,
    required SavedMediaType type,
  }) {
    final normalizedContentType = contentType?.split(';').first.trim();
    if (normalizedContentType != null && normalizedContentType.isNotEmpty) {
      return normalizedContentType;
    }

    final mimeTypeFromExtension = _mimeTypeForExtension(
      _extractExtension(fileName),
    );
    if (mimeTypeFromExtension != null) {
      return mimeTypeFromExtension;
    }

    return switch (type) {
      SavedMediaType.image => 'image/jpeg',
      SavedMediaType.video => 'video/mp4',
    };
  }

  String? _extractExtension(String? fileName) {
    if (fileName == null || fileName.isEmpty) {
      return null;
    }

    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex <= 0 || dotIndex == fileName.length - 1) {
      return null;
    }

    return fileName.substring(dotIndex);
  }

  String? _fileExtensionForMimeType(String? contentType) {
    final normalizedContentType = contentType?.split(';').first.trim();
    if (normalizedContentType == null || normalizedContentType.isEmpty) {
      return null;
    }

    return switch (normalizedContentType.toLowerCase()) {
      'image/jpeg' => '.jpg',
      'image/png' => '.png',
      'image/webp' => '.webp',
      'image/gif' => '.gif',
      'image/bmp' => '.bmp',
      'image/heic' => '.heic',
      'video/mp4' => '.mp4',
      'video/quicktime' => '.mov',
      'video/webm' => '.webm',
      'video/x-msvideo' => '.avi',
      'video/x-matroska' => '.mkv',
      'application/vnd.apple.mpegurl' => '.m3u8',
      _ => null,
    };
  }

  String? _mimeTypeForExtension(String? extension) {
    final normalizedExtension = extension?.toLowerCase();
    return switch (normalizedExtension) {
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      '.gif' => 'image/gif',
      '.bmp' => 'image/bmp',
      '.heic' => 'image/heic',
      '.mp4' => 'video/mp4',
      '.mov' => 'video/quicktime',
      '.webm' => 'video/webm',
      '.avi' => 'video/x-msvideo',
      '.mkv' => 'video/x-matroska',
      '.m3u8' => 'application/vnd.apple.mpegurl',
      _ => null,
    };
  }

  String _replaceFileExtension(String fileName, String desiredExtension) {
    final currentExtension = _extractExtension(fileName);
    if (currentExtension == null) {
      return '$fileName$desiredExtension';
    }
    if (currentExtension.toLowerCase() == desiredExtension.toLowerCase()) {
      return fileName;
    }

    return fileName.substring(0, fileName.length - currentExtension.length) +
        desiredExtension;
  }

  String? _detectMimeTypeFromBytes(Uint8List bytes) {
    if (_startsWithBytes(bytes, const <int>[0x47, 0x49, 0x46, 0x38]) &&
        bytes.length >= 6 &&
        (bytes[4] == 0x37 || bytes[4] == 0x39) &&
        bytes[5] == 0x61) {
      return 'image/gif';
    }

    if (_startsWithBytes(bytes, const <int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
    ])) {
      return 'image/png';
    }

    if (_startsWithBytes(bytes, const <int>[0xFF, 0xD8, 0xFF])) {
      return 'image/jpeg';
    }

    if (_matchesAscii(bytes: bytes, offset: 0, value: 'RIFF') &&
        _matchesAscii(bytes: bytes, offset: 8, value: 'WEBP')) {
      return 'image/webp';
    }

    if (_startsWithBytes(bytes, const <int>[0x42, 0x4D])) {
      return 'image/bmp';
    }

    return null;
  }

  bool _startsWithBytes(Uint8List bytes, List<int> signature) {
    if (bytes.length < signature.length) {
      return false;
    }

    for (var index = 0; index < signature.length; index += 1) {
      if (bytes[index] != signature[index]) {
        return false;
      }
    }

    return true;
  }

  bool _matchesAscii({
    required Uint8List bytes,
    required int offset,
    required String value,
  }) {
    if (offset < 0 || bytes.length < offset + value.length) {
      return false;
    }

    for (var index = 0; index < value.length; index += 1) {
      if (bytes[offset + index] != value.codeUnitAt(index)) {
        return false;
      }
    }

    return true;
  }

  String _sanitizeFileName(
    String fileName, {
    required String fallbackExtension,
  }) {
    final normalized = fileName.trim().replaceAll(
      RegExp(r'[<>:"/\\|?*\x00-\x1F]'),
      '_',
    );
    if (normalized.isEmpty || normalized == '.' || normalized == '..') {
      return '${DateTime.now().millisecondsSinceEpoch}$fallbackExtension';
    }

    final hasExtension = _extractExtension(normalized) != null;
    return hasExtension ? normalized : '$normalized$fallbackExtension';
  }

  Future<File> _resolveUniqueFile(Directory directory, String fileName) async {
    final extension = _extractExtension(fileName) ?? '';
    final baseName = extension.isEmpty
        ? fileName
        : fileName.substring(0, fileName.length - extension.length);
    var candidate = File('${directory.path}${Platform.pathSeparator}$fileName');
    var suffix = 1;
    while (await candidate.exists()) {
      candidate = File(
        '${directory.path}${Platform.pathSeparator}${baseName}_$suffix$extension',
      );
      suffix += 1;
    }
    return candidate;
  }

  bool _isAndroid() => _isAndroidOverride?.call() ?? Platform.isAndroid;
}

class _MethodChannelAndroidMediaStoreSaveDelegate
    implements AndroidMediaStoreSaveDelegate {
  static const MethodChannel _channel = MethodChannel('bluefish/media_save');

  const _MethodChannelAndroidMediaStoreSaveDelegate();

  @override
  Future<SavedMediaFile> saveMedia({
    required SavedMediaType type,
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    final result = await _channel.invokeMapMethod<String, Object?>(
      'saveMediaToGallery',
      <String, Object?>{
        'mediaType': type.name,
        'fileName': fileName,
        'mimeType': mimeType,
        'bytes': bytes,
      },
    );
    if (result == null) {
      throw PlatformException(code: 'empty_result', message: '系统媒体库未返回保存结果。');
    }

    final savedPath =
        result['path'] as String? ??
        switch (type) {
          SavedMediaType.image => '$androidImageRelativeDirectory/$fileName',
          SavedMediaType.video => '$androidVideoRelativeDirectory/$fileName',
        };
    final savedFileName = result['fileName'] as String? ?? fileName;

    return SavedMediaFile(type: type, path: savedPath, fileName: savedFileName);
  }
}
