import 'dart:convert';
import 'dart:io';

import 'package:bluefish/models/message/message_follower_list.dart';
import 'package:bluefish/network/api_config.dart';
import 'package:http/http.dart' as http;

class MessageFollowerListService {
  final http.Client _client;

  MessageFollowerListService({required http.Client client}) : _client = client;

  Future<MessageFollowerList> fetchList({
    required String puid,
    String? pageStr,
  }) async {
    final normalizedPuid = puid.trim();
    if (normalizedPuid.isEmpty) {
      throw ArgumentError.value(puid, 'puid', 'puid must not be empty.');
    }

    final uri =
        Uri.parse(
          ApiConfig.gamesApiPath('bplapi/inmail/msg/v1/getBuddyRemindList'),
        ).replace(
          queryParameters: <String, String>{
            'plat': '1',
            'pageStr': pageStr?.trim() ?? '',
            'puid': normalizedPuid,
          },
        );

    final response = await _client.get(uri);
    if (response.statusCode != 200) {
      throw const HttpException('Failed to fetch follower list payload.');
    }

    return parseMessageFollowerListFromBody(response.body);
  }
}

MessageFollowerList parseMessageFollowerListFromBody(String responseBody) {
  final decoded = jsonDecode(responseBody);
  if (decoded is! Map) {
    throw const FormatException('Invalid follower list payload root object.');
  }

  final root = Map<String, dynamic>.from(decoded);
  final status = root['status'];
  if (status != null) {
    final normalizedStatus = _tryReadInt(status);
    if (normalizedStatus != 200) {
      throw const FormatException(
        'Follower list payload status is not successful.',
      );
    }
  }

  final code = root['code'];
  if (code != null) {
    final normalizedCode = _tryReadInt(code);
    if (normalizedCode != 1 && normalizedCode != 200) {
      throw const FormatException(
        'Follower list payload code is not successful.',
      );
    }
  }

  final payload = root['result'] ?? root['data'] ?? root;
  if (payload is! Map) {
    throw const FormatException('Invalid follower list payload data object.');
  }

  return MessageFollowerList.fromPayload(Map<String, dynamic>.from(payload));
}

int? _tryReadInt(Object? value) {
  return switch (value) {
    int value => value,
    num value => value.toInt(),
    String value => int.tryParse(value.trim()),
    _ => null,
  };
}
