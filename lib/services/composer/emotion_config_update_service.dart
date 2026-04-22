import 'dart:convert';
import 'dart:io';

import 'package:bluefish/models/composer/composer_emotion_catalog.dart';
import 'package:http/http.dart' as http;

class EmotionConfigUpdateException implements Exception {
  final String message;

  const EmotionConfigUpdateException(this.message);

  @override
  String toString() => message;
}

class EmotionConfigUpdateService {
  final http.Client _client;

  EmotionConfigUpdateService({required http.Client client}) : _client = client;

  Future<File> updateFromRemote({
    required Uri remoteUri,
    required String? currentConfigFilePath,
  }) async {
    final normalizedPath = currentConfigFilePath?.trim();
    if (normalizedPath == null || normalizedPath.isEmpty) {
      throw const EmotionConfigUpdateException('请先设置自定义表情配置文件路径。');
    }

    final rawContent = await _fetchRemoteConfig(remoteUri);
    _validateConfig(rawContent);

    final targetFile = File(normalizedPath);
    try {
      await targetFile.parent.create(recursive: true);
    } on FileSystemException {
      throw EmotionConfigUpdateException(
        '无法创建表情配置文件目录：${targetFile.parent.path}',
      );
    }

    try {
      await targetFile.writeAsString(rawContent, flush: true);
    } on FileSystemException {
      throw EmotionConfigUpdateException('无法写入表情配置文件：$normalizedPath');
    }

    return targetFile;
  }

  Future<String> _fetchRemoteConfig(Uri remoteUri) async {
    http.Response response;
    try {
      response = await _client.get(
        remoteUri,
        headers: const <String, String>{'accept': 'application/json, */*'},
      );
    } on Exception {
      throw const EmotionConfigUpdateException('下载表情配置文件失败，请稍后重试。');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw EmotionConfigUpdateException(
        '下载表情配置文件失败（HTTP ${response.statusCode}）。',
      );
    }

    return response.body;
  }

  void _validateConfig(String rawContent) {
    try {
      final decoded = jsonDecode(rawContent);
      if (decoded is! Map) {
        throw const EmotionConfigUpdateException('表情配置根节点必须是对象。');
      }
      ComposerEmotionCatalog.fromJson(Map<String, dynamic>.from(decoded));
    } on FormatException {
      throw const EmotionConfigUpdateException('表情配置不是合法的 JSON。');
    } on ComposerEmotionCatalogException catch (error) {
      throw EmotionConfigUpdateException(error.message);
    } on EmotionConfigUpdateException {
      rethrow;
    } catch (_) {
      throw const EmotionConfigUpdateException('表情配置解析失败。');
    }
  }
}
