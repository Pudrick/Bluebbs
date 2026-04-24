import 'package:bluefish/models/mention/mention_reply.dart';
import 'package:bluefish/services/mention/mention_service.dart';

class MentionCommentService extends MentionService<MentionReply> {
  MentionCommentService({required super.client})
    : super(
        apiPath: 'getReplyRemindList',
        baseUrl: 'https://my.hupu.com/pcmapi/pc/space/v1/getReplyRemindList',
        fromJson: MentionReply.fromJson,
        defaultQueryParameters: const {'plat': '2'},
      );
}
