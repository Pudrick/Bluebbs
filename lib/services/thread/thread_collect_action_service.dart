import 'dart:convert';
import 'dart:io';

import 'package:bluefish/network/api_config.dart';
import 'package:http/http.dart' as http;

enum ThreadCollectActionStatus { success, failure }

class ThreadCollectActionResult {
  final ThreadCollectActionStatus status;
  final String? message;

  const ThreadCollectActionResult._({required this.status, this.message});

  const ThreadCollectActionResult.success([String? message])
    : this._(status: ThreadCollectActionStatus.success, message: message);

  const ThreadCollectActionResult.failure([String? message])
    : this._(status: ThreadCollectActionStatus.failure, message: message);

  bool get isSuccess => status == ThreadCollectActionStatus.success;
}

class ThreadCollectActionService {
  static const String _collectPath = 'threads/threadCollectAdd';
  static const String _uncollectPath = 'threads/threadCollectRemove';
  static const String _collectFailureMessage = '收藏失败，请稍后重试。';
  static const String _uncollectFailureMessage = '取消收藏失败，请稍后重试。';

  final http.Client _client;

  ThreadCollectActionService({required http.Client client}) : _client = client;

  Future<ThreadCollectActionResult> collectThread({required String tid}) {
    return _submitAction(
      path: _collectPath,
      tid: tid,
      expectedData: '1',
      failureMessage: _collectFailureMessage,
    );
  }

  Future<ThreadCollectActionResult> uncollectThread({required String tid}) {
    return _submitAction(
      path: _uncollectPath,
      tid: tid,
      expectedData: '0',
      failureMessage: _uncollectFailureMessage,
    );
  }

  Future<ThreadCollectActionResult> _submitAction({
    required String path,
    required String tid,
    required String expectedData,
    required String failureMessage,
  }) async {
    final normalizedTid = tid.trim();
    final parsedTid = int.tryParse(normalizedTid);
    if (parsedTid == null || parsedTid <= 0) {
      return ThreadCollectActionResult.failure(failureMessage);
    }

    try {
      final response = await _client.post(
        Uri.parse(ApiConfig.apiPath(path)),
        headers: const <String, String>{
          'content-type': 'application/x-www-form-urlencoded; charset=UTF-8',
        },
        body: <String, String>{'tid': parsedTid.toString()},
      );

      if (response.statusCode != HttpStatus.ok) {
        return ThreadCollectActionResult.failure(failureMessage);
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return ThreadCollectActionResult.failure(failureMessage);
      }

      final rootStatus = _parseInt(decoded['status']);
      final result = decoded['result'];
      if (rootStatus != HttpStatus.ok || result is! Map) {
        return ThreadCollectActionResult.failure(failureMessage);
      }

      final resultStatus = _parseInt(result['status']);
      final resultData = '${result['data'] ?? ''}'.trim();
      if (resultStatus == HttpStatus.ok && resultData == expectedData) {
        return const ThreadCollectActionResult.success();
      }

      final message = _extractFailureMessage(result['msg']);
      if (message != null && message.isNotEmpty) {
        return ThreadCollectActionResult.failure(message);
      }

      return ThreadCollectActionResult.failure(failureMessage);
    } on FormatException {
      return ThreadCollectActionResult.failure(failureMessage);
    } on http.ClientException {
      return ThreadCollectActionResult.failure(failureMessage);
    } on SocketException {
      return ThreadCollectActionResult.failure(failureMessage);
    }
  }

  static int? _parseInt(Object? value) {
    return switch (value) {
      int intValue => intValue,
      num numValue =>
        numValue == numValue.truncateToDouble() ? numValue.toInt() : null,
      String stringValue => int.tryParse(stringValue.trim()),
      _ => null,
    };
  }

  static String? _extractFailureMessage(Object? value) {
    if (value is String) {
      final normalized = value.trim();
      return normalized.isEmpty ? null : normalized;
    }

    return null;
  }
}
