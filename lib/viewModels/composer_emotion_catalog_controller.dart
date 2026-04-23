import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/composer/composer_emotion_catalog.dart';
import '../services/composer/composer_emotion_cache_manager.dart';
import '../userdata/favorite_emotion_store.dart';
import 'app_settings_view_model.dart';

typedef EmotionAssetLoader = Future<String> Function(String assetPath);
typedef EmotionFileLoader = Future<String> Function(String filePath);

class ComposerEmotionCatalogController extends ChangeNotifier {
  static const String defaultAssetPath = 'lib/userdata/emotions.json';
  static const String favoriteCategoryLabel = '收藏';
  static const String configuredFavoriteCategoryLabel = '收藏（配置）';

  final BaseCacheManager _cacheManager;
  final EmotionAssetLoader _assetLoader;
  final EmotionFileLoader _fileLoader;
  final FavoriteEmotionStore _favoriteEmotionStore;
  final ComposerEmotionCatalog? _initialCatalogFallback;

  ComposerEmotionCatalog _catalog = const ComposerEmotionCatalog(
    categories: <ComposerEmotionCategory>[],
  );
  ComposerEmotionCatalog _baseCatalog = const ComposerEmotionCatalog(
    categories: <ComposerEmotionCategory>[],
  );
  FavoriteEmotionSnapshot _favoriteSnapshot = const FavoriteEmotionSnapshot();
  AppSettingsViewModel? _settingsViewModel;
  String? _customConfigFilePath;
  String? _errorMessage;
  bool _isLoading = false;
  bool _isInitialized = false;
  bool _hasLoadedFavoriteSnapshot = false;
  bool _isDisposed = false;
  int _cacheRevision = 0;
  int _loadGeneration = 0;

  ComposerEmotionCatalogController({
    BaseCacheManager? cacheManager,
    EmotionAssetLoader? assetLoader,
    EmotionFileLoader? fileLoader,
    FavoriteEmotionStore? favoriteEmotionStore,
    ComposerEmotionCatalog? initialCatalog,
  }) : _cacheManager = cacheManager ?? ComposerEmotionCacheManager.instance,
       _assetLoader = assetLoader ?? rootBundle.loadString,
       _fileLoader = fileLoader ?? _defaultFileLoader,
       _favoriteEmotionStore = favoriteEmotionStore ?? FavoriteEmotionStore(),
       _initialCatalogFallback = initialCatalog {
    if (initialCatalog != null) {
      _baseCatalog = initialCatalog;
      _catalog = _composeEffectiveCatalog(
        baseCatalog: initialCatalog,
        favoriteSnapshot: _favoriteSnapshot,
      );
      _isInitialized = true;
    }
  }

  List<ComposerEmotionCategory> get categories => _catalog.categories;
  bool get isLoading => _isLoading;
  bool get isInitialized => _isInitialized;
  String? get errorMessage => _errorMessage;
  String? get customConfigFilePath => _customConfigFilePath;
  BaseCacheManager get cacheManager => _cacheManager;
  bool get hasFavoriteRecords => _favoriteSnapshot.items.isNotEmpty;
  bool get isUsingCustomConfig =>
      _customConfigFilePath != null && _customConfigFilePath!.trim().isNotEmpty;

  String get activeSourceDescription => isUsingCustomConfig
      ? _customConfigFilePath ?? defaultAssetPath
      : defaultAssetPath;

  String cacheKeyFor(String url) => 'emotion:$_cacheRevision:$url';

  Future<void> bindSettingsViewModel(AppSettingsViewModel settingsViewModel) {
    _settingsViewModel = settingsViewModel;
    final nextPath = _normalizeCustomConfigPath(
      settingsViewModel.settings.customEmotionConfigFilePath,
    );
    if (_isInitialized &&
        _hasLoadedFavoriteSnapshot &&
        nextPath == _customConfigFilePath) {
      return Future<void>.value();
    }
    return _loadResolvedState(
      customConfigFilePath: nextPath,
      allowFallbackToDefault: true,
    );
  }

  Future<void> ensureInitialized() {
    if (_isInitialized && _hasLoadedFavoriteSnapshot) {
      return Future<void>.value();
    }
    return _loadResolvedState(
      customConfigFilePath: _customConfigFilePath,
      allowFallbackToDefault: true,
    );
  }

  Future<void> updateCustomConfigFilePath(String? rawPath) async {
    final normalizedPath = _normalizeCustomConfigPath(rawPath);
    final baseCatalog = await _loadBaseCatalogForPath(normalizedPath);
    final favoriteSnapshot = await _favoriteEmotionStore.load();

    _applyResolvedState(
      baseCatalog: baseCatalog,
      favoriteSnapshot: favoriteSnapshot,
      customConfigFilePath: normalizedPath,
      errorMessage: null,
    );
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
    return _loadResolvedState(
      customConfigFilePath: _customConfigFilePath,
      allowFallbackToDefault: true,
    );
  }

  Future<void> addFavoriteImageUrl(String url) async {
    if (!_isInitialized || !_hasLoadedFavoriteSnapshot) {
      await ensureInitialized();
    }

    final favoriteSnapshot = await _favoriteEmotionStore.append(url);
    _applyResolvedState(
      baseCatalog: _baseCatalog,
      favoriteSnapshot: favoriteSnapshot,
      customConfigFilePath: _customConfigFilePath,
      errorMessage: _errorMessage,
    );
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  Future<void> deleteFavoriteEmotionRecords(Iterable<String> ids) async {
    if (!_isInitialized || !_hasLoadedFavoriteSnapshot) {
      await ensureInitialized();
    }

    final favoriteSnapshot = await _favoriteEmotionStore.deleteByIds(ids);
    _applyResolvedState(
      baseCatalog: _baseCatalog,
      favoriteSnapshot: favoriteSnapshot,
      customConfigFilePath: _customConfigFilePath,
      errorMessage: _errorMessage,
    );
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  Future<void> _loadResolvedState({
    required String? customConfigFilePath,
    required bool allowFallbackToDefault,
  }) async {
    final generation = ++_loadGeneration;
    _isLoading = true;
    if (!_isDisposed) {
      notifyListeners();
    }

    try {
      final baseCatalog = await _loadBaseCatalogForPath(customConfigFilePath);
      final favoriteSnapshot = await _favoriteEmotionStore.load();
      if (_shouldIgnoreLoadResult(generation)) {
        return;
      }

      _applyResolvedState(
        baseCatalog: baseCatalog,
        favoriteSnapshot: favoriteSnapshot,
        customConfigFilePath: customConfigFilePath,
        errorMessage: null,
      );
    } on ComposerEmotionCatalogException catch (error) {
      final favoriteSnapshot = await _favoriteEmotionStore.load();
      if (customConfigFilePath == null) {
        if (_shouldIgnoreLoadResult(generation)) {
          return;
        }
        _applyResolvedState(
          baseCatalog: _baseCatalog,
          favoriteSnapshot: favoriteSnapshot,
          customConfigFilePath: customConfigFilePath,
          errorMessage: error.message,
        );
      } else if (!allowFallbackToDefault) {
        if (_shouldIgnoreLoadResult(generation)) {
          return;
        }
        _applyResolvedState(
          baseCatalog: _baseCatalog,
          favoriteSnapshot: favoriteSnapshot,
          customConfigFilePath: customConfigFilePath,
          errorMessage: error.message,
        );
        rethrow;
      } else {
        final fallbackCatalog = await _loadDefaultCatalog();
        if (_shouldIgnoreLoadResult(generation)) {
          return;
        }

        _applyResolvedState(
          baseCatalog: fallbackCatalog,
          favoriteSnapshot: favoriteSnapshot,
          customConfigFilePath: customConfigFilePath,
          errorMessage: '自定义表情配置读取失败，已回退到内置配置。${error.message}',
        );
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

  Future<ComposerEmotionCatalog> _loadBaseCatalogForPath(
    String? customConfigFilePath,
  ) {
    if (customConfigFilePath != null) {
      return _loadCatalogFromFile(customConfigFilePath);
    }
    final initialCatalogFallback = _initialCatalogFallback;
    if (initialCatalogFallback != null) {
      return Future<ComposerEmotionCatalog>.value(initialCatalogFallback);
    }
    return _loadDefaultCatalog();
  }

  void _applyResolvedState({
    required ComposerEmotionCatalog baseCatalog,
    required FavoriteEmotionSnapshot favoriteSnapshot,
    required String? customConfigFilePath,
    required String? errorMessage,
  }) {
    _baseCatalog = baseCatalog;
    _favoriteSnapshot = favoriteSnapshot;
    _catalog = _composeEffectiveCatalog(
      baseCatalog: baseCatalog,
      favoriteSnapshot: favoriteSnapshot,
    );
    _customConfigFilePath = customConfigFilePath;
    _errorMessage = errorMessage;
    _isInitialized = true;
    _hasLoadedFavoriteSnapshot = true;
  }

  ComposerEmotionCatalog _composeEffectiveCatalog({
    required ComposerEmotionCatalog baseCatalog,
    required FavoriteEmotionSnapshot favoriteSnapshot,
  }) {
    final favoriteCategory = ComposerEmotionCategory(
      category: favoriteCategoryLabel,
      emotions: favoriteSnapshot.items
          .map(
            (item) =>
                ComposerEmotion(id: item.id, title: item.title, url: item.url),
          )
          .toList(growable: false),
    );
    final normalizedBaseCategories = baseCatalog.categories
        .map(_normalizeBaseCategory)
        .toList(growable: false);

    return ComposerEmotionCatalog(
      categories: <ComposerEmotionCategory>[
        favoriteCategory,
        ...normalizedBaseCategories,
      ],
    );
  }

  ComposerEmotionCategory _normalizeBaseCategory(
    ComposerEmotionCategory category,
  ) {
    if (category.label != favoriteCategoryLabel) {
      return category;
    }

    return ComposerEmotionCategory(
      category: configuredFavoriteCategoryLabel,
      emotions: category.emotions,
    );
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
