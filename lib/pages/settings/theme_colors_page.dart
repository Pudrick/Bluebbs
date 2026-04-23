import 'package:bluefish/models/app_settings.dart';
import 'package:bluefish/theme/theme_color_options.dart';
import 'package:bluefish/viewModels/app_settings_view_model.dart';
import 'package:bluefish/widgets/common/color_picker_dialog.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class ThemeColorsPage extends StatelessWidget {
  const ThemeColorsPage({super.key});

  Future<void> _openCustomThemeColorDialog(
    BuildContext context, {
    required AppSettingsViewModel settingsViewModel,
  }) async {
    final result = await showColorPickerDialog(
      context: context,
      title: '自定义主题色',
      initialColor: settingsViewModel.settings.seedColor,
      initialMode: ColorPickerDialogMode.custom,
    );
    final color = result?.color;
    if (color == null) {
      return;
    }

    await settingsViewModel.updateSeedColor(color.toARGB32());
  }

  String _themeColorSummary(AppSettings settings) {
    final selectedThemeColorOption = findPredefinedThemeColorOptionByValue(
      settings.seedColorValue,
    );
    if (selectedThemeColorOption != null) {
      return selectedThemeColorOption.name;
    }

    return '自定义 · #${colorToHex(settings.seedColor).toUpperCase()}';
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppSettingsViewModel>(
      builder: (context, settingsViewModel, _) {
        final settings = settingsViewModel.settings;
        final isCustomThemeSelected =
            findPredefinedThemeColorOptionByValue(settings.seedColorValue) ==
            null;

        return Scaffold(
          appBar: AppBar(title: const Text('主题色')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              _ThemeColorsSection(
                title: '主题色',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _ThemeColorPreviewDot(color: settings.seedColor),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '当前：${_themeColorSummary(settings)}',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '点击预设主题色可直接切换，自定义会打开颜色选择器。',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final option in predefinedThemeColorOptions)
                          _ThemeColorChip(
                            optionId: option.id,
                            name: option.name,
                            colorValue: option.colorValue,
                            selected:
                                settings.seedColorValue == option.colorValue,
                            trailingIcon:
                                settings.seedColorValue == option.colorValue
                                ? Icons.check_rounded
                                : null,
                            onTap: () {
                              settingsViewModel.updateSeedColor(
                                option.colorValue,
                              );
                            },
                          ),
                        _ThemeColorChip(
                          optionId: 'custom',
                          name: '自定义',
                          colorValue: settings.seedColorValue,
                          selected: isCustomThemeSelected,
                          trailingIcon: isCustomThemeSelected
                              ? Icons.check_rounded
                              : Icons.edit_outlined,
                          onTap: () {
                            _openCustomThemeColorDialog(
                              context,
                              settingsViewModel: settingsViewModel,
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ThemeColorsSection extends StatelessWidget {
  final String title;
  final Widget child;

  const _ThemeColorsSection({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 12),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 26, 16, 16),
            child: child,
          ),
        ),
        Positioned(
          left: 18,
          top: 0,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            color: theme.scaffoldBackgroundColor,
            child: Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ThemeColorPreviewDot extends StatelessWidget {
  final Color color;

  const _ThemeColorPreviewDot({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: Theme.of(
            context,
          ).colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
    );
  }
}

class _ThemeColorChip extends StatelessWidget {
  final String optionId;
  final String name;
  final int colorValue;
  final bool selected;
  final IconData? trailingIcon;
  final VoidCallback onTap;

  const _ThemeColorChip({
    required this.optionId,
    required this.name,
    required this.colorValue,
    required this.selected,
    required this.trailingIcon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = Color(colorValue);
    final colorScheme = Theme.of(context).colorScheme;
    final selectedForegroundColor =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black87;
    final contentColor = selected
        ? selectedForegroundColor
        : colorScheme.onSurfaceVariant;

    return Material(
      key: ValueKey<String>('theme-colors-page-option-$optionId'),
      color: selected ? color : color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? selectedForegroundColor.withValues(alpha: 0.28)
                        : colorScheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                name,
                key: ValueKey<String>(
                  'theme-colors-page-option-$optionId-label',
                ),
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: contentColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (trailingIcon != null) ...[
                const SizedBox(width: 8),
                Icon(
                  trailingIcon,
                  key: ValueKey<String>(
                    'theme-colors-page-option-$optionId-trailing',
                  ),
                  size: 16,
                  color: contentColor,
                  weight: 700,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
