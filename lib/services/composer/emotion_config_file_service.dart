import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class EmotionConfigFileException implements Exception {
  final String message;

  const EmotionConfigFileException(this.message);

  @override
  String toString() => message;
}

typedef EmotionConfigFilePicker =
    Future<XFile?> Function({String? initialDirectory});
typedef EmotionConfigDirectoryResolver = Future<Directory> Function();

class EmotionConfigFileService {
  static const String _managedDirectoryName = 'emotion_configs';

  final EmotionConfigFilePicker _filePicker;
  final EmotionConfigDirectoryResolver _managedDirectoryResolver;
  final bool Function()? _isAndroidOverride;

  EmotionConfigFileService({
    EmotionConfigFilePicker? filePicker,
    EmotionConfigDirectoryResolver? managedDirectoryResolver,
    bool Function()? isAndroidOverride,
  }) : _filePicker = filePicker ?? _defaultFilePicker,
       _managedDirectoryResolver =
           managedDirectoryResolver ?? _defaultManagedDirectoryResolver,
       _isAndroidOverride = isAndroidOverride;

  Future<String?> pickCustomConfigFile({String? currentConfigFilePath}) async {
    try {
      final selectedFile = await _filePicker(
        initialDirectory: _resolveInitialDirectory(currentConfigFilePath),
      );
      if (selectedFile == null) {
        return null;
      }
      if (_isAndroid()) {
        return _importManagedConfigFile(
          selectedFile,
          currentConfigFilePath: currentConfigFilePath,
        );
      }
      return _normalizePath(selectedFile.path);
    } on EmotionConfigFileException {
      rethrow;
    } on MissingPluginException {
      throw const EmotionConfigFileException('当前平台暂不支持选择本地配置文件。');
    } on PlatformException catch (error) {
      throw EmotionConfigFileException(error.message ?? '选择本地配置文件失败。');
    } on Exception {
      throw const EmotionConfigFileException('选择本地配置文件失败。');
    }
  }

  Future<void> clearManagedConfigFile(String? currentConfigFilePath) async {
    if (!_isAndroid()) {
      return;
    }

    final normalizedPath = _normalizePath(currentConfigFilePath);
    if (normalizedPath == null) {
      return;
    }

    final managedDirectory = await _managedDirectoryResolver();
    await _deleteManagedConfigFileIfNeeded(
      normalizedPath,
      managedDirectory: managedDirectory,
    );
  }

  Future<String> _importManagedConfigFile(
    XFile pickedFile, {
    required String? currentConfigFilePath,
  }) async {
    final managedDirectory = await _managedDirectoryResolver();
    try {
      await managedDirectory.create(recursive: true);
    } on FileSystemException {
      throw const EmotionConfigFileException('无法创建表情配置文件目录。');
    }

    Uint8List bytes;
    try {
      bytes = await pickedFile.readAsBytes();
    } on Exception {
      throw const EmotionConfigFileException('读取所选表情配置文件失败。');
    }

    final targetFileName = _sanitizeFileName(pickedFile.name);
    final targetFile = File(
      '${managedDirectory.path}${Platform.pathSeparator}$targetFileName',
    );
    final tempFile = File('${targetFile.path}.tmp');
    final normalizedCurrentPath = _normalizePath(currentConfigFilePath);

    try {
      await tempFile.writeAsBytes(bytes, flush: true);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await tempFile.rename(targetFile.path);
    } on FileSystemException {
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
      throw const EmotionConfigFileException('无法保存所选表情配置文件。');
    }

    if (normalizedCurrentPath != null &&
        normalizedCurrentPath != targetFile.path) {
      await _deleteManagedConfigFileIfNeeded(
        normalizedCurrentPath,
        managedDirectory: managedDirectory,
      );
    }

    return targetFile.path;
  }

  Future<void> _deleteManagedConfigFileIfNeeded(
    String filePath, {
    required Directory managedDirectory,
  }) async {
    if (!_isWithinDirectory(
      filePath: filePath,
      directoryPath: managedDirectory.path,
    )) {
      return;
    }

    final file = File(filePath);
    if (!await file.exists()) {
      return;
    }

    try {
      await file.delete();
    } on FileSystemException {
      throw const EmotionConfigFileException('清理旧的表情配置文件失败。');
    }
  }

  String? _resolveInitialDirectory(String? currentConfigFilePath) {
    final normalizedPath = _normalizePath(currentConfigFilePath);
    if (normalizedPath == null) {
      return null;
    }

    final parentPath = File(normalizedPath).parent.path.trim();
    return parentPath.isEmpty ? null : parentPath;
  }

  bool _isWithinDirectory({
    required String filePath,
    required String directoryPath,
  }) {
    final normalizedFilePath = File(filePath).absolute.path;
    final normalizedDirectoryPath = Directory(directoryPath).absolute.path;
    final directoryPrefix =
        normalizedDirectoryPath.endsWith(Platform.pathSeparator)
        ? normalizedDirectoryPath
        : '$normalizedDirectoryPath${Platform.pathSeparator}';
    return normalizedFilePath.startsWith(directoryPrefix);
  }

  bool _isAndroid() => _isAndroidOverride?.call() ?? Platform.isAndroid;

  String? _normalizePath(String? value) {
    final normalizedValue = value?.trim();
    if (normalizedValue == null || normalizedValue.isEmpty) {
      return null;
    }
    return File(normalizedValue).absolute.path;
  }

  String _sanitizeFileName(String value) {
    final normalizedValue = value.trim().split(RegExp(r'[\\/]')).last;
    final sanitizedValue = normalizedValue.replaceAll(
      RegExp(r'[<>:"/\\|?*\x00-\x1F]'),
      '_',
    );
    final safeFileName =
        sanitizedValue.isEmpty ||
            sanitizedValue == '.' ||
            sanitizedValue == '..'
        ? 'emotion-config.json'
        : sanitizedValue;
    if (safeFileName.toLowerCase().endsWith('.json')) {
      return safeFileName;
    }
    return '$safeFileName.json';
  }

  static Future<XFile?> _defaultFilePicker({String? initialDirectory}) {
    return openFile(
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(label: 'JSON', extensions: <String>['json']),
      ],
      initialDirectory: initialDirectory,
      confirmButtonText: '选择',
    );
  }

  static Future<Directory> _defaultManagedDirectoryResolver() async {
    final appSupportDirectory = await getApplicationSupportDirectory();
    return Directory(
      '${appSupportDirectory.path}${Platform.pathSeparator}$_managedDirectoryName',
    );
  }
}
