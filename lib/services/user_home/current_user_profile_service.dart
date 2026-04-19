import 'dart:convert';
import 'dart:io';

import 'package:bluefish/models/current_user_profile.dart';
import 'package:http/http.dart' as http;

abstract class CurrentUserProfileService {
  Future<CurrentUserProfile> fetchCurrentUserProfile();
}

class CurrentUserProfileHttpService implements CurrentUserProfileService {
  static final Uri currentUserReddotUri = Uri.parse(
    'https://my.hupu.com/pcmapi/pc/space/v1/getReddot',
  );

  final http.Client _client;

  CurrentUserProfileHttpService({required http.Client client})
    : _client = client;

  @override
  Future<CurrentUserProfile> fetchCurrentUserProfile() async {
    final response = await _client.get(currentUserReddotUri);
    if (response.statusCode != 200) {
      throw const HttpException(
        'Failed to fetch current user profile payload.',
      );
    }

    return parseCurrentUserProfileFromBody(response.body);
  }
}

CurrentUserProfile parseCurrentUserProfileFromBody(
  String responseBody, {
  DateTime? now,
}) {
  final data = _parseCurrentUserReddotDataFromBody(responseBody);

  final userInfo = data['userInfo'];
  if (userInfo is! Map<String, dynamic>) {
    throw const FormatException(
      'Invalid current user profile payload userInfo object.',
    );
  }

  final username = _requireNonEmptyString(userInfo['username'], 'username');
  final avatarUrl = _requireNonEmptyString(userInfo['header'], 'header');
  final euid = _requireInt(data['euid'], 'euid');

  return CurrentUserProfile(
    username: username,
    avatarUrl: avatarUrl,
    euid: euid,
    updatedAtEpochMs: (now ?? DateTime.now()).millisecondsSinceEpoch,
  );
}

int parsePrivateMessageUnreadCountFromBody(String responseBody) {
  final data = _parseCurrentUserReddotDataFromBody(responseBody);
  final simpleReddots = data['simpleReddots'];
  if (simpleReddots is! List) {
    return 0;
  }

  var totalUnreadCount = 0;
  for (final reddotEntry in simpleReddots) {
    if (reddotEntry is! Map) {
      continue;
    }
    final subEntries = reddotEntry['sub'];
    if (subEntries is! List) {
      continue;
    }

    for (final subEntry in subEntries) {
      if (subEntry is! Map) {
        continue;
      }

      final block = _readOptionalString(subEntry['block']);
      final id = _readOptionalString(subEntry['id']);
      final matchesPrivateMessageReddot =
          block == 'pc.pc_pLetter' || id == 'pc_pLetter';
      if (!matchesPrivateMessageReddot) {
        continue;
      }

      totalUnreadCount += _parseNonNegativeInt(subEntry['content']);
    }
  }

  return totalUnreadCount;
}

Map<String, dynamic> _parseCurrentUserReddotDataFromBody(String responseBody) {
  final decoded = jsonDecode(responseBody);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException(
      'Invalid current user profile payload root object.',
    );
  }

  final code = decoded['code'];
  if (code is! num || code.toInt() != 1) {
    throw const FormatException(
      'Current user profile payload code is not successful.',
    );
  }

  final data = decoded['data'];
  if (data is! Map<String, dynamic>) {
    throw const FormatException(
      'Invalid current user profile payload data object.',
    );
  }

  return data;
}

String _requireNonEmptyString(Object? value, String fieldName) {
  if (value is! String) {
    throw FormatException('Invalid current user profile field: $fieldName.');
  }
  final normalized = value.trim();
  if (normalized.isEmpty) {
    throw FormatException('Empty current user profile field: $fieldName.');
  }
  return normalized;
}

int _requireInt(Object? value, String fieldName) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }

  throw FormatException('Invalid current user profile field: $fieldName.');
}

String? _readOptionalString(Object? value) {
  if (value is! String) {
    return null;
  }

  final normalized = value.trim();
  if (normalized.isEmpty) {
    return null;
  }

  return normalized;
}

int _parseNonNegativeInt(Object? value) {
  final normalized = switch (value) {
    int value => value,
    num value => value.toInt(),
    String value => int.tryParse(value.trim()),
    _ => null,
  };
  if (normalized == null || normalized < 0) {
    return 0;
  }
  return normalized;
}
