import 'dart:async';

import 'package:bluefish/data/local/app_database.dart';
import 'package:bluefish/network/http_client.dart';
import 'package:bluefish/services/composer/video_upload_config_service.dart';
import 'package:bluefish/services/composer/vote_crop_temp_file_service.dart';
import 'package:bluefish/services/media/media_save_service.dart';
import 'package:bluefish/services/message/message_follower_list_service.dart';
import 'package:bluefish/services/message/unread_message_schema_service.dart';
import 'package:bluefish/services/mention/mention_comment_service.dart';
import 'package:bluefish/services/mention/mention_light_service.dart';
import 'package:bluefish/services/mention/mention_mobile_reply_service.dart';
import 'package:bluefish/services/mention/mention_reply_service.dart';
import 'package:bluefish/services/private_message/private_message_detail_service.dart';
import 'package:bluefish/services/private_message/private_message_list_service.dart';
import 'package:bluefish/services/thread/reply_light_action_service.dart';
import 'package:bluefish/services/thread/reply_light_record_service.dart';
import 'package:bluefish/services/thread/reply_page_locator_cache_service.dart';
import 'package:bluefish/services/thread/reply_page_locator_service.dart';
import 'package:bluefish/services/thread/thread_detail_service.dart';
import 'package:bluefish/services/thread/thread_gift_service.dart';
import 'package:bluefish/services/thread/thread_collect_action_service.dart';
import 'package:bluefish/services/thread/thread_collect_status_service.dart';
import 'package:bluefish/services/thread/thread_list_service.dart';
import 'package:bluefish/services/thread/thread_recommend_action_service.dart';
import 'package:bluefish/services/thread/thread_report_service.dart';
import 'package:bluefish/services/thread/thread_reply_service.dart';
import 'package:bluefish/services/thread/thread_search_service.dart';
import 'package:bluefish/services/user_home/current_user_profile_service.dart';
import 'package:bluefish/services/user_home/user_home_service.dart';
import 'package:bluefish/services/vote/vote_service.dart';
import 'package:bluefish/viewModels/app_settings_view_model.dart';

class AppServices {
  final AppDatabase appDatabase;
  final ReplyLightActionService replyLightActionService;
  final ReplyLightRecordService replyLightRecordService;
  final ReplyPageLocatorCacheService replyPageLocatorCacheService;
  final ThreadDetailService threadDetailService;
  final ThreadGiftService threadGiftService;
  final ThreadCollectActionService threadCollectActionService;
  final ThreadCollectStatusService threadCollectStatusService;
  final ThreadRecommendActionService threadRecommendActionService;
  final ThreadReportService threadReportService;
  final ReplyPageLocatorService replyPageLocatorService;
  final ThreadListService threadListService;
  final ThreadSearchService threadSearchService;
  final ThreadReplyService threadReplyService;
  final UserHomeService userHomeService;
  final CurrentUserProfileHttpService currentUserProfileHttpService;
  final PrivateMessageListService privateMessageListService;
  final PrivateMessageDetailService privateMessageDetailService;
  final MentionReplyService mentionReplyService;
  final MentionMobileReplyService mentionMobileReplyService;
  final MentionCommentService mentionCommentService;
  final MentionLightService mentionLightService;
  final VoteService voteService;
  final MediaSaveService mediaSaveService;
  final MessageFollowerListService messageFollowerListService;
  final UnreadMessageSchemaService unreadMessageSchemaService;
  final VideoUploadConfigService videoUploadConfigService;

  const AppServices._({
    required this.appDatabase,
    required this.replyLightActionService,
    required this.replyLightRecordService,
    required this.replyPageLocatorCacheService,
    required this.threadDetailService,
    required this.threadGiftService,
    required this.threadCollectActionService,
    required this.threadCollectStatusService,
    required this.threadRecommendActionService,
    required this.threadReportService,
    required this.replyPageLocatorService,
    required this.threadListService,
    required this.threadSearchService,
    required this.threadReplyService,
    required this.userHomeService,
    required this.currentUserProfileHttpService,
    required this.privateMessageListService,
    required this.privateMessageDetailService,
    required this.mentionReplyService,
    required this.mentionMobileReplyService,
    required this.mentionCommentService,
    required this.mentionLightService,
    required this.voteService,
    required this.mediaSaveService,
    required this.messageFollowerListService,
    required this.unreadMessageSchemaService,
    required this.videoUploadConfigService,
  });

  static Future<AppServices> bootstrap({
    required AppHttpClient httpClient,
    required AppSettingsViewModel settingsViewModel,
    ReplyPageLocatorCacheService? replyPageLocatorCacheService,
  }) async {
    final cacheService =
        replyPageLocatorCacheService ?? ReplyPageLocatorCacheService();
    if (!cacheService.isInitialized) {
      await cacheService.ensureInitialized();
    }

    final appDatabase = AppDatabase();
    final threadDetailService = ThreadDetailService(client: httpClient);
    final videoUploadConfigService = VideoUploadConfigService(
      client: httpClient,
      refreshIntervalProvider: () => Duration(
        hours: settingsViewModel.settings.videoUploadConfigRefreshIntervalHours,
      ),
    );
    await videoUploadConfigService.ensureInitialized();
    unawaited(
      videoUploadConfigService.getConfig().then<void>(
        (_) {},
        onError: (_, __) {},
      ),
    );
    unawaited(const VoteCropTempFileService().cleanupExpiredFiles());

    return AppServices._(
      appDatabase: appDatabase,
      replyLightActionService: ReplyLightActionService(client: httpClient),
      replyLightRecordService: ReplyLightRecordService(
        dao: appDatabase.replyLightRecordDao,
      ),
      replyPageLocatorCacheService: cacheService,
      threadDetailService: threadDetailService,
      threadGiftService: ThreadGiftService(client: httpClient),
      threadCollectActionService: ThreadCollectActionService(
        client: httpClient,
      ),
      threadCollectStatusService: ThreadCollectStatusService(
        client: httpClient,
      ),
      threadRecommendActionService: ThreadRecommendActionService(
        client: httpClient,
      ),
      threadReportService: ThreadReportService(client: httpClient),
      replyPageLocatorService: ReplyPageLocatorService(
        client: httpClient,
        threadDetailService: threadDetailService,
        cacheService: cacheService,
        shouldWriteJumpLogs: () => settingsViewModel.settings.generateJumpLogs,
      ),
      threadListService: ThreadListService(client: httpClient),
      threadSearchService: ThreadSearchService(client: httpClient),
      threadReplyService: ThreadReplyService(client: httpClient),
      userHomeService: UserHomeService(client: httpClient),
      currentUserProfileHttpService: CurrentUserProfileHttpService(
        client: httpClient,
      ),
      privateMessageListService: PrivateMessageListService(client: httpClient),
      privateMessageDetailService: PrivateMessageDetailService(
        client: httpClient,
      ),
      mentionReplyService: MentionReplyService(client: httpClient),
      mentionMobileReplyService: MentionMobileReplyService(client: httpClient),
      mentionCommentService: MentionCommentService(client: httpClient),
      mentionLightService: MentionLightService(client: httpClient),
      voteService: VoteService(client: httpClient),
      mediaSaveService: MediaSaveService(client: httpClient),
      messageFollowerListService: MessageFollowerListService(
        client: httpClient,
      ),
      unreadMessageSchemaService: UnreadMessageSchemaService(
        client: httpClient,
      ),
      videoUploadConfigService: videoUploadConfigService,
    );
  }
}
