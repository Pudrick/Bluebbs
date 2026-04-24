import 'dart:async';

import 'package:bluefish/app/app_services.dart';
import 'package:bluefish/app/app_session.dart';
import 'package:bluefish/auth/auth_session_manager.dart';
import 'package:bluefish/auth/current_user_identity_controller.dart';
import 'package:bluefish/auth/current_user_identity_resolver.dart';
import 'package:bluefish/data/local/app_database.dart';
import 'package:bluefish/network/http_client.dart';
import 'package:bluefish/services/composer/video_upload_config_service.dart';
import 'package:bluefish/services/composer/emotion_config_file_service.dart';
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
import 'package:bluefish/userdata/thread_recommend_status_store.dart';
import 'package:bluefish/viewModels/app_settings_view_model.dart';
import 'package:bluefish/viewModels/composer_emotion_catalog_controller.dart';
import 'package:bluefish/viewModels/current_user_profile_view_model.dart';
import 'package:bluefish/viewModels/unread_message_badge_view_model.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

class AppProviderScope extends StatelessWidget {
  final AppSession appSession;
  final AppServices appServices;
  final AppSettingsViewModel settingsViewModel;
  final Widget child;

  const AppProviderScope({
    super.key,
    required this.appSession,
    required this.appServices,
    required this.settingsViewModel,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<AppSession>.value(value: appSession),
        ChangeNotifierProvider<AuthSessionManager>.value(
          value: appSession.authSessionManager,
        ),
        Provider<AppHttpClient>.value(value: appSession.httpClient),
        Provider<http.Client>.value(value: appSession.httpClient),
        Provider<AppDatabase>.value(value: appServices.appDatabase),
        Provider<ReplyLightActionService>.value(
          value: appServices.replyLightActionService,
        ),
        Provider<ReplyLightRecordService>.value(
          value: appServices.replyLightRecordService,
        ),
        Provider<ReplyPageLocatorCacheService>.value(
          value: appServices.replyPageLocatorCacheService,
        ),
        Provider<ThreadDetailService>.value(
          value: appServices.threadDetailService,
        ),
        Provider<ThreadGiftService>.value(value: appServices.threadGiftService),
        Provider<ThreadCollectActionService>.value(
          value: appServices.threadCollectActionService,
        ),
        Provider<ThreadCollectStatusService>.value(
          value: appServices.threadCollectStatusService,
        ),
        Provider<ThreadRecommendActionService>.value(
          value: appServices.threadRecommendActionService,
        ),
        Provider<ThreadReportService>.value(
          value: appServices.threadReportService,
        ),
        Provider<ReplyPageLocatorService>.value(
          value: appServices.replyPageLocatorService,
        ),
        Provider<ThreadListService>.value(value: appServices.threadListService),
        Provider<ThreadSearchService>.value(
          value: appServices.threadSearchService,
        ),
        Provider<ThreadReplyService>.value(
          value: appServices.threadReplyService,
        ),
        Provider<UserHomeService>.value(value: appServices.userHomeService),
        Provider<CurrentUserProfileHttpService>.value(
          value: appServices.currentUserProfileHttpService,
        ),
        Provider<PrivateMessageListService>.value(
          value: appServices.privateMessageListService,
        ),
        Provider<PrivateMessageDetailService>.value(
          value: appServices.privateMessageDetailService,
        ),
        Provider<MentionReplyService>.value(
          value: appServices.mentionReplyService,
        ),
        Provider<MentionMobileReplyService>.value(
          value: appServices.mentionMobileReplyService,
        ),
        Provider<MentionCommentService>.value(
          value: appServices.mentionCommentService,
        ),
        Provider<MentionLightService>.value(
          value: appServices.mentionLightService,
        ),
        Provider<VoteService>.value(value: appServices.voteService),
        Provider<MediaSaveService>.value(value: appServices.mediaSaveService),
        Provider<MessageFollowerListService>.value(
          value: appServices.messageFollowerListService,
        ),
        Provider<UnreadMessageSchemaService>.value(
          value: appServices.unreadMessageSchemaService,
        ),
        Provider<VideoUploadConfigService>.value(
          value: appServices.videoUploadConfigService,
        ),
        Provider<EmotionConfigFileService>(
          create: (_) => EmotionConfigFileService(),
        ),
        Provider<ThreadRecommendStatusStore>.value(
          value: threadRecommendStatusStore,
        ),
        ChangeNotifierProvider<AppSettingsViewModel>.value(
          value: settingsViewModel,
        ),
        ChangeNotifierProxyProvider<
          AppSettingsViewModel,
          ComposerEmotionCatalogController
        >(
          create: (_) => ComposerEmotionCatalogController(),
          update: (_, settingsViewModel, controller) {
            final resolvedController =
                controller ?? ComposerEmotionCatalogController();
            unawaited(
              resolvedController.bindSettingsViewModel(settingsViewModel),
            );
            return resolvedController;
          },
        ),
        ChangeNotifierProvider<CurrentUserProfileViewModel>(
          create: (context) {
            final viewModel = CurrentUserProfileViewModel(
              authSessionManager: context.read<AuthSessionManager>(),
              service: context.read<CurrentUserProfileHttpService>(),
            );
            unawaited(viewModel.initialize());
            return viewModel;
          },
        ),
        Provider<CurrentUserIdentityResolver>.value(
          value: const CurrentUserIdentityResolver(),
        ),
        ChangeNotifierProxyProvider3<
          AuthSessionManager,
          CurrentUserProfileViewModel,
          CurrentUserIdentityResolver,
          CurrentUserIdentityController
        >(
          create: (_) => CurrentUserIdentityController(),
          update:
              (
                _,
                authSessionManager,
                currentUserProfileViewModel,
                resolver,
                controller,
              ) {
                final resolvedController =
                    controller ?? CurrentUserIdentityController();
                resolvedController.update(
                  authSessionManager: authSessionManager,
                  currentUserProfileViewModel: currentUserProfileViewModel,
                  resolver: resolver,
                );
                return resolvedController;
              },
        ),
        ChangeNotifierProxyProvider3<
          UnreadMessageSchemaService,
          CurrentUserIdentityController,
          AppSettingsViewModel,
          UnreadMessageBadgeViewModel
        >(
          create: (_) => UnreadMessageBadgeViewModel(),
          update:
              (
                _,
                unreadMessageSchemaService,
                currentUserIdentityController,
                settingsViewModel,
                viewModel,
              ) {
                final resolvedViewModel =
                    viewModel ?? UnreadMessageBadgeViewModel();
                resolvedViewModel.update(
                  service: unreadMessageSchemaService,
                  identityController: currentUserIdentityController,
                  settingsViewModel: settingsViewModel,
                );
                return resolvedViewModel;
              },
        ),
      ],
      child: child,
    );
  }
}
