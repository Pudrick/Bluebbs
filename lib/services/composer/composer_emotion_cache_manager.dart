import 'package:cached_network_image_ce/cached_network_image.dart';

class ComposerEmotionCacheManager extends DefaultCacheManager {
  static final ComposerEmotionCacheManager instance =
      ComposerEmotionCacheManager._();

  ComposerEmotionCacheManager._()
    : super(stalePeriod: const Duration(days: 30), maxNrOfCacheObjects: 600);
}
