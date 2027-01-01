import 'dart:async';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:super_clipboard/super_clipboard.dart';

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

typedef ComposerClipboardReaderProvider = Future<ClipboardReader?> Function();
typedef ComposerTemporaryDirectoryProvider = Future<io.Directory> Function();

class PlatformComposerClipboardImageService
    implements ComposerClipboardImageService {
  static const List<(FileFormat, String)> _imageFormats = [
    (Formats.png, 'png'),
    (Formats.jpeg, 'jpg'),
    (Formats.gif, 'gif'),
    (Formats.webp, 'webp'),
    (Formats.bmp, 'bmp'),
  ];

  final ComposerClipboardReaderProvider _clipboardReaderProvider;
  final ComposerTemporaryDirectoryProvider _temporaryDirectoryProvider;

  const PlatformComposerClipboardImageService({
    ComposerClipboardReaderProvider clipboardReaderProvider =
        _readSystemClipboard,
    ComposerTemporaryDirectoryProvider temporaryDirectoryProvider =
        getTemporaryDirectory,
  }) : _clipboardReaderProvider = clipboardReaderProvider,
       _temporaryDirectoryProvider = temporaryDirectoryProvider;

  static Future<ClipboardReader?> _readSystemClipboard() async {
    return SystemClipboard.instance?.read();
  }

  @override
  Future<PickedComposerImage?> getClipboardImage() async {
    try {
      final reader = await _clipboardReaderProvider();
      if (reader == null) {
        return null;
      }

      final suggestedName = await reader.getSuggestedName();
      for (final (format, extension) in _imageFormats) {
        if (!reader.canProvide(format)) {
          continue;
        }
        final image = await _readClipboardFile(
          reader,
          format,
          suggestedName: suggestedName,
        );
        if (image == null || image.bytes.isEmpty) {
          continue;
        }
        return _writeClipboardImageBytes(
          image.bytes,
          extension: extension,
          name: image.name,
        );
      }

      return _readCopiedImageFile(reader);
    } catch (error) {
      throw ComposerClipboardImageException('读取剪贴板图片失败：$error');
    }
  }

  Future<_ClipboardImageData?> _readClipboardFile(
    ClipboardReader reader,
    FileFormat format, {
    required String? suggestedName,
  }) {
    final completer = Completer<_ClipboardImageData?>();
    final progress = reader.getFile(
      format,
      (file) async {
        try {
          final bytes = await file.readAll();
          if (!completer.isCompleted) {
            completer.complete(
              _ClipboardImageData(
                bytes: bytes,
                name: file.fileName ?? suggestedName,
              ),
            );
          }
        } catch (error, stackTrace) {
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
        }
      },
      onError: (error) {
        if (!completer.isCompleted) {
          completer.completeError(error);
        }
      },
    );
    if (progress == null) {
      return Future.value(null);
    }
    return completer.future;
  }

  Future<PickedComposerImage?> _readCopiedImageFile(
    ClipboardReader reader,
  ) async {
    for (final item in reader.items) {
      if (!item.canProvide(Formats.fileUri)) {
        continue;
      }
      final uri = await item.readValue(Formats.fileUri);
      if (uri == null || !uri.isScheme('file')) {
        continue;
      }

      final path = uri.toFilePath(windows: io.Platform.isWindows);
      final extension = _imageExtension(path);
      if (extension == null) {
        continue;
      }
      final file = io.File(path);
      if (!await file.exists()) {
        continue;
      }
      return PickedComposerImage(
        path: file.path,
        name: _fileNameFromPath(file.path),
        bytes: await file.length(),
      );
    }
    return null;
  }

  Future<PickedComposerImage> _writeClipboardImageBytes(
    Uint8List bytes, {
    required String extension,
    String? name,
  }) async {
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final directory = await _temporaryDirectoryProvider();
    final file = io.File(
      '${directory.path}${io.Platform.pathSeparator}'
      'bluefish_composer_clipboard_$timestamp.$extension',
    );
    await file.writeAsBytes(bytes, flush: true);

    return PickedComposerImage(
      path: file.path,
      name: _imageFileName(name, extension, timestamp),
      bytes: bytes.length,
    );
  }

  String _fileNameFromPath(String path) {
    final parts = path.split(RegExp(r'[\\/]'));
    final name = parts.isEmpty ? path : parts.last;
    return name.trim().isEmpty ? 'clipboard-image' : name;
  }

  String _imageFileName(
    String? suggestedName,
    String extension,
    int timestamp,
  ) {
    final fileName = suggestedName == null
        ? ''
        : _fileNameFromPath(suggestedName).trim();
    if (fileName.isEmpty) {
      return 'clipboard-image-$timestamp.$extension';
    }

    final dot = fileName.lastIndexOf('.');
    final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
    return '$stem.$extension';
  }

  String? _imageExtension(String path) {
    final fileName = _fileNameFromPath(path).toLowerCase();
    for (final (_, extension) in _imageFormats) {
      if (fileName.endsWith('.$extension')) {
        return extension;
      }
    }
    if (fileName.endsWith('.jpeg')) {
      return 'jpg';
    }
    return null;
  }
}

class _ClipboardImageData {
  final Uint8List bytes;
  final String? name;

  const _ClipboardImageData({required this.bytes, required this.name});
}
