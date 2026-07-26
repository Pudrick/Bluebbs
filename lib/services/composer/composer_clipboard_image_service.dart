import 'dart:io' as io;

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'composer_image_picker_service.dart';

class ComposerClipboardImageException implements Exception {
  final String message;

  const ComposerClipboardImageException(this.message);

  @override
  String toString() => message;
}

abstract class ComposerClipboardImageService {
  Future<PickedComposerImage?> getClipboardImage();
}

class PlatformComposerClipboardImageService
    implements ComposerClipboardImageService {
  static const MethodChannel _channel = MethodChannel(
    'bluefish/composer_clipboard',
  );

  const PlatformComposerClipboardImageService();

  @override
  Future<PickedComposerImage?> getClipboardImage() async {
    Object? rawResult;
    try {
      rawResult = await _channel.invokeMethod<Object?>('getImage');
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      throw ComposerClipboardImageException(
        error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : '读取剪贴板图片失败。',
      );
    }

    if (rawResult is! Map) {
      return null;
    }

    final path = _normalizeString(rawResult['path']);
    if (path != null) {
      return _pickedImageFromPath(path, rawResult['name']);
    }

    final bytes = rawResult['bytes'];
    if (bytes is! Uint8List || bytes.isEmpty) {
      return null;
    }

    return _writeClipboardImageBytes(
      bytes,
      extension: _normalizeExtension(rawResult['extension']),
      name: rawResult['name'],
    );
  }

  Future<PickedComposerImage> _writeClipboardImageBytes(
    Uint8List bytes, {
    required String extension,
    Object? name,
  }) async {
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final directory = await getTemporaryDirectory();
    final file = io.File(
      '${directory.path}${io.Platform.pathSeparator}'
      'bluefish_composer_clipboard_$timestamp.$extension',
    );
    await file.writeAsBytes(bytes, flush: true);

    return PickedComposerImage(
      path: file.path,
      name: _normalizeString(name) ?? 'clipboard-image-$timestamp.$extension',
      bytes: bytes.length,
    );
  }

  Future<PickedComposerImage> _pickedImageFromPath(
    String path,
    Object? name,
  ) async {
    int? bytes;
    try {
      bytes = await io.File(path).length();
    } catch (_) {
      bytes = null;
    }

    return PickedComposerImage(
      path: path,
      name: _normalizeString(name) ?? _fileNameFromPath(path),
      bytes: bytes,
    );
  }

  String _fileNameFromPath(String path) {
    final parts = path.split(RegExp(r'[\\/]'));
    final name = parts.isEmpty ? path : parts.last;
    return name.trim().isEmpty ? 'clipboard-image' : name;
  }

  String? _normalizeString(Object? value) {
    if (value is! String) {
      return null;
    }
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  String _normalizeExtension(Object? value) {
    final rawExtension = value is String ? value.trim().toLowerCase() : '';
    final extension = rawExtension.startsWith('.')
        ? rawExtension.substring(1)
        : rawExtension;
    if (RegExp(r'^[a-z0-9]{1,8}$').hasMatch(extension)) {
      return extension;
    }
    return 'png';
  }
}
