import 'dart:convert';

import 'package:bluefish/models/composer/thread_edit_restore_result.dart';
import 'package:bluefish/models/internal_settings.dart';
import 'package:bluefish/models/model_parsing.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

class ThreadEditPageException implements Exception {
  final String message;

  const ThreadEditPageException(this.message);

  @override
  String toString() => message;
}

class ThreadEditPageService {
  final http.Client _client;

  const ThreadEditPageService({required http.Client client}) : _client = client;

  static Uri buildEditPageUri({
    required String tid,
    int topicId = mainTopicID,
  }) {
    return Uri.parse('https://bbs.hupu.com/newpost/$topicId/${tid.trim()}');
  }

  Future<ThreadEditPostData> fetchEditPostData(String tid) async {
    final normalizedTid = tid.trim();
    if (normalizedTid.isEmpty) {
      throw const ThreadEditPageException('当前主贴缺少 tid，暂时无法编辑。');
    }

    final uri = buildEditPageUri(tid: normalizedTid);
    final response = await _client.get(
      uri,
      headers: const <String, String>{
        'accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      },
    );
    if (response.statusCode != 200) {
      throw ThreadEditPageException('编辑页加载失败（${response.statusCode}）。');
    }

    final document = html_parser.parse(response.body);
    final nextDataNode = document.getElementById('__NEXT_DATA__');
    if (nextDataNode == null || nextDataNode.text.trim().isEmpty) {
      throw const ThreadEditPageException('编辑页数据缺失，暂时无法恢复内容。');
    }

    final root = _decodeJsonMap(
      nextDataNode.text,
      failureMessage: '编辑页返回格式不正确，暂时无法恢复内容。',
    );
    final postData = _extractPostData(root);
    final formatMap = _parseFormatMap(postData['format']);
    final topic = _asMap(postData['topic']);

    return ThreadEditPostData(
      tid: parseString(postData['tid']),
      title: parseString(postData['title']),
      content: parseString(postData['content']),
      htmlV3: parseString(formatMap['htmlV3']),
      jsonV3: _parseNestedJsonMap(formatMap['jsonV3']),
      appJsonV3: _parseNestedNullableJsonMap(formatMap['appJsonV3']),
      imgList: _parseMapList(formatMap['imgList']),
      videoInfo: _parseNestedJsonMap(formatMap['videoInfo']),
      topicId: parseInt(topic['topicId'], fallback: mainTopicID),
      topicName: parseString(topic['name']),
      tagList: _parseMapList(postData['tagList']),
      zoneId: parseInt(postData['zoneId']),
      visibleRange: parseString(postData['visibleRange']),
    );
  }

  Map<String, dynamic> _extractPostData(Map<String, dynamic> root) {
    final props = _asMap(root['props']);
    final pageProps = _asMap(props['pageProps']);
    final vdata = _asMap(pageProps['vdata']);
    final postData = _asMap(vdata['postData']);
    if (postData.isEmpty) {
      throw const ThreadEditPageException('编辑页缺少主贴数据，暂时无法恢复内容。');
    }
    return postData;
  }

  Map<String, dynamic> _parseFormatMap(Object? rawValue) {
    if (rawValue == null) {
      return const <String, dynamic>{};
    }
    if (rawValue is Map<String, dynamic>) {
      return rawValue;
    }
    if (rawValue is Map) {
      return Map<String, dynamic>.from(rawValue);
    }

    final normalized = rawValue.toString().trim();
    if (normalized.isEmpty) {
      return const <String, dynamic>{};
    }

    return _decodeJsonMap(normalized, failureMessage: '编辑页格式字段解析失败，暂时无法恢复内容。');
  }

  Map<String, dynamic> _parseNestedJsonMap(Object? rawValue) {
    if (rawValue == null) {
      return const <String, dynamic>{};
    }
    if (rawValue is Map<String, dynamic>) {
      return rawValue;
    }
    if (rawValue is Map) {
      return Map<String, dynamic>.from(rawValue);
    }

    final normalized = rawValue.toString().trim();
    if (normalized.isEmpty) {
      return const <String, dynamic>{};
    }

    return _decodeJsonMap(normalized, failureMessage: '编辑页嵌套 JSON 结构解析失败。');
  }

  Map<String, dynamic>? _parseNestedNullableJsonMap(Object? rawValue) {
    if (rawValue == null) {
      return null;
    }
    final parsed = _parseNestedJsonMap(rawValue);
    return parsed.isEmpty ? null : parsed;
  }

  List<Map<String, dynamic>> _parseMapList(Object? rawValue) {
    if (rawValue is! List) {
      return const <Map<String, dynamic>>[];
    }

    return rawValue
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Map<String, dynamic> _decodeJsonMap(
    String rawValue, {
    required String failureMessage,
  }) {
    try {
      final decoded = jsonDecode(rawValue);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected JSON object.');
      }
      return decoded;
    } on FormatException {
      throw ThreadEditPageException(failureMessage);
    }
  }

  Map<String, dynamic> _asMap(Object? value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }
    return const <String, dynamic>{};
  }
}
