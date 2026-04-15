import 'package:json_annotation/json_annotation.dart';

import './single_result.dart';

part 'search_results.g.dart';

@JsonSerializable()
class QueryInfo {
  @JsonKey(name: 'q')
  final String searchWord;
  final String topicId;
  final String sortby;

  @JsonKey(name: 'page')
  final String pageStr;
  int get page => int.parse(pageStr);

  QueryInfo({
    required this.searchWord,
    required this.topicId,
    required this.sortby,
    required this.pageStr,
  });

  factory QueryInfo.fromJson(Map<String, dynamic> json) =>
      _$QueryInfoFromJson(json);

  Map<String, dynamic> toJson() => _$QueryInfoToJson(this);
}

@JsonSerializable(explicitToJson: true)
class SearchResultMetaData {
  final int count;
  final int totalPage;

  @JsonKey(name: 'type')
  final String displayType;
  final String? moreTitle;
  final String? moreSchema;

  @JsonKey(name: 'hasNextPage')
  final int hasNextPageNum;
  bool get hasNextPage => (hasNextPageNum != 0);

  @JsonKey(name: 'data')
  final List<SingleResult> results;

  SearchResultMetaData({
    required this.count,
    required this.totalPage,
    required this.displayType,
    required this.moreTitle,
    required this.moreSchema,
    required this.hasNextPageNum,
    required this.results,
  });

  factory SearchResultMetaData.fromJson(Map<String, dynamic> json) =>
      _$SearchResultMetaDataFromJson(json);

  Map<String, dynamic> toJson() => _$SearchResultMetaDataToJson(this);
}

@JsonSerializable(explicitToJson: true)
class SearchResults {
  @JsonKey(name: 'query')
  final QueryInfo queryInfo;

  @JsonKey(name: 'searchRes')
  final SearchResultMetaData metadata;

  int get totalResults => metadata.count;
  int get currentPage => queryInfo.page;
  int get totalPages => metadata.totalPage;
  bool get hasNextPage => metadata.hasNextPage;

  SearchResults({required this.queryInfo, required this.metadata});

  factory SearchResults.fromJson(Map<String, dynamic> json) =>
      _$SearchResultsFromJson(json);

  Map<String, dynamic> toJson() => _$SearchResultsToJson(this);
}
