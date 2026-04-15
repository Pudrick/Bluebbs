// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'search_results.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

QueryInfo _$QueryInfoFromJson(Map<String, dynamic> json) => QueryInfo(
  searchWord: json['q'] as String,
  topicId: json['topicId'] as String,
  sortby: json['sortby'] as String,
  pageStr: json['page'] as String,
);

Map<String, dynamic> _$QueryInfoToJson(QueryInfo instance) => <String, dynamic>{
  'q': instance.searchWord,
  'topicId': instance.topicId,
  'sortby': instance.sortby,
  'page': instance.pageStr,
};

SearchResultMetaData _$SearchResultMetaDataFromJson(
  Map<String, dynamic> json,
) => SearchResultMetaData(
  count: (json['count'] as num).toInt(),
  totalPage: (json['totalPage'] as num).toInt(),
  displayType: json['type'] as String,
  moreTitle: json['moreTitle'] as String?,
  moreSchema: json['moreSchema'] as String?,
  hasNextPageNum: (json['hasNextPage'] as num).toInt(),
  results: (json['data'] as List<dynamic>)
      .map((e) => SingleResult.fromJson(e as Map<String, dynamic>))
      .toList(),
);

Map<String, dynamic> _$SearchResultMetaDataToJson(
  SearchResultMetaData instance,
) => <String, dynamic>{
  'count': instance.count,
  'totalPage': instance.totalPage,
  'type': instance.displayType,
  'moreTitle': instance.moreTitle,
  'moreSchema': instance.moreSchema,
  'hasNextPage': instance.hasNextPageNum,
  'data': instance.results.map((e) => e.toJson()).toList(),
};

SearchResults _$SearchResultsFromJson(Map<String, dynamic> json) =>
    SearchResults(
      queryInfo: QueryInfo.fromJson(json['query'] as Map<String, dynamic>),
      metadata: SearchResultMetaData.fromJson(
        json['searchRes'] as Map<String, dynamic>,
      ),
    );

Map<String, dynamic> _$SearchResultsToJson(SearchResults instance) =>
    <String, dynamic>{
      'query': instance.queryInfo.toJson(),
      'searchRes': instance.metadata.toJson(),
    };
