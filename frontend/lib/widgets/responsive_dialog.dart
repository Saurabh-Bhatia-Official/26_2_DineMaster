import 'dart:math' as math;

import 'package:flutter/material.dart';

double responsiveDialogContentWidth(
  BuildContext context,
  double preferredWidth,
) {
  final media = MediaQuery.of(context);
  final availableWidth = media.size.width - media.viewInsets.horizontal - 80;
  return math.min(preferredWidth, math.max(0, availableWidth));
}

double responsiveDialogContentHeight(
  BuildContext context,
  double preferredHeight, {
  double reservedForChrome = 128,
}) {
  final media = MediaQuery.of(context);
  final availableHeight =
      media.size.height - media.viewInsets.vertical - 48 - reservedForChrome;
  return math.min(preferredHeight, math.max(0, availableHeight));
}
