import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class FavoriteEmotionEntry {
  final String id;
  final String title;
  final String url;
  final int addedAtEpochMs;

  const FavoriteEmotionEntry({
    required this.id,
    required this.title,
    required this.url,
    required this.addedAtEpochMs,
  });

  Map<String, Object> toJson() {
    return <String, Object>{
      'id': id,
      'title': title,
      'url': url,
      'addedAtEpochMs': addedAtEpochMs,
    };
  }
}

class FavoriteEmotionSnapshot {
  final List<FavoriteEmotionEntry> items;

  const FavoriteEmotionSnapshot({this.items = const <FavoriteEmotionEntry>[]});

  bool get isEmpty => items.isEmpty;
}

class FavoriteEmotionStore {
  static const String directoryName = 'userdata';
  static const String fileName = 'favorite_emotions.json';

  final Future<Directory> Function() _baseDirectoryResolver;
  final DateTime Function() _clock;

  Future<void> _writeQueue = Future<void>.value();
  int _idCounter = 0;

  FavoriteEmotionStore({
    Future<Directory> Function()? baseDirectoryResolver,
    DateTime Function()? clock,
  }) : _baseDirectoryResolver =
           baseDirectoryResolver ?? getApplicationSupportDirectory,
       _clock = clock ?? DateTime.now;

  Future<FavoriteEmotionSnapshot> load() async {
    await _writeQueue.catchError((_) {});
    return _loadNow();
  }

  Future<FavoriteEmotionSnapshot> append(String imageUrl) {
    return _runSerialized(() async {
      final normalizedUrl = _normalizeUrl(imageUrl);
      if (normalizedUrl == null) {
        throw ArgumentError.value(imageUrl, 'imageUrl', '只支持 http/https 图片地址。');
      }

      final current = await _loadNow();
      final next = FavoriteEmotionSnapshot(
        items: <FavoriteEmotionEntry>[
          _buildEntry(normalizedUrl),
          ...current.items,
        ],
      );
      await _persist(next);
      return next;
    });
  }

  Future<FavoriteEmotionSnapshot> deleteByIds(Iterable<String> ids) {
    return _runSerialized(() async {
      final normalizedIds = ids
          .map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toSet();
      final current = await _loadNow();
      if (normalizedIds.isEmpty || current.items.isEmpty) {
        return current;
      }

      final next = FavoriteEmotionSnapshot(
        items: current.items
            .where((item) => !normalizedIds.contains(item.id))
            .toList(growable: false),
      );
      if (next.items.length == current.items.length) {
        return current;
      }

      await _persist(next);
      return next;
    });
  }

  Future<FavoriteEmotionSnapshot> clear() {
    return _runSerialized(() async {
      const next = FavoriteEmotionSnapshot();
      await _persist(next);
      return next;
    });
  }

  Future<FavoriteEmotionSnapshot> _loadNow() async {
    final file = await _resolveFile(createDirectory: false);
    if (!await file.exists()) {
      return const FavoriteEmotionSnapshot();
    }

    try {
      final rawContent = await file.readAsString();
      return _decodeSnapshot(rawContent);
    } catch (_) {
      return const FavoriteEmotionSnapshot();
    }
  }

  Future<void> _persist(FavoriteEmotionSnapshot snapshot) async {
    final file = await _resolveFile(createDirectory: true);
    final content = jsonEncode(_encodeSnapshot(snapshot));
    await _writeAtomically(file, content);
  }

  Future<T> _runSerialized<T>(Future<T> Function() action) async {
    final previous = _writeQueue;
    final current = Completer<void>();
    _writeQueue = current.future;

    await previous.catchError((_) {});
    try {
      final result = await action();
      current.complete();
      return result;
    } catch (error) {
      current.complete();
      rethrow;
    }
  }

  Future<File> _resolveFile({required bool createDirectory}) async {
    final baseDirectory = await _baseDirectoryResolver();
    final userDataDirectory = Directory(
      '${baseDirectory.path}${Platform.pathSeparator}$directoryName',
    );
    if (createDirectory && !await userDataDirectory.exists()) {
      await userDataDirectory.create(recursive: true);
    }

    return File('${userDataDirectory.path}${Platform.pathSeparator}$fileName');
  }

  FavoriteEmotionEntry _buildEntry(String normalizedUrl) {
    final now = _clock();
    _idCounter += 1;
    return FavoriteEmotionEntry(
      id: 'fav_${now.microsecondsSinceEpoch}_${_idCounter.toString().padLeft(3, '0')}',
      title: _buildTitleFromUrl(normalizedUrl),
      url: normalizedUrl,
      addedAtEpochMs: now.millisecondsSinceEpoch,
    );
  }

  String? _normalizeUrl(String rawUrl) {
    final trimmedValue = rawUrl.trim();
    if (trimmedValue.isEmpty) {
      return null;
    }

    final prefixedValue = trimmedValue.startsWith('//')
        ? 'https:$trimmedValue'
        : trimmedValue;
    final uri = Uri.tryParse(prefixedValue);
    final scheme = uri?.scheme.toLowerCase();
    if (uri == null ||
        uri.host.trim().isEmpty ||
        (scheme != 'http' && scheme != 'https')) {
      return null;
    }

    return uri.toString();
  }

  String _buildTitleFromUrl(String normalizedUrl) {
    final uri = Uri.tryParse(normalizedUrl);
    if (uri != null && uri.pathSegments.isNotEmpty) {
      final lastSegment = uri.pathSegments.last.trim();
      if (lastSegment.isNotEmpty) {
        return Uri.decodeComponent(lastSegment);
      }
    }
    return '收藏表情';
  }

  Map<String, Object> _encodeSnapshot(FavoriteEmotionSnapshot snapshot) {
    return <String, Object>{
      'version': 1,
      'items': snapshot.items
          .map((item) => item.toJson())
          .toList(growable: false),
    };
  }

  FavoriteEmotionSnapshot _decodeSnapshot(String rawContent) {
    final decoded = jsonDecode(rawContent);
    if (decoded is! Map) {
      return const FavoriteEmotionSnapshot();
    }

    final rawItems = decoded['items'];
    if (rawItems is! List) {
      return const FavoriteEmotionSnapshot();
    }

    final items = <FavoriteEmotionEntry>[];
    for (var index = 0; index < rawItems.length; index += 1) {
      final item = rawItems[index];
      if (item is! Map) {
        continue;
      }

      final normalizedItem = Map<String, dynamic>.from(item);
      final normalizedUrl = _normalizeUrl(
        normalizedItem['url']?.toString() ?? '',
      );
      if (normalizedUrl == null) {
        continue;
      }

      final addedAtEpochMs =
          (normalizedItem['addedAtEpochMs'] as num?)?.toInt() ?? 0;
      final rawId = normalizedItem['id']?.toString().trim();
      final title = normalizedItem['title']?.toString().trim();
      items.add(
        FavoriteEmotionEntry(
          id: rawId != null && rawId.isNotEmpty
              ? rawId
              : 'legacy_${addedAtEpochMs}_$index',
          title: title != null && title.isNotEmpty
              ? title
              : _buildTitleFromUrl(normalizedUrl),
          url: normalizedUrl,
          addedAtEpochMs: addedAtEpochMs,
        ),
      );
    }

    return FavoriteEmotionSnapshot(
      items: List<FavoriteEmotionEntry>.unmodifiable(items),
    );
  }

  Future<void> _writeAtomically(File file, String content) async {
    final tempFile = File('${file.path}.tmp');
    await tempFile.writeAsString(content, flush: true);

    try {
      if (await file.exists()) {
        await file.delete();
      }
      await tempFile.rename(file.path);
    } catch (_) {
      await file.writeAsString(content, flush: true);
      if (await tempFile.exists()) {
        try {
          await tempFile.delete();
        } catch (_) {
          // Best effort cleanup only.
        }
      }
    }
  }
}
