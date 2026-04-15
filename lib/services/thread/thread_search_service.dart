import 'dart:convert';
import 'dart:io';

import 'package:bluefish/models/internal_settings.dart';
import 'package:bluefish/models/search/search_results.dart';
import 'package:bluefish/models/search/thread_search_sort.dart';
import 'package:bluefish/utils/result.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart';
import 'package:http/http.dart' as http;

class ThreadSearchService {
  final http.Client _client;

  ThreadSearchService({required http.Client client}) : _client = client;

  Uri searchUrl({
    required String keyword,
    required ThreadSearchSort sortBy,
    int page = 1,
  }) {
    final normalizedPage = page < 1 ? 1 : page;

    return Uri.https('bbs.hupu.com', '/search').replace(
      queryParameters: {
        'q': keyword,
        'topicId': mainTopicID.toString(),
        'sortby': sortBy.queryValue,
        'page': normalizedPage.toString(),
      },
    );
  }

  Future<Result<SearchResults>> searchThreads({
    required String keyword,
    required ThreadSearchSort sortBy,
    int page = 1,
  }) async {
    try {
      final url = searchUrl(keyword: keyword, sortBy: sortBy, page: page);
      final response = await _client.get(url);

      if (response.statusCode != HttpStatus.ok) {
        return const Failure('搜索失败，请稍后重试。');
      }

      final rawData = _extractWindowDataMap(response.body);
      final results = SearchResults.fromJson(rawData);
      return Success(results);
    } on FormatException catch (e) {
      return Failure('解析搜索结果失败，请稍后重试。', e);
    } on Exception catch (e) {
      return Failure('搜索失败，请稍后重试。', e);
    }
  }

  Map<String, dynamic> _extractWindowDataMap(String html) {
    final document = parse(html);
    final scripts = document.getElementsByTagName('script');
    final payload = _extractWindowDataPayload(scripts);
    final decoded = jsonDecode(payload);

    if (decoded is! Map) {
      throw const FormatException('window.\$\$data is not a JSON object.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  String _extractWindowDataPayload(List<Element> scripts) {
    final markerPattern = RegExp(r'window\.\$\$data\s*=');

    for (final script in scripts) {
      final scriptText = script.text.trim();
      final marker = markerPattern.firstMatch(scriptText);
      if (marker == null) {
        continue;
      }

      var payload = scriptText.substring(marker.end).trim();
      if (payload.endsWith(';')) {
        payload = payload.substring(0, payload.length - 1).trimRight();
      }

      if (payload.isNotEmpty) {
        return payload;
      }
    }

    throw const FormatException('window.\$\$data not found in script tags.');
  }
}
