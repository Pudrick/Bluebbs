import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/composer/composer_emotion_catalog.dart';
import '../services/composer/composer_emotion_cache_manager.dart';
import 'app_settings_view_model.dart';

typedef EmotionAssetLoader = Future<String> Function(String assetPath);
typedef EmotionFileLoader = Future<String> Function(String filePath);

class ComposerEmotionCatalogController extends ChangeNotifier {
  static const String defaultAssetPath = 'lib/userdata/emotions.json';

  final BaseCacheManager _cacheManager;
  final EmotionAssetLoader _assetLoader;
  final EmotionFileLoader _fileLoader;

  ComposerEmotionCatalog _catalog = const ComposerEmotionCatalog(
    categories: <ComposerEmotionCategory>[],
  );
  AppSettingsViewModel? _settingsViewModel;
  String? _customConfigFilePath;
  String? _errorMessage;
  bool _isLoading = false;
  bool _isInitialized = false;
  bool _isDisposed = false;
  int _cacheRevision = 0;
  int _loadGeneration = 0;

  ComposerEmotionCatalogController({
    BaseCacheManager? cacheManager,
    EmotionAssetLoader? assetLoader,
    EmotionFileLoader? fileLoader,
    ComposerEmotionCatalog? initialCatalog,
  }) : _cacheManager = cacheManager ?? ComposerEmotionCacheManager.instance,
       _assetLoader = assetLoader ?? rootBundle.loadString,
       _fileLoader = fileLoader ?? _defaultFileLoader {
    if (initialCatalog != null) {
      _catalog = initialCatalog;
      _isInitialized = true;
    }
  }

  List<ComposerEmotionCategory> get categories => _catalog.categories;
  bool get isLoading => _isLoading;
  bool get isInitialized => _isInitialized;
  String? get errorMessage => _errorMessage;
  String? get customConfigFilePath => _customConfigFilePath;
  BaseCacheManager get cacheManager => _cacheManager;
  bool get isUsingCustomConfig =>
      _customConfigFilePath != null && _customConfigFilePath!.trim().isNotEmpty;

  String get activeSourceDescription =>
      isUsingCustomConfig ? _customConfigFilePath! : defaultAssetPath;

  String cacheKeyFor(String url) => 'emotion:$_cacheRevision:$url';

  Future<void> bindSettingsViewModel(AppSettingsViewModel settingsViewModel) {
    _settingsViewModel = settingsViewModel;
    final nextPath = _normalizeCustomConfigPath(
      settingsViewModel.settings.customEmotionConfigFilePath,
    );
    if (_isInitialized && nextPath == _customConfigFilePath) {
      return Future<void>.value();
    }
    return _loadCatalog(
      customConfigFilePath: nextPath,
      allowFallbackToDefault: true,
    );
  }

  Future<void> ensureInitialized() {
    if (_isInitialized) {
      return Future<void>.value();
    }
    return _loadCatalog(
      customConfigFilePath: _customConfigFilePath,
      allowFallbackToDefault: true,
    );
  }

  Future<void> updateCustomConfigFilePath(String? rawPath) async {
    final normalizedPath = _normalizeCustomConfigPath(rawPath);
    final catalog = normalizedPath == null
        ? await _loadDefaultCatalog()
        : await _loadCatalogFromFile(normalizedPath);

    _catalog = catalog;
    _customConfigFilePath = normalizedPath;
    _errorMessage = null;
    _isInitialized = true;
    if (!_isDisposed) {
      notifyListeners();
    }

    final settingsViewModel = _settingsViewModel;
    if (settingsViewModel != null) {
      await settingsViewModel.updateCustomEmotionConfigFilePath(normalizedPath);
    }
  }

  Future<void> clearCache() async {
    final remoteUrls = categories
        .expand((category) => category.emotions)
        .map((emotion) => emotion.url.trim())
        .where(_isRemoteImageUrl)
        .toSet();

    await Future.wait(
      remoteUrls.map((url) {
        return CachedNetworkImage.evictFromCache(
          url,
          cacheKey: cacheKeyFor(url),
          cacheManager: _cacheManager,
        );
      }),
    );
    await _cacheManager.emptyCache();

    _cacheRevision += 1;
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  Future<void> reload() {
    return _loadCatalog(
      customConfigFilePath: _customConfigFilePath,
      allowFallbackToDefault: true,
    );
  }

  Future<void> _loadCatalog({
    required String? customConfigFilePath,
    required bool allowFallbackToDefault,
  }) async {
    final generation = ++_loadGeneration;
    _isLoading = true;
    if (!_isDisposed) {
      notifyListeners();
    }

    try {
      final catalog = customConfigFilePath == null
          ? await _loadDefaultCatalog()
          : await _loadCatalogFromFile(customConfigFilePath);
      if (_shouldIgnoreLoadResult(generation)) {
        return;
      }

      _catalog = catalog;
      _customConfigFilePath = customConfigFilePath;
      _errorMessage = null;
      _isInitialized = true;
    } on ComposerEmotionCatalogException catch (error) {
      if (customConfigFilePath == null) {
        if (_shouldIgnoreLoadResult(generation)) {
          return;
        }
        _errorMessage = error.message;
        _isInitialized = true;
      } else if (!allowFallbackToDefault) {
        if (_shouldIgnoreLoadResult(generation)) {
          return;
        }
        _errorMessage = error.message;
        _isInitialized = true;
        rethrow;
      } else {
        final fallbackCatalog = await _loadDefaultCatalog();
        if (_shouldIgnoreLoadResult(generation)) {
          return;
        }

        _catalog = fallbackCatalog;
        _customConfigFilePath = customConfigFilePath;
        _errorMessage = '自定义表情配置读取失败，已回退到内置配置。${error.message}';
        _isInitialized = true;
      }
    } finally {
      if (!_shouldIgnoreLoadResult(generation)) {
        _isLoading = false;
        if (!_isDisposed) {
          notifyListeners();
        }
      }
    }
  }

  Future<ComposerEmotionCatalog> _loadDefaultCatalog() async {
    try {
      // This default asset is only used for development/testing.
      // TODO: Switch the default catalog loading to the production emotion JSON.
      final rawContent = await _assetLoader(defaultAssetPath);
      return _decodeCatalog(rawContent);
    } catch (_) {
      throw const ComposerEmotionCatalogException('内置表情配置读取失败。');
    }
  }

  Future<ComposerEmotionCatalog> _loadCatalogFromFile(String filePath) async {
    try {
      final rawContent = await _fileLoader(filePath);
      return _decodeCatalog(rawContent);
    } on ComposerEmotionCatalogException {
      rethrow;
    } catch (_) {
      throw ComposerEmotionCatalogException('无法读取表情配置文件：$filePath');
    }
  }

  ComposerEmotionCatalog _decodeCatalog(String rawContent) {
    try {
      final decoded = jsonDecode(rawContent);
      if (decoded is! Map) {
        throw const ComposerEmotionCatalogException('表情配置根节点必须是对象。');
      }
      return ComposerEmotionCatalog.fromJson(
        Map<String, dynamic>.from(decoded),
      );
    } on FormatException {
      throw const ComposerEmotionCatalogException('表情配置不是合法的 JSON。');
    } on ComposerEmotionCatalogException {
      rethrow;
    } catch (_) {
      throw const ComposerEmotionCatalogException('表情配置解析失败。');
    }
  }

  String? _normalizeCustomConfigPath(String? value) {
    final trimmedValue = value?.trim();
    if (trimmedValue == null || trimmedValue.isEmpty) {
      return null;
    }

    final unwrappedValue =
        trimmedValue.startsWith('"') && trimmedValue.endsWith('"')
        ? trimmedValue.substring(1, trimmedValue.length - 1).trim()
        : trimmedValue;
    if (unwrappedValue.isEmpty) {
      return null;
    }

    return File(unwrappedValue).absolute.path;
  }

  bool _shouldIgnoreLoadResult(int generation) {
    return _isDisposed || generation != _loadGeneration;
  }

  static Future<String> _defaultFileLoader(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw ComposerEmotionCatalogException('未找到表情配置文件：$filePath');
    }
    return file.readAsString();
  }

  static bool _isRemoteImageUrl(String value) {
    final uri = Uri.tryParse(value);
    final scheme = uri?.scheme.toLowerCase();
    return scheme == 'http' || scheme == 'https';
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
