import 'package:bluefish/models/composer/video_upload_config.dart';
import 'package:bluefish/network/api_config.dart';
import 'package:bluefish/userdata/video_upload_config_store.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

class VideoUploadConfigException implements Exception {
  final String message;

  const VideoUploadConfigException(this.message);

  @override
  String toString() => message;
}

class VideoUploadConfigService {
  static const String defaultTopicId = '788';
  static const String _videoChannelKey = 'VIDEO';

  final http.Client _client;
  final VideoUploadConfigStore _store;
  final Duration Function() _refreshIntervalProvider;
  final String _topicId;

  Future<void>? _initialization;
  Future<VideoUploadConfig>? _refreshing;
  VideoUploadConfig? _cachedConfig;
  bool _isInitialized = false;

  VideoUploadConfigService({
    required http.Client client,
    required Duration Function() refreshIntervalProvider,
    VideoUploadConfigStore? store,
    String topicId = defaultTopicId,
  }) : _client = client,
       _store = store ?? VideoUploadConfigStore(),
       _refreshIntervalProvider = refreshIntervalProvider,
       _topicId = topicId.trim().isEmpty ? defaultTopicId : topicId.trim();

  bool get isInitialized => _isInitialized;

  VideoUploadConfig? get cachedConfig => _cachedConfig;

  Duration get refreshInterval => _refreshIntervalProvider();

  Future<void> ensureInitialized() {
    return _initialization ??= _loadCachedConfig();
  }

  bool shouldRefresh({DateTime? now}) {
    final cachedConfig = _cachedConfig;
    if (cachedConfig == null) {
      return true;
    }

    final currentTime = now ?? DateTime.now();
    return currentTime.difference(cachedConfig.fetchedAt) >= refreshInterval;
  }

  Future<VideoUploadConfig> getConfig({bool forceRefresh = false}) async {
    await ensureInitialized();

    final cachedConfig = _cachedConfig;
    if (!forceRefresh && cachedConfig != null && !shouldRefresh()) {
      return cachedConfig;
    }

    try {
      return await refresh();
    } catch (_) {
      if (!forceRefresh && cachedConfig != null) {
        return cachedConfig;
      }
      rethrow;
    }
  }

  Future<VideoUploadConfig> refreshAfterInvalidSignature() {
    return refresh();
  }

  Future<VideoUploadConfig> refresh() async {
    await ensureInitialized();

    final inFlightRefresh = _refreshing;
    if (inFlightRefresh != null) {
      return inFlightRefresh;
    }

    final operation = _refreshNow();
    _refreshing = operation;

    try {
      return await operation;
    } finally {
      if (identical(_refreshing, operation)) {
        _refreshing = null;
      }
    }
  }

  Future<void> _loadCachedConfig() async {
    _cachedConfig = await _store.load();
    _isInitialized = true;
  }

  Future<VideoUploadConfig> _refreshNow() async {
    final pageUri = Uri.parse('https://bbs.hupu.com/newpost/$_topicId');
    final pageHtml = await _fetchText(
      pageUri,
      referer: Uri.parse('https://bbs.hupu.com/'),
    );
    final initialScripts = _extractInitialScriptUrls(pageHtml, pageUri);
    final routeChunkUrl = _findChunkUrl(
      initialScripts,
      predicate: (url) => url.contains('/pages/newpost/'),
      failureMessage: '未能在新发帖页中定位到编辑器 route chunk，可能当前登录态不可用或页面结构已更新。',
    );
    final runtimeChunkUrl = _findChunkUrl(
      initialScripts,
      predicate: (url) => url.contains('/chunks/webpack-'),
      failureMessage: '未能在新发帖页中定位到 webpack runtime chunk，可能页面结构已更新。',
    );

    final routeChunkText = await _fetchText(
      Uri.parse(routeChunkUrl),
      referer: pageUri,
    );
    final runtimeChunkText = await _fetchText(
      Uri.parse(runtimeChunkUrl),
      referer: pageUri,
    );
    final dynamicChunkIds = _extractDynamicChunkIds(routeChunkText);
    final chunkResolver = _ChunkResolver.fromRuntimeChunk(
      runtimeChunkUrl: runtimeChunkUrl,
      runtimeChunkText: runtimeChunkText,
    );

    for (final chunkId in dynamicChunkIds) {
      final resolvedChunkUrl = chunkResolver.resolve(chunkId);
      if (resolvedChunkUrl == null) {
        continue;
      }

      final chunkText = await _fetchText(
        Uri.parse(resolvedChunkUrl),
        referer: pageUri,
      );
      final configMap = _extractChannelConfigs(chunkText);
      final videoConfig = configMap[_videoChannelKey];
      if (videoConfig == null) {
        continue;
      }

      final config = VideoUploadConfig(
        appId: videoConfig.appId,
        module: videoConfig.module,
        path: videoConfig.path,
        sk: videoConfig.sk,
        action: videoConfig.action,
        host: videoConfig.host,
        sourcePageUrl: pageUri.toString(),
        sourceChunkUrl: resolvedChunkUrl,
        fetchedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
      );
      _cachedConfig = config;
      await _store.save(config);
      return config;
    }

    throw const VideoUploadConfigException('未能在新发帖页懒加载脚本中解析出视频上传配置。');
  }

  Future<String> _fetchText(Uri uri, {Uri? referer}) async {
    final request = http.Request('GET', uri)
      ..headers['accept'] = '*/*'
      ..headers['user-agent'] = ApiConfig.userAgent;
    if (referer != null) {
      request.headers['referer'] = referer.toString();
    }

    final response = await _client.send(request);
    final body = await response.stream.bytesToString();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw VideoUploadConfigException(
        '请求视频上传配置资源失败（${response.statusCode}）：$uri',
      );
    }
    return body;
  }

  List<String> _extractInitialScriptUrls(String pageHtml, Uri pageUri) {
    final document = html_parser.parse(pageHtml);
    final scriptUrls = document
        .querySelectorAll('script[src]')
        .map((element) => _normalizeUrl(element.attributes['src'], pageUri))
        .whereType<String>()
        .toSet()
        .toList(growable: false);

    if (scriptUrls.isEmpty) {
      throw const VideoUploadConfigException(
        '未能在新发帖页中解析到脚本资源，可能当前登录态不可用或页面结构已更新。',
      );
    }

    return scriptUrls;
  }

  String _findChunkUrl(
    Iterable<String> urls, {
    required bool Function(String url) predicate,
    required String failureMessage,
  }) {
    for (final url in urls) {
      if (predicate(url)) {
        return url;
      }
    }
    throw VideoUploadConfigException(failureMessage);
  }

  List<int> _extractDynamicChunkIds(String routeChunkText) {
    final chunkIdPattern = RegExp(r'\.e\((\d+)\)');
    final chunkIds =
        chunkIdPattern
            .allMatches(routeChunkText)
            .map((match) => int.parse(match.group(1)!))
            .toSet()
            .toList()
          ..sort();

    if (chunkIds.isEmpty) {
      throw const VideoUploadConfigException(
        '未能在 route chunk 中解析出懒加载 chunk 编号。',
      );
    }

    return chunkIds;
  }

  String? _normalizeUrl(String? rawUrl, Uri pageUri) {
    final normalizedUrl = rawUrl?.trim();
    if (normalizedUrl == null || normalizedUrl.isEmpty) {
      return null;
    }
    if (normalizedUrl.startsWith('//')) {
      return '${pageUri.scheme}:$normalizedUrl';
    }
    return pageUri.resolve(normalizedUrl).toString();
  }
}

class _ChunkResolver {
  final String chunksBaseUrl;
  final Map<int, String> chunkNames;
  final Map<int, String> chunkHashes;

  const _ChunkResolver({
    required this.chunksBaseUrl,
    required this.chunkNames,
    required this.chunkHashes,
  });

  factory _ChunkResolver.fromRuntimeChunk({
    required String runtimeChunkUrl,
    required String runtimeChunkText,
  }) {
    final markerIndex = runtimeChunkText.indexOf('static/chunks/');
    if (markerIndex == -1) {
      throw const VideoUploadConfigException(
        '未能在 webpack runtime 中定位到 chunk URL 生成逻辑。',
      );
    }

    final windowEnd = (markerIndex + 700)
        .clamp(0, runtimeChunkText.length)
        .toInt();
    final window = runtimeChunkText.substring(markerIndex, windowEnd);
    final objectPattern = RegExp(r'\{([^}]*)\}');
    final objectMatches = objectPattern.allMatches(window).take(2).toList();
    if (objectMatches.length < 2) {
      throw const VideoUploadConfigException(
        '未能在 webpack runtime 中解析 chunk 映射。',
      );
    }

    final chunkNames = _parseNumericStringMap(objectMatches[0].group(1)!);
    final chunkHashes = _parseNumericStringMap(objectMatches[1].group(1)!);

    return _ChunkResolver(
      chunksBaseUrl: Uri.parse(runtimeChunkUrl).resolve('./').toString(),
      chunkNames: chunkNames,
      chunkHashes: chunkHashes,
    );
  }

  String? resolve(int chunkId) {
    final hash = chunkHashes[chunkId];
    if (hash == null || hash.isEmpty) {
      return null;
    }

    final fileName = chunkNames[chunkId] ?? '$chunkId';
    return '$chunksBaseUrl$fileName.$hash.js';
  }

  static Map<int, String> _parseNumericStringMap(String text) {
    final result = <int, String>{};
    final mapEntryPattern = RegExp(r'(\d+):"([^"]+)"');
    for (final match in mapEntryPattern.allMatches(text)) {
      result[int.parse(match.group(1)!)] = match.group(2)!;
    }
    return result;
  }
}

Map<String, _RawChannelConfig> _extractChannelConfigs(String chunkText) {
  final result = <String, _RawChannelConfig>{};
  final channelConfigPattern = RegExp(
    r'(IMAGE|VIDEO|APK):\{appId:"([^"]+)",module:"([^"]+)",path:"([^"]+)",sk:"([^"]+)",action:"([^"]+)"(?:,host:"([^"]+)")?',
  );

  for (final match in channelConfigPattern.allMatches(chunkText)) {
    final channel = match.group(1)!;
    result[channel] = _RawChannelConfig(
      appId: match.group(2)!,
      module: match.group(3)!,
      path: match.group(4)!,
      sk: match.group(5)!,
      action: match.group(6)!,
      host: match.group(7),
    );
  }

  return result;
}

class _RawChannelConfig {
  final String appId;
  final String module;
  final String path;
  final String sk;
  final String action;
  final String? host;

  const _RawChannelConfig({
    required this.appId,
    required this.module,
    required this.path,
    required this.sk,
    required this.action,
    required this.host,
  });
}
