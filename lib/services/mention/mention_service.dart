import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class MentionService<T> {
  final String apiPath;
  final T Function(Map<String, dynamic>) fromJson;
  final Map<String, String> defaultQueryParameters;
  final String responseRootKey;
  final String _baseUrl;
  final http.Client _client;

  MentionService({
    required this.apiPath,
    required this.fromJson,
    required http.Client client,
    this.defaultQueryParameters = const {},
    this.responseRootKey = 'data',
    String? baseUrl,
  }) : _baseUrl = baseUrl ?? "https://bbs.hupu.com/pcmapi/pc/space/v1/$apiPath",
       _client = client;

  Future<({List<T> newList, List<T> oldList, String pageStr, bool hasNextPage})>
  getList({
    String? currentPageStr,
    Map<String, String> queryParameters = const {},
  }) async {
    final baseUri = Uri.parse(_baseUrl);
    final url = baseUri.replace(
      queryParameters: {
        ...defaultQueryParameters,
        ...queryParameters,
        if (currentPageStr != null) 'pageStr': currentPageStr,
      },
    );
    final response = await _client.get(url);
    if (response.statusCode != 200) {
      throw const HttpException("Failed to get http response.");
    }
    final rawJson = jsonDecode(response.body) as Map<String, dynamic>;
    final payload = _extractPayload(rawJson);

    List<T> parseList(dynamic list) {
      return (list as List?)
              ?.map((json) => fromJson(json as Map<String, dynamic>))
              .toList() ??
          [];
    }

    final String pageStr = payload['pageStr']?.toString() ?? '';
    final bool hasNextPage = _readBool(payload['hasNextPage']);
    return (
      newList: parseList(payload['newList']),
      oldList: parseList(payload['hisList']),
      pageStr: pageStr,
      hasNextPage: hasNextPage,
    );
  }

  Map<String, dynamic> _extractPayload(Map<String, dynamic> rawJson) {
    final preferredPayload = rawJson[responseRootKey];
    if (preferredPayload is Map<String, dynamic>) {
      return preferredPayload;
    }

    final dataPayload = rawJson['data'];
    if (dataPayload is Map<String, dynamic>) {
      return dataPayload;
    }

    final resultPayload = rawJson['result'];
    if (resultPayload is Map<String, dynamic>) {
      return resultPayload;
    }

    throw const FormatException('Invalid mention list payload.');
  }

  bool _readBool(Object? value) {
    return switch (value) {
      bool typedValue => typedValue,
      num typedValue => typedValue != 0,
      String typedValue =>
        typedValue == '1' || typedValue.toLowerCase() == 'true',
      _ => false,
    };
  }
}
