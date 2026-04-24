import 'package:bluefish/models/mention/mention_reply.dart';
import 'package:bluefish/network/api_config.dart';
import 'package:bluefish/services/mention/mention_service.dart';

class MentionMobileReplyService extends MentionService<MentionReply> {
  MentionMobileReplyService({required super.client})
    : super(
        apiPath: 'getMentionedReplyList',
        baseUrl: ApiConfig.gamesApiPath(
          'bplapi/inmail/msg/v2/getMentionedReplyList',
        ),
        fromJson: MentionReply.fromJson,
        defaultQueryParameters: const {'plat': '1', 'pageStr': ''},
        responseRootKey: 'result',
      );
}
