import 'package:bluefish/models/internal_settings.dart';
import 'package:json_annotation/json_annotation.dart';

part 'single_result.g.dart';

@JsonSerializable()
class ResultBadge {
  final String name;
  final String color;

  const ResultBadge({required this.name, required this.color});

  factory ResultBadge.fromJson(Map<String, dynamic> json) =>
      _$ResultBadgeFromJson(json);

  Map<String, dynamic> toJson() => _$ResultBadgeToJson(this);
}

@JsonSerializable()
class SingleResult {
  @JsonKey(name: 'id')
  final String tid;

  // don't know what are these field used for.
  final double score;
  final int scorePersonCount;
  final int show;
  final String moduleScore;
  final String? schemaDesc;
  final int reason;
  final String? reasonDesc;
  final String? highLightValue;

  @JsonKey(name: 'addTimeDisplay')
  final String publishTimeReadable;

  @JsonKey(name: 'lastPostTime')
  final String lastReplyTimeStamp;
  DateTime get lastReplyTime =>
      DateTime.fromMillisecondsSinceEpoch(int.parse(lastReplyTimeStamp) * 1000);

  @JsonKey(name: 'replies')
  final String repliesStr;
  int get replies => int.parse(repliesStr);

  @JsonKey(name: 'lights')
  final String lightsStr;
  int get lights => int.parse(lightsStr);

  @JsonKey(name: 'recNum')
  final String recommendsStr;
  int get recommends => int.parse(recommendsStr);

  @JsonKey(name: 'puid')
  final String puidStr;
  int get puid => int.parse(puidStr);

  @JsonKey(name: 'username')
  final String posterName;

  @JsonKey(name: 'header')
  final String avatarUrlStr;
  Uri get avatarUrl => Uri.parse(avatarUrlStr);

  @JsonKey(name: 'title')
  final String titleHtml;

  @JsonKey(name: 'content')
  final String? contentPeek;

  @JsonKey(name: 'isMovie')
  final String isMovieStr;
  bool get isMovie => (int.parse(isMovieStr) != 0);

  // TODO: make sure what the type is.
  final bool movie;

  // TODO: what type?
  @JsonKey(name: 'img')
  final String? image;

  final List<ResultBadge>? badge;

  // TODO: make sure what this is.
  @JsonKey(name: 'pic')
  final bool hasPicture;

  // TODO: what's this?
  final String isPic;

  @JsonKey(name: 'picture')
  final String peekPictureUriStr;
  Uri get peekPictureUri => Uri.parse(peekPictureUriStr);

  @JsonKey(name: 'link')
  final String proprietaryLinkStr;

  // maybe always same as proprietaryLink?
  @JsonKey(name: 'schema')
  final String proprietarySchemaStr;
  Uri get proprietaryLink => Uri.parse(proprietaryLinkStr);

  @JsonKey(name: 'isNews')
  final String isNewsStr;
  bool get isNews => (int.parse(isNewsStr) != 0);

  // what's these? search rank score?
  final String? basicScore;
  final String? ctrScore;
  final double opensearchFinalScore;
  final String? finalScore;
  final String textRelevanceScore;
  final String ctrModelScore;
  final String? ctr;
  final String? hotComment;
  final String? hotCommentSchema;
  final int listens;
  final String? podcastInfo;
  final String? attrValue;
  final String rec;
  @JsonKey(name: 'display_type')
  final String displayType;
  final String itemid;
  final String itemType;
  final String? extra;
  @JsonKey(name: 'high_light')
  final String? highLight;
  final String? wikiId;
  final String? wikiCategoryId;

  @JsonKey(name: 'addtime')
  final String postTimeStampStr;
  DateTime get postTime =>
      DateTime.fromMillisecondsSinceEpoch(int.parse(postTimeStampStr) * 1000);

  final String fid;
  bool get fidCorrect => (int.parse(fid) == mainTopicID);

  @JsonKey(name: 'forum_name')
  final String forumName;

  SingleResult({
    required this.tid,
    required this.score,
    required this.scorePersonCount,
    required this.show,
    required this.moduleScore,
    required this.schemaDesc,
    required this.reason,
    required this.reasonDesc,
    required this.highLightValue,
    required this.publishTimeReadable,
    required this.lastReplyTimeStamp,
    required this.repliesStr,
    required this.lightsStr,
    required this.recommendsStr,
    required this.puidStr,
    required this.posterName,
    required this.avatarUrlStr,
    required this.titleHtml,
    required this.contentPeek,
    required this.isMovieStr,
    required this.movie,
    required this.image,
    required this.badge,
    required this.hasPicture,
    required this.isPic,
    required this.peekPictureUriStr,
    required this.proprietaryLinkStr,
    required this.proprietarySchemaStr,
    required this.isNewsStr,
    required this.basicScore,
    required this.ctrScore,
    required this.opensearchFinalScore,
    required this.finalScore,
    required this.textRelevanceScore,
    required this.ctrModelScore,
    required this.ctr,
    required this.hotComment,
    required this.hotCommentSchema,
    required this.listens,
    required this.podcastInfo,
    required this.attrValue,
    required this.rec,
    required this.displayType,
    required this.itemid,
    required this.itemType,
    required this.extra,
    required this.highLight,
    required this.wikiId,
    required this.wikiCategoryId,
    required this.postTimeStampStr,
    required this.fid,
    required this.forumName,
  });

  factory SingleResult.fromJson(Map<String, dynamic> json) =>
      _$SingleResultFromJson(json);

  Map<String, dynamic> toJson() => _$SingleResultToJson(this);
}
