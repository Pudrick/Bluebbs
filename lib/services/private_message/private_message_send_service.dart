import 'dart:convert';
import 'dart:io';

import 'package:bluefish/services/private_message/private_message_service_helper.dart';
import 'package:http/http.dart' as http;

class PrivateMessageSendException implements Exception {
  final String message;

  const PrivateMessageSendException(this.message);

  @override
  String toString() => message;
}

class PrivateMessageSendService {
  static const String _fallbackFailureMessage = '私信发送失败，请稍后重试。';
  static final Uri _baseUrl = Uri.parse(
    'https://my.hupu.com/pcmapi/pc/space/v1/sendPm',
  );

  final http.Client _client;

  PrivateMessageSendService({required http.Client client}) : _client = client;

  Future<void> sendMessage({required int puid, required String content}) async {
    if (puid <= 0) {
      throw const PrivateMessageSendException('私信目标无效，暂时无法发送。');
    }

    final normalizedContent = content.trim();
    if (normalizedContent.isEmpty) {
      throw const PrivateMessageSendException('请输入私信内容。');
    }

    http.Response response;
    try {
      response = await _client.post(
        _baseUrl,
        headers: privateMessageJsonHeaders,
        body: jsonEncode(<String, Object>{
          'content': normalizedContent,
          'puid': puid,
          'deviceId': '',
          'allowLink': '1',
        }),
      );
    } on http.ClientException {
      throw const PrivateMessageSendException(_fallbackFailureMessage);
    } on SocketException {
      throw const PrivateMessageSendException(_fallbackFailureMessage);
    }

    if (response.statusCode != HttpStatus.ok) {
      throw PrivateMessageSendException('私信发送失败（${response.statusCode}）。');
    }

    final payload = _decodeResponseBody(response.body);
    final code = _parseInt(payload['code']);
    final internalCode = payload['internalCode']?.toString().trim() ?? '';
    if (code == 1 && internalCode == 'PC000000') {
      return;
    }

    final message = payload['msg']?.toString().trim();
    throw PrivateMessageSendException(
      message == null || message.isEmpty ? _fallbackFailureMessage : message,
    );
  }

  Map<String, dynamic> _decodeResponseBody(String responseBody) {
    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is! Map<String, dynamic>) {
        throw const PrivateMessageSendException(_fallbackFailureMessage);
      }
      return decoded;
    } on FormatException {
      throw const PrivateMessageSendException(_fallbackFailureMessage);
    }
  }

  int? _parseInt(Object? value) {
    return switch (value) {
      int intValue => intValue,
      num numValue =>
        numValue == numValue.truncateToDouble() ? numValue.toInt() : null,
      String stringValue => int.tryParse(stringValue.trim()),
      _ => null,
    };
  }
}
