import 'package:flutter/material.dart';

@immutable
class AppThemeColorOption {
  final String id;
  final String name;
  final int colorValue;

  const AppThemeColorOption({
    required this.id,
    required this.name,
    required this.colorValue,
  });

  Color get color => Color(colorValue);
}

// Add new predefined theme colors here when needed.
const List<AppThemeColorOption>
predefinedThemeColorOptions = <AppThemeColorOption>[
  AppThemeColorOption(id: 'kiana-white', name: '琪宝白', colorValue: 0xFFFEFDFE),
  AppThemeColorOption(id: 'mei-purple', name: '芽衣紫', colorValue: 0xFF4C4980),
  AppThemeColorOption(id: 'bronya-gray', name: '板鸭灰', colorValue: 0xFFC7C5D0),
  AppThemeColorOption(id: 'seele-blue', name: '希儿蓝', colorValue: 0xFF1E2789),
  AppThemeColorOption(id: 'seele-red', name: '希儿红', colorValue: 0xFF961523),
  AppThemeColorOption(id: 'fuhua-gray', name: '符华灰', colorValue: 0xFF898BB1),
  AppThemeColorOption(id: 'hemiko-red', name: '姬子红', colorValue: 0xFF9E2519),
  AppThemeColorOption(id: 'kira-blue', name: '绮罗蓝', colorValue: 0xFFC3DDE7),
  AppThemeColorOption(id: 'elysia-pink', name: '爱莉粉', colorValue: 0xFFEDA3BF),
  AppThemeColorOption(id: 'rita-brown', name: '丽塔粽', colorValue: 0xFFB18168),
  AppThemeColorOption(id: 'mobius-green', name: '蛇蛇绿', colorValue: 0xFFB8C887),
  AppThemeColorOption(id: 'bianka-yellow', name: '呆鹅黄', colorValue: 0xFFEDDEB9),
  AppThemeColorOption(id: 'vita-gray', name: '小薇灰', colorValue: 0xFF858784),
  AppThemeColorOption(
    id: 'songque-yellow',
    name: '松雀黄',
    colorValue: 0xFFDBC2A8,
  ),
  AppThemeColorOption(id: 'senadina-red', name: '希娜红', colorValue: 0xFFEB6156),
  AppThemeColorOption(id: 'youyun-pink', name: '游云粉', colorValue: 0xFFE3B0BA),
];

AppThemeColorOption? findPredefinedThemeColorOptionByValue(int colorValue) {
  final normalizedColorValue = colorValue | 0xFF000000;
  for (final option in predefinedThemeColorOptions) {
    if (option.colorValue == normalizedColorValue) {
      return option;
    }
  }
  return null;
}
