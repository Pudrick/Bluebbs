import 'dart:convert';
import 'dart:io';

import 'package:bluefish/models/message/unread_message_badge.dart';
import 'package:bluefish/network/api_config.dart';
import 'package:bluefish/services/user_home/current_user_profile_service.dart';
import 'package:http/http.dart' as http;

class UnreadMessageSchemaService {
  final http.Client _client;

  UnreadMessageSchemaService({required http.Client client}) : _client = client;

  Future<UnreadMessageBadgeCounts> fetchUnreadMessageBadgeCounts({
    required String puid,
  }) async {
    final normalizedPuid = puid.trim();
    if (normalizedPuid.isEmpty) {
      throw ArgumentError.value(puid, 'puid', 'puid must not be empty.');
    }

    final uri = Uri.parse(
      ApiConfig.gamesApiPath('bplapi/inmail/msg/v2/getSchema'),
    ).replace(queryParameters: <String, String>{'puid': normalizedPuid});
    final responses = await Future.wait<http.Response>([
      _client.get(uri),
      _client.get(CurrentUserProfileHttpService.currentUserReddotUri),
    ]);

    final schemaResponse = responses.first;
    if (schemaResponse.statusCode != 200) {
      throw const HttpException(
        'Failed to fetch unread message badge payload.',
      );
    }
    final privateMessageResponse = responses.last;
    if (privateMessageResponse.statusCode != 200) {
      throw const HttpException(
        'Failed to fetch private message unread payload.',
      );
    }

    return parseUnreadMessageBadgeCountsFromBody(schemaResponse.body).copyWith(
      privateMessageCount: parsePrivateMessageUnreadCountFromBody(
        privateMessageResponse.body,
      ),
    );
  }
}

UnreadMessageBadgeCounts parseUnreadMessageBadgeCountsFromBody(
  String responseBody,
) {
  final decoded = jsonDecode(responseBody);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException(
      'Invalid unread message badge payload root object.',
    );
  }

  final status = decoded['status'];
  if (status is! num || status.toInt() != 200) {
    throw const FormatException(
      'Unread message badge payload status is not successful.',
    );
  }

  final result = decoded['result'];
  if (result is! Map<String, dynamic>) {
    throw const FormatException(
      'Invalid unread message badge payload result object.',
    );
  }

  final schemaList = result['schema_list'];
  if (schemaList is! List) {
    throw const FormatException(
      'Invalid unread message badge payload schema list.',
    );
  }

  var lightCount = 0;
  var followCount = 0;
  var replyCount = 0;

  for (final entry in schemaList) {
    if (entry is! Map) {
      continue;
    }

    final map = Map<String, dynamic>.from(entry);
    final msgType = _readInt(map['msg_type']);
    final unreadCount = _readInt(map['unread_count']);
    if (msgType == null || unreadCount == null) {
      continue;
    }

    final safeUnreadCount = unreadCount < 0 ? 0 : unreadCount;
    switch (msgType) {
      case 1:
        lightCount += safeUnreadCount;
        break;
      case 2:
        followCount += safeUnreadCount;
        break;
      case 3:
        replyCount += safeUnreadCount;
        break;
    }
  }

  return UnreadMessageBadgeCounts(
    lightCount: lightCount,
    followCount: followCount,
    replyCount: replyCount,
    privateMessageCount: 0,
  );
}

int? _readInt(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  return null;
}
