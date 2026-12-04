import 'dart:math' as math;

import 'package:flutter/rendering.dart';

enum TableSlot { right, top, left, bottom, controls }

/// 先量測中央按鈕，再把四張座位卡限制在互不相交的區域。
/// 每個子元件以 FittedBox 在可用空間不足時等比縮小。
class TableLayout extends MultiChildLayoutDelegate {
  static const double minMargin = 6;
  static const double maxCardWidth = 150;
  static const double cardMargin = 4;
  static const double gap = 8;
  static const double seatReserve = 64;

  static double cardWidthFor(double width) =>
      math.min(width * 0.28, maxCardWidth);

  static double centerScaleFor(double width) => math.min(1, width / 400);

  static double textScaleFor(double scaleFactor) =>
      math.max(1, 1.2 - scaleFactor * 0.3);

  @override
  void performLayout(Size size) {
    final center = size.center(Offset.zero);
    final landscape = size.width > size.height;
    final controlsSize = layoutChild(
      TableSlot.controls,
      BoxConstraints(
        maxWidth: _controlsLimit(size.width),
        maxHeight: _controlsLimit(size.height),
      ),
    );
    final controls = Rect.fromCenter(
      center: center,
      width: controlsSize.width,
      height: controlsSize.height,
    );
    positionChild(TableSlot.controls, controls.topLeft);

    final preferredCardWidth = cardWidthFor(size.width) + 2 * cardMargin;
    final verticalConstraints = BoxConstraints(
      maxWidth: math.max(
        0,
        math.min(preferredCardWidth, size.width - 2 * minMargin),
      ),
      maxHeight: math.max(0, controls.top - gap - minMargin),
    );
    final top = layoutChild(TableSlot.top, verticalConstraints);
    final bottom = layoutChild(TableSlot.bottom, verticalConstraints);

    // 左右座位需要同時避開中央按鈕、上方座位和下方座位。
    final middleWidth = math.max(
      controls.width,
      math.max(top.width, bottom.width),
    );
    final sideConstraints = BoxConstraints(
      maxWidth: math.max(
        0,
        math.min(
          preferredCardWidth,
          (size.width - middleWidth) / 2 - gap - minMargin,
        ),
      ),
      maxHeight: math.max(0, size.height - 2 * minMargin),
    );
    final left = layoutChild(TableSlot.left, sideConstraints);
    final right = layoutChild(TableSlot.right, sideConstraints);

    final preferredVerticalGap = size.height * (landscape ? 0.35 : 0.198);
    final verticalGap = math.max(
      preferredVerticalGap,
      controls.height / 2 + gap,
    );
    final verticalInset = math.max(
      minMargin,
      center.dy - verticalGap - math.max(top.height, bottom.height),
    );
    positionChild(
      TableSlot.top,
      Offset(center.dx - top.width / 2, verticalInset),
    );
    positionChild(
      TableSlot.bottom,
      Offset(
        center.dx - bottom.width / 2,
        size.height - verticalInset - bottom.height,
      ),
    );

    double sideInset(double width) {
      final radius = width * (landscape ? 1.2 : 0.6);
      final preferred = landscape
          ? math.max(radius, size.width * 0.35)
          : radius;
      final distance = math.max(preferred, middleWidth / 2 + gap);
      return math.max(minMargin, center.dx - distance - width);
    }

    positionChild(
      TableSlot.left,
      Offset(sideInset(left.width), center.dy - left.height / 2),
    );
    positionChild(
      TableSlot.right,
      Offset(
        size.width - sideInset(right.width) - right.width,
        center.dy - right.height / 2,
      ),
    );
  }

  static double _controlsLimit(double extent) =>
      extent - math.min(extent * 0.45, 2 * (seatReserve + gap + minMargin));

  @override
  bool shouldRelayout(covariant TableLayout oldDelegate) => false;
}
