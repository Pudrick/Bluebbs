import 'dart:convert';
import 'dart:io';

import 'package:bluefish/models/model_parsing.dart';
import 'package:bluefish/models/vote.dart';
import 'package:bluefish/network/api_config.dart';
import 'package:http/http.dart' as http;

class VoteActionException implements Exception {
  final String message;

  const VoteActionException(this.message);

  @override
  String toString() => message;
}

class VoteService {
  static const String _voteFailureMessage = '投票失败，请稍后重试。';
  static const String _cancelVoteFailureMessage = '取消投票失败，请稍后重试。';
  static final Uri _voteUri = Uri.parse(
    'https://bbs.hupu.com/pcmapi/pc/bbs/v1/vote',
  );

  final http.Client _client;

  VoteService({required http.Client client}) : _client = client;

  // Request example:
  // https://bbs.mobileapi.hupu.com/3/8.0.80/bbsintapi/vote/v1/getVoteInfo?voteId=11124697
  Future<Vote> getVote(int voteId) async {
    final voteUrl = Uri.parse(
      ApiConfig.apiPath('bbsintapi/vote/v1/getVoteInfo', gatewayVersion: '3'),
    ).replace(queryParameters: <String, String>{'voteId': '$voteId'});
    final response = await _client.get(voteUrl);

    if (response.statusCode != 200) {
      throw Exception('Failed to get vote info: HTTP ${response.statusCode}.');
    }

    final voteJson = parseMap(jsonDecode(response.body));
    if (parseInt(voteJson['code']) != 200) {
      throw Exception(
        'Failed to get vote info: ${parseString(voteJson['msg'])}',
      );
      // TODO: handle exception with a typed error.
    }

    return Vote.fromJson(parseMap(voteJson['data']), voteId: voteId);
  }

  Future<Vote> voteFor(int voteId, List<int> optionSorts) {
    if (voteId <= 0) {
      return Future<Vote>.error(const VoteActionException('投票信息无效，请刷新后重试。'));
    }

    final normalizedSorts =
        optionSorts.where((sort) => sort > 0).toSet().toList(growable: false)
          ..sort();
    if (normalizedSorts.isEmpty) {
      return Future<Vote>.error(const VoteActionException('请先选择投票选项。'));
    }

    return _submitVoteAction(
      voteId: voteId,
      uri: _voteUri,
      body: jsonEncode(<String, Object>{
        'voteId': '$voteId',
        'sortList': normalizedSorts,
      }),
      failureMessage: _voteFailureMessage,
      isSuccess: (payload) =>
          parseInt(payload['code']) == 1 &&
          parseString(payload['internalCode']).trim() == 'PC000000',
    );
  }

  Future<Vote> cancelVote(int voteId) {
    if (voteId <= 0) {
      return Future<Vote>.error(const VoteActionException('投票信息无效，请刷新后重试。'));
    }

    return _submitVoteAction(
      voteId: voteId,
      uri: Uri.parse(ApiConfig.apiPath('bbsintapi/vote/v1/cancelVote')),
      body: jsonEncode(<String, int>{'voteId': voteId}),
      failureMessage: _cancelVoteFailureMessage,
      isSuccess: (payload) =>
          parseInt(payload['code']) == HttpStatus.ok &&
          parseString(payload['returnCode']).trim() == 'VT000000',
    );
  }

  Future<Vote> _submitVoteAction({
    required int voteId,
    required Uri uri,
    required String body,
    required String failureMessage,
    required bool Function(Map<String, dynamic> payload) isSuccess,
  }) async {
    http.Response response;
    try {
      response = await _client.post(
        uri,
        headers: const <String, String>{
          'accept': 'application/json, text/plain, */*',
          'content-type': 'application/json;charset=UTF-8',
        },
        body: body,
      );
    } on http.ClientException {
      throw VoteActionException(failureMessage);
    } on SocketException {
      throw VoteActionException(failureMessage);
    } on ArgumentError {
      throw VoteActionException(failureMessage);
    }

    if (response.statusCode != HttpStatus.ok) {
      throw VoteActionException(
        '${failureMessage.replaceFirst('。', '')}（${response.statusCode}）。',
      );
    }

    final payload = _decodeResponseBody(response.body, failureMessage);
    if (!isSuccess(payload)) {
      final message = parseNullableString(payload['msg'])?.trim();
      throw VoteActionException(
        message == null || message.isEmpty ? failureMessage : message,
      );
    }

    final data = payload['data'];
    if (data is! Map) {
      throw VoteActionException(failureMessage);
    }

    return Vote.fromJson(parseMap(data), voteId: voteId);
  }

  Map<String, dynamic> _decodeResponseBody(
    String responseBody,
    String failureMessage,
  ) {
    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is! Map<String, dynamic>) {
        throw VoteActionException(failureMessage);
      }
      return decoded;
    } on FormatException {
      throw VoteActionException(failureMessage);
    } on ArgumentError {
      throw VoteActionException(failureMessage);
    }
  }
}
