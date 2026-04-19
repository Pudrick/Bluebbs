// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'single_follower.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SingleFollower _$SingleFollowerFromJson(Map<String, dynamic> json) =>
    SingleFollower(
      id: (json['id'] as num).toInt(),
      followTimeStampNum: (json['updateTime'] as num).toInt(),
      followerPuid: (json['uid'] as num).toInt(),
      myPuid: (json['buddyPuid'] as num).toInt(),
      followerName: json['username'] as String,
      avatarUrlStr: json['header'] as String,
      followedEachOtherNum: (json['level'] as num).toInt(),
      theirFans: (json['fansNum'] as num).toInt(),
      formatTime: json['formatTime'] as String,
    );

Map<String, dynamic> _$SingleFollowerToJson(SingleFollower instance) =>
    <String, dynamic>{
      'id': instance.id,
      'updateTime': instance.followTimeStampNum,
      'uid': instance.followerPuid,
      'buddyPuid': instance.myPuid,
      'username': instance.followerName,
      'header': instance.avatarUrlStr,
      'level': instance.followedEachOtherNum,
      'fansNum': instance.theirFans,
      'formatTime': instance.formatTime,
    };
