import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart' as color_picker;

enum ColorPickerDialogMode { preset, custom }

class ColorPickerDialogResult {
  const ColorPickerDialogResult._({this.color, this.shouldClear = false});

  const ColorPickerDialogResult.color(Color color) : this._(color: color);

  const ColorPickerDialogResult.clear() : this._(shouldClear: true);

  final Color? color;
  final bool shouldClear;
}

Future<ColorPickerDialogResult?> showColorPickerDialog({
  required BuildContext context,
  required Color initialColor,
  String title = '选择颜色',
  bool allowClear = false,
  ColorPickerDialogMode initialMode = ColorPickerDialogMode.preset,
}) {
  return showDialog<ColorPickerDialogResult>(
    context: context,
    builder: (dialogContext) => _ColorPickerDialog(
      title: title,
      initialColor: initialColor,
      allowClear: allowClear,
      initialMode: initialMode,
    ),
  );
}

Color? tryParseColorValue(String? value) {
  if (value == null) {
    return null;
  }

  final normalized = value.trim().toLowerCase();
  if (normalized.isEmpty) {
    return null;
  }

  final namedColor = _namedColors[normalized];
  if (namedColor != null) {
    return namedColor;
  }

  var hex = normalized;
  if (hex.startsWith('#')) {
    hex = hex.substring(1);
  } else if (hex.startsWith('0x')) {
    hex = hex.substring(2);
  }

  if (hex.length == 6) {
    hex = 'ff$hex';
  }

  if (hex.length != 8) {
    return null;
  }

  final intValue = int.tryParse(hex, radix: 16);
  if (intValue == null) {
    return null;
  }

  return Color(intValue);
}

String colorToHex(Color color) {
  final argbHex = color.toARGB32().toRadixString(16).padLeft(8, '0');
  return argbHex.substring(2).toLowerCase();
}

const Map<String, Color> _namedColors = {
  'transparent': Colors.transparent,
  'black': Colors.black,
  'white': Colors.white,
  'red': Colors.red,
  'pink': Colors.pink,
  'purple': Colors.purple,
  'deeppurple': Colors.deepPurple,
  'indigo': Colors.indigo,
  'blue': Colors.blue,
  'lightblue': Colors.lightBlue,
  'cyan': Colors.cyan,
  'teal': Colors.teal,
  'green': Colors.green,
  'lightgreen': Colors.lightGreen,
  'lime': Colors.lime,
  'yellow': Colors.yellow,
  'amber': Colors.amber,
  'orange': Colors.orange,
  'deeporange': Colors.deepOrange,
  'brown': Colors.brown,
  'grey': Colors.grey,
  'gray': Colors.grey,
  'bluegrey': Colors.blueGrey,
  'bluegray': Colors.blueGrey,
};

class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog({
    required this.title,
    required this.initialColor,
    required this.allowClear,
    required this.initialMode,
  });

  final String title;
  final Color initialColor;
  final bool allowClear;
  final ColorPickerDialogMode initialMode;

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late ColorPickerDialogMode _pickerMode;
  late Color _selectedColor;
  late final TextEditingController _hexController;

  @override
  void initState() {
    super.initState();
    _pickerMode = widget.initialMode;
    _selectedColor = widget.initialColor;
    _hexController = TextEditingController(text: colorToHex(_selectedColor));
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  void _updateSelectedColor(Color color) {
    setState(() {
      _selectedColor = color;
      _hexController.text = colorToHex(color);
    });
  }

  void _handleHexChanged(String value) {
    final parsedColor = tryParseColorValue(value);
    if (parsedColor == null) {
      return;
    }

    setState(() {
      _selectedColor = parsedColor;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: Text(widget.title),
      backgroundColor: colorScheme.surface,
      content: SingleChildScrollView(
        child: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('预设颜色'),
                    selected: _pickerMode == ColorPickerDialogMode.preset,
                    onSelected: (_) {
                      setState(() {
                        _pickerMode = ColorPickerDialogMode.preset;
                      });
                    },
                  ),
                  ChoiceChip(
                    label: const Text('自定义颜色'),
                    selected: _pickerMode == ColorPickerDialogMode.custom,
                    onSelected: (_) {
                      setState(() {
                        _pickerMode = ColorPickerDialogMode.custom;
                      });
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: _pickerMode == ColorPickerDialogMode.preset
                    ? color_picker.MaterialPicker(
                        key: const ValueKey('preset-picker'),
                        pickerColor: _selectedColor,
                        onColorChanged: (color) {
                          Navigator.of(
                            context,
                          ).pop(ColorPickerDialogResult.color(color));
                        },
                      )
                    : Column(
                        key: const ValueKey('custom-picker'),
                        children: [
                          color_picker.ColorPicker(
                            pickerColor: _selectedColor,
                            onColorChanged: _updateSelectedColor,
                            enableAlpha: false,
                            portraitOnly: true,
                            pickerAreaHeightPercent: 0.72,
                            labelTypes: const <color_picker.ColorLabelType>[],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              SizedBox(
                                width: 128,
                                child: TextFormField(
                                  controller: _hexController,
                                  onChanged: _handleHexChanged,
                                  decoration: const InputDecoration(
                                    labelText: 'HEX',
                                    border: OutlineInputBorder(),
                                    prefixText: '#',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: _selectedColor,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: colorScheme.outlineVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.allowClear) ...[
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(
                          context,
                        ).pop(const ColorPickerDialogResult.clear());
                      },
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('清除当前颜色'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colorScheme.error,
                        backgroundColor: colorScheme.errorContainer.withValues(
                          alpha: 0.2,
                        ),
                        side: BorderSide(
                          color: colorScheme.error.withValues(alpha: 0.28),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () {
                          Navigator.of(context).pop();
                        },
                        child: const Text('取消'),
                      ),
                      if (_pickerMode == ColorPickerDialogMode.custom) ...[
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () {
                            Navigator.of(context).pop(
                              ColorPickerDialogResult.color(_selectedColor),
                            );
                          },
                          child: const Text('确定'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
