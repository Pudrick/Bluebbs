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
  AppThemeColorOption(id: 'pine-green', name: '松林绿', colorValue: 0xFF0B6E4F),
  AppThemeColorOption(id: 'harbor-blue', name: '海湾蓝', colorValue: 0xFF005B99),
  AppThemeColorOption(id: 'amber-brown', name: '琥珀棕', colorValue: 0xFF8E4B10),
  AppThemeColorOption(id: 'berry-red', name: '莓果红', colorValue: 0xFF7A1F3D),
  AppThemeColorOption(id: 'dusk-purple', name: '暮雾紫', colorValue: 0xFF5A3E9E),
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
