import 'dart:convert';
import 'dart:io';

import 'package:bluefish/network/api_config.dart';
import 'package:bluefish/utils/result.dart';
import 'package:http/http.dart' as http;

class ThreadCollectStatusService {
  static const String _collectStatusPath = 'threads/getThreadCollectStatus';
  static const String _requestFailureMessage = '收藏状态加载失败，请稍后重试。';

  final http.Client _client;

  ThreadCollectStatusService({required http.Client client}) : _client = client;

  Future<Result<bool>> getThreadCollectStatus({required String tid}) async {
    final normalizedTid = tid.trim();
    if (normalizedTid.isEmpty) {
      return const Failure<bool>(_requestFailureMessage);
    }

    final uri = Uri.parse(
      ApiConfig.apiPath(_collectStatusPath),
    ).replace(queryParameters: <String, String>{'tid': normalizedTid});

    try {
      final response = await _client.get(uri);
      if (response.statusCode != HttpStatus.ok) {
        return const Failure<bool>(_requestFailureMessage);
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return const Failure<bool>(_requestFailureMessage);
      }

      final status = _parseInteger(decoded['status']);
      if (status != HttpStatus.ok) {
        final errorMessage = _extractErrorMessage(decoded['error']);
        if (errorMessage != null && errorMessage.isNotEmpty) {
          return Failure<bool>(errorMessage);
        }
        return const Failure<bool>(_requestFailureMessage);
      }

      final data = decoded['data'];
      if (data is! Map) {
        return const Failure<bool>(_requestFailureMessage);
      }

      final isCollect = _parseInteger(data['is_collect']);
      if (isCollect != 0 && isCollect != 1) {
        return const Failure<bool>(_requestFailureMessage);
      }

      return Success<bool>(isCollect == 1);
    } on FormatException {
      return const Failure<bool>(_requestFailureMessage);
    } on http.ClientException {
      return const Failure<bool>(_requestFailureMessage);
    } on SocketException {
      return const Failure<bool>(_requestFailureMessage);
    }
  }

  static int? _parseInteger(Object? value) {
    return switch (value) {
      int intValue => intValue,
      num numValue =>
        numValue == numValue.truncateToDouble() ? numValue.toInt() : null,
      String stringValue => int.tryParse(stringValue.trim()),
      _ => null,
    };
  }

  static String? _extractErrorMessage(Object? errorValue) {
    if (errorValue == null) {
      return null;
    }

    if (errorValue is String) {
      final normalized = errorValue.trim();
      return normalized.isEmpty ? null : normalized;
    }

    if (errorValue is Map) {
      final messageKeys = <String>['message', 'msg', 'text', 'error'];
      for (final key in messageKeys) {
        final candidate = errorValue[key];
        if (candidate is String && candidate.trim().isNotEmpty) {
          return candidate.trim();
        }
      }
    }

    return null;
  }
}
