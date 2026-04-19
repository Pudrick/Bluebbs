// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'message_follower_list.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

MessageFollowerList _$MessageFollowerListFromJson(Map<String, dynamic> json) =>
    MessageFollowerList(
      hasNextPage: json['hasNextPage'] as bool,
      pageStr: json['pageStr'] as String,
      newFollowerList: (json['newList'] as List<dynamic>?)
          ?.map((e) => SingleFollower.fromJson(e as Map<String, dynamic>))
          .toList(),
      oldFollowerList: (json['hisList'] as List<dynamic>?)
          ?.map((e) => SingleFollower.fromJson(e as Map<String, dynamic>))
          .toList(),
    );

Map<String, dynamic> _$MessageFollowerListToJson(
  MessageFollowerList instance,
) => <String, dynamic>{
  'hasNextPage': instance.hasNextPage,
  'pageStr': instance.pageStr,
  'newList': instance.newFollowerList,
  'hisList': instance.oldFollowerList,
};
