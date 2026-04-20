import 'package:flutter/foundation.dart';

@immutable
class VideoUploadConfig {
  final String appId;
  final String module;
  final String path;
  final String sk;
  final String action;
  final String? host;
  final String sourcePageUrl;
  final String sourceChunkUrl;
  final int fetchedAtEpochMs;

  const VideoUploadConfig({
    required this.appId,
    required this.module,
    required this.path,
    required this.sk,
    required this.action,
    required this.host,
    required this.sourcePageUrl,
    required this.sourceChunkUrl,
    required this.fetchedAtEpochMs,
  });

  DateTime get fetchedAt =>
      DateTime.fromMillisecondsSinceEpoch(fetchedAtEpochMs);

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'appId': appId,
      'module': module,
      'path': path,
      'sk': sk,
      'action': action,
      'host': host,
      'sourcePageUrl': sourcePageUrl,
      'sourceChunkUrl': sourceChunkUrl,
      'fetchedAtEpochMs': fetchedAtEpochMs,
    };
  }

  static VideoUploadConfig? fromJson(Object? rawJson) {
    if (rawJson is! Map) {
      return null;
    }

    final json = Map<String, dynamic>.from(rawJson);
    final appId = json['appId']?.toString().trim() ?? '';
    final module = json['module']?.toString().trim() ?? '';
    final path = json['path']?.toString().trim() ?? '';
    final sk = json['sk']?.toString().trim() ?? '';
    final action = json['action']?.toString().trim() ?? '';
    final host = json['host']?.toString().trim();
    final sourcePageUrl = json['sourcePageUrl']?.toString().trim() ?? '';
    final sourceChunkUrl = json['sourceChunkUrl']?.toString().trim() ?? '';
    final fetchedAtEpochMs = _parseInt(json['fetchedAtEpochMs']);

    if (appId.isEmpty ||
        module.isEmpty ||
        path.isEmpty ||
        sk.isEmpty ||
        action.isEmpty ||
        sourcePageUrl.isEmpty ||
        sourceChunkUrl.isEmpty ||
        fetchedAtEpochMs == null ||
        fetchedAtEpochMs < 0) {
      return null;
    }

    return VideoUploadConfig(
      appId: appId,
      module: module,
      path: path,
      sk: sk,
      action: action,
      host: host == null || host.isEmpty ? null : host,
      sourcePageUrl: sourcePageUrl,
      sourceChunkUrl: sourceChunkUrl,
      fetchedAtEpochMs: fetchedAtEpochMs,
    );
  }

  static int? _parseInt(Object? rawValue) {
    if (rawValue is int) {
      return rawValue;
    }
    if (rawValue is double) {
      return rawValue.toInt();
    }
    if (rawValue == null) {
      return null;
    }
    return int.tryParse(rawValue.toString());
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }

    return other is VideoUploadConfig &&
        other.appId == appId &&
        other.module == module &&
        other.path == path &&
        other.sk == sk &&
        other.action == action &&
        other.host == host &&
        other.sourcePageUrl == sourcePageUrl &&
        other.sourceChunkUrl == sourceChunkUrl &&
        other.fetchedAtEpochMs == fetchedAtEpochMs;
  }

  @override
  int get hashCode => Object.hash(
    appId,
    module,
    path,
    sk,
    action,
    host,
    sourcePageUrl,
    sourceChunkUrl,
    fetchedAtEpochMs,
  );
}
