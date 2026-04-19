import 'package:json_annotation/json_annotation.dart';

part 'single_follower.g.dart';

@JsonSerializable()
class SingleFollower {
  final int id;

  @JsonKey(name: 'updateTime')
  final int followTimeStampNum;
  DateTime get followTime =>
      DateTime.fromMillisecondsSinceEpoch(followTimeStampNum * 1000);

  @JsonKey(name: 'uid')
  final int followerPuid;

  @JsonKey(name: 'buddyPuid')
  final int myPuid;

  @JsonKey(name: 'username')
  final String followerName;

  @JsonKey(name: 'header')
  final String avatarUrlStr;
  Uri get avatarUrl => Uri.parse(avatarUrlStr);

  @JsonKey(name: 'level')
  final int followedEachOtherNum;
  bool get followedEachOther => (followedEachOtherNum == 1);

  @JsonKey(name: 'fansNum')
  final int theirFans;

  final String formatTime;

  String get relativeFollowTimeLabel {
    final normalized = formatTime.trim();
    if (normalized.isNotEmpty) {
      return normalized;
    }
    return '最近';
  }

  String get exactFollowTimeLabel {
    final year = followTime.year.toString().padLeft(4, '0');
    final month = followTime.month.toString().padLeft(2, '0');
    final day = followTime.day.toString().padLeft(2, '0');
    final hour = followTime.hour.toString().padLeft(2, '0');
    final minute = followTime.minute.toString().padLeft(2, '0');
    final second = followTime.second.toString().padLeft(2, '0');
    return '$year-$month-$day $hour:$minute:$second';
  }

  SingleFollower({
    required this.id,
    required this.followTimeStampNum,
    required this.followerPuid,
    required this.myPuid,
    required this.followerName,
    required this.avatarUrlStr,
    required this.followedEachOtherNum,
    required this.theirFans,
    required this.formatTime,
  });

  factory SingleFollower.fromJson(Map<String, dynamic> json) =>
      _$SingleFollowerFromJson(json);
  Map<String, dynamic> toJson() => _$SingleFollowerToJson(this);
}
