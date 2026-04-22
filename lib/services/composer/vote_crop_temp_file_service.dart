import 'dart:io';

import 'package:path_provider/path_provider.dart';

class VoteCropTempFileService {
  static const String directoryName = 'vote-crop';
  static const String filePrefix = 'vote-crop-';

  const VoteCropTempFileService();

  bool isManagedCropPath(String? path) {
    final normalizedPath = _normalizePath(path);
    if (normalizedPath == null) {
      return false;
    }

    final segments = normalizedPath.split('/');
    if (segments.length < 2) {
      return false;
    }

    final fileName = segments.last;
    final parentName = segments[segments.length - 2];
    return parentName == directoryName && fileName.startsWith(filePrefix);
  }

  Future<File> createTempCropFile({String extension = 'png'}) async {
    final directory = await _ensureCropDirectory();
    final normalizedExtension = extension.trim().replaceAll('.', '');
    final fileName =
        '$filePrefix${DateTime.now().microsecondsSinceEpoch}.$normalizedExtension';
    return File('${directory.path}${Platform.pathSeparator}$fileName');
  }

  Future<void> deleteFile(String? path) async {
    final normalizedPath = path?.trim();
    if (normalizedPath == null ||
        normalizedPath.isEmpty ||
        !isManagedCropPath(normalizedPath)) {
      return;
    }

    try {
      final file = File(normalizedPath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore cleanup failures for temp files.
    }
  }

  Future<void> deleteFiles(Iterable<String> paths) async {
    final uniquePaths = <String>{};
    for (final path in paths) {
      final normalizedPath = path.trim();
      if (normalizedPath.isNotEmpty) {
        uniquePaths.add(normalizedPath);
      }
    }

    for (final path in uniquePaths) {
      await deleteFile(path);
    }
  }

  Future<void> cleanupExpiredFiles({
    Duration maxAge = const Duration(days: 3),
    DateTime? now,
  }) async {
    try {
      final directory = await _ensureCropDirectory();
      if (!await directory.exists()) {
        return;
      }

      final deleteBefore = (now ?? DateTime.now()).subtract(maxAge);
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File || !isManagedCropPath(entity.path)) {
          continue;
        }

        try {
          final stat = await entity.stat();
          if (stat.modified.isBefore(deleteBefore)) {
            await entity.delete();
          }
        } catch (_) {
          // Ignore individual temp file cleanup failures.
        }
      }
    } catch (_) {
      // Ignore best-effort startup cleanup failures.
    }
  }

  Future<Directory> _ensureCropDirectory() async {
    Directory baseDirectory;
    try {
      baseDirectory = await getApplicationCacheDirectory();
    } catch (_) {
      baseDirectory = await getTemporaryDirectory();
    }

    final cropDirectory = Directory(
      '${baseDirectory.path}${Platform.pathSeparator}$directoryName',
    );
    if (!await cropDirectory.exists()) {
      await cropDirectory.create(recursive: true);
    }
    return cropDirectory;
  }

  String? _normalizePath(String? path) {
    final normalizedPath = path?.trim();
    if (normalizedPath == null || normalizedPath.isEmpty) {
      return null;
    }
    return normalizedPath.replaceAll('\\', '/');
  }
}
