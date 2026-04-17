import 'dart:math' as math;

import 'package:flutter/material.dart';

const double _defaultSnackBarMaxWidth = 480;
const EdgeInsets _defaultSnackBarInsetPadding = EdgeInsets.fromLTRB(
  16,
  0,
  16,
  12,
);

void showFloatingSnackBar(
  BuildContext context,
  String message, {
  double maxWidth = _defaultSnackBarMaxWidth,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) {
    return;
  }

  final mediaQuery = MediaQuery.maybeOf(context);
  final double? width = switch (mediaQuery) {
    null => maxWidth,
    _ => _resolveSnackBarWidth(
      screenWidth: mediaQuery.size.width,
      maxWidth: maxWidth,
      horizontalInset:
          _defaultSnackBarInsetPadding.left +
          _defaultSnackBarInsetPadding.right,
    ),
  };

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        width: width,
      ),
    );
}

double? _resolveSnackBarWidth({
  required double screenWidth,
  required double maxWidth,
  required double horizontalInset,
}) {
  final availableWidth = screenWidth - horizontalInset;
  if (!availableWidth.isFinite || availableWidth <= 0) {
    return null;
  }

  return math.min(maxWidth, availableWidth);
}
