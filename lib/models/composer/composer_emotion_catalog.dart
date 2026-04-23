import 'package:flutter/foundation.dart';

@immutable
class ComposerEmotionCatalog {
  final List<ComposerEmotionCategory> categories;

  const ComposerEmotionCatalog({required this.categories});

  factory ComposerEmotionCatalog.fromJson(Map<String, dynamic> json) {
    final rawCategories = json['categories'];
    if (rawCategories is! List) {
      throw const ComposerEmotionCatalogException('表情配置缺少 categories 列表。');
    }

    final categories = rawCategories
        .map((item) {
          if (item is! Map) {
            return null;
          }
          final category = ComposerEmotionCategory.fromJson(
            Map<String, dynamic>.from(item),
          );
          return category.emotions.isEmpty ? null : category;
        })
        .whereType<ComposerEmotionCategory>()
        .toList(growable: false);

    if (categories.isEmpty) {
      throw const ComposerEmotionCatalogException('表情配置中没有可用的分类或表情。');
    }

    return ComposerEmotionCatalog(categories: categories);
  }
}

@immutable
class ComposerEmotionCategory {
  final String category;
  final List<ComposerEmotion> emotions;

  const ComposerEmotionCategory({
    required this.category,
    required this.emotions,
  });

  factory ComposerEmotionCategory.fromJson(Map<String, dynamic> json) {
    final rawEmotions = json['emotions'];
    final emotions = rawEmotions is! List
        ? const <ComposerEmotion>[]
        : rawEmotions
              .map((item) {
                if (item is! Map) {
                  return null;
                }
                return ComposerEmotion.fromJson(
                  Map<String, dynamic>.from(item),
                );
              })
              .whereType<ComposerEmotion>()
              .where((emotion) => emotion.url.isNotEmpty)
              .toList(growable: false);

    return ComposerEmotionCategory(
      category: json['category']?.toString().trim().isNotEmpty == true
          ? json['category']!.toString().trim()
          : '未命名分类',
      emotions: emotions,
    );
  }

  String get label => category.trim().isEmpty ? '未命名分类' : category.trim();

  String? get thumbnailUrl => emotions.isEmpty ? null : emotions.first.url;
}

@immutable
class ComposerEmotion {
  final String? id;
  final String title;
  final String url;

  const ComposerEmotion({this.id, required this.title, required this.url});

  factory ComposerEmotion.fromJson(Map<String, dynamic> json) {
    final rawId = json['id']?.toString().trim();
    final title = json['title']?.toString().trim() ?? '';
    final url = json['url']?.toString().trim() ?? '';
    if (url.isEmpty) {
      return const ComposerEmotion(title: '', url: '');
    }
    return ComposerEmotion(
      id: rawId == null || rawId.isEmpty ? null : rawId,
      title: title.isEmpty ? '未命名表情' : title,
      url: url,
    );
  }
}

class ComposerEmotionCatalogException implements Exception {
  final String message;

  const ComposerEmotionCatalogException(this.message);

  @override
  String toString() => 'ComposerEmotionCatalogException: $message';
}
