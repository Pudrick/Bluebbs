import 'package:bluefish/models/message/single_follower.dart';
import 'package:json_annotation/json_annotation.dart';

part 'message_follower_list.g.dart';

@JsonSerializable()
class MessageFollowerList {
  final bool hasNextPage;
  final String pageStr;

  @JsonKey(name: 'newList')
  final List<SingleFollower>? newFollowerList;

  @JsonKey(name: 'hisList')
  final List<SingleFollower>? oldFollowerList;

  MessageFollowerList({
    required this.hasNextPage,
    required this.pageStr,
    this.newFollowerList,
    this.oldFollowerList,
  });

  List<SingleFollower> get newFollowers => newFollowerList ?? const [];

  List<SingleFollower> get oldFollowers => oldFollowerList ?? const [];

  factory MessageFollowerList.fromPayload(Map<String, dynamic> json) {
    return MessageFollowerList(
      hasNextPage: _parseFollowerListBool(
        json['hasNextPage'],
        fieldName: 'hasNextPage',
      ),
      pageStr: _parseFollowerListString(json['pageStr']),
      newFollowerList: _parseFollowerItems(json['newList']),
      oldFollowerList: _parseFollowerItems(json['hisList'] ?? json['hislist']),
    );
  }

  factory MessageFollowerList.fromJson(Map<String, dynamic> json) =>
      _$MessageFollowerListFromJson(json);
  Map<String, dynamic> toJson() => _$MessageFollowerListToJson(this);
}

bool _parseFollowerListBool(Object? value, {required String fieldName}) {
  switch (value) {
    case bool value:
      return value;
    case num value:
      return value != 0;
    case String value:
      final normalized = value.trim().toLowerCase();
      if (normalized == 'true' || normalized == '1') {
        return true;
      }
      if (normalized == 'false' || normalized == '0' || normalized.isEmpty) {
        return false;
      }
  }

  throw FormatException('Invalid follower list field: $fieldName.');
}

String _parseFollowerListString(Object? value) {
  if (value == null) {
    return '';
  }
  if (value is! String) {
    throw const FormatException('Invalid follower list field: pageStr.');
  }
  return value.trim();
}

List<SingleFollower> _parseFollowerItems(Object? rawItems) {
  if (rawItems is! List) {
    return const [];
  }

  return rawItems
      .whereType<Map>()
      .map((item) => SingleFollower.fromJson(Map<String, dynamic>.from(item)))
      .toList(growable: false);
}
