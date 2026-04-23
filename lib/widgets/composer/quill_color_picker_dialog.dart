import 'package:bluefish/widgets/common/color_picker_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;

Future<void> showComposerQuillColorPickerDialog({
  required BuildContext context,
  required quill.QuillController controller,
  required bool isBackground,
}) async {
  final result = await showColorPickerDialog(
    context: context,
    initialColor: _resolveCurrentColor(
      controller: controller,
      isBackground: isBackground,
    ),
    allowClear: true,
  );

  if (result == null) {
    return;
  }

  if (result.shouldClear) {
    controller.formatSelection(
      isBackground
          ? const quill.BackgroundAttribute(null)
          : const quill.ColorAttribute(null),
    );
    return;
  }

  final color = result.color;
  if (color == null) {
    return;
  }

  final hexValue = '#${colorToHex(color)}';
  controller.formatSelection(
    isBackground
        ? quill.BackgroundAttribute(hexValue)
        : quill.ColorAttribute(hexValue),
  );
}

Color _resolveCurrentColor({
  required quill.QuillController controller,
  required bool isBackground,
}) {
  final selectionStyle = controller.getSelectionStyle();
  final attributeKey = isBackground
      ? quill.Attribute.background.key
      : quill.Attribute.color.key;
  final attributeValue = selectionStyle.attributes[attributeKey]?.value;
  return tryParseColorValue(attributeValue?.toString()) ?? Colors.black;
}
