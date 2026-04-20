import 'dart:convert';

import 'package:bluefish/models/composer/video_upload_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

class VideoUploadConfigStore {
  static const String _storageKey = 'video_upload.config.v1';
  static const int _schemaVersion = 1;

  SharedPreferences? _prefs;

  VideoUploadConfigStore({SharedPreferences? prefs}) : _prefs = prefs;

  Future<SharedPreferences> get _preferences async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  Future<VideoUploadConfig?> load() async {
    final prefs = await _preferences;
    final rawValue = prefs.getString(_storageKey);
    if (rawValue == null || rawValue.isEmpty) {
      return null;
    }

    try {
      final decoded = jsonDecode(rawValue);
      if (decoded is! Map) {
        return null;
      }

      final payload = Map<String, dynamic>.from(decoded);
      final version = _parseInt(payload['version']) ?? 0;
      if (version != _schemaVersion) {
        return null;
      }

      return VideoUploadConfig.fromJson(payload['config']);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(VideoUploadConfig config) async {
    final prefs = await _preferences;
    final payload = <String, dynamic>{
      'version': _schemaVersion,
      'config': config.toJson(),
    };
    await prefs.setString(_storageKey, jsonEncode(payload));
  }

  Future<void> clear() async {
    final prefs = await _preferences;
    await prefs.remove(_storageKey);
  }

  int? _parseInt(Object? rawValue) {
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
}
