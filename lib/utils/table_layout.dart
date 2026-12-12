import 'dart:math' as math;

import 'package:flutter/rendering.dart';

enum TableSlot { right, top, left, bottom, controls, lastRound }

/// 先量測中央按鈕，再把四張座位卡限制在互不相交的區域。
/// 每個子元件以 FittedBox 在可用空間不足時等比縮小。
class TableLayout extends MultiChildLayoutDelegate {
  TableLayout({this.phoneLandscape = false});

  final bool phoneLandscape;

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

  static double phoneCardHeightFor(double cardWidth) => cardWidth * 212 / 150;

  @override
  void performLayout(Size size) {
    if (phoneLandscape) {
      _layoutPhoneLandscape(size);
      return;
    }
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

    final leftOffset = Offset(
      sideInset(left.width),
      center.dy - left.height / 2,
    );
    final rightOffset = Offset(
      size.width - sideInset(right.width) - right.width,
      center.dy - right.height / 2,
    );
    positionChild(TableSlot.left, leftOffset);
    positionChild(TableSlot.right, rightOffset);

    if (hasChild(TableSlot.lastRound)) {
      final region = lastRoundRegion(size, [
        controls,
        Rect.fromLTWH(
          center.dx - top.width / 2,
          verticalInset,
          top.width,
          top.height,
        ),
        Rect.fromLTWH(
          center.dx - bottom.width / 2,
          size.height - verticalInset - bottom.height,
          bottom.width,
          bottom.height,
        ),
        leftOffset & left,
        rightOffset & right,
      ]);
      // 小卡以 FittedBox 包住：空間不足時等比縮小，貼齊所在區域靠外側的角落
      final badge = layoutChild(
        TableSlot.lastRound,
        BoxConstraints.loose(region.size),
      );
      final alignRight = region.center.dx >= center.dx;
      final alignBottom = region.center.dy > center.dy;
      positionChild(
        TableSlot.lastRound,
        Offset(
          alignRight ? region.right - badge.width : region.left,
          alignBottom ? region.bottom - badge.height : region.top,
        ),
      );
    }
  }

  /// 手機橫向依左、上、下、右排列；中央獨立保留按鈕欄。
  /// 四家使用完全相同的卡片尺寸，上下貼邊，左右維持垂直置中。
  void _layoutPhoneLandscape(Size size) {
    final controlsSize = layoutChild(
      TableSlot.controls,
      BoxConstraints(
        maxWidth: math.min(128, size.width * 0.2),
        maxHeight: math.max(0, size.height - 2 * minMargin),
      ),
    );
    final controls = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: controlsSize.width,
      height: controlsSize.height,
    );
    positionChild(TableSlot.controls, controls.topLeft);

    final cardWidth = cardWidthFor(size.width);
    final preferredSize = Size(
      cardWidth + 2 * cardMargin,
      phoneCardHeightFor(cardWidth) + 2 * cardMargin,
    );
    final availableWidth = math.max(
      0.0,
      (size.width - 2 * minMargin - controls.width - 4 * gap) / 4,
    );
    final scale = math.min(
      1.0,
      math.min(
        availableWidth / preferredSize.width,
        math.max(0, size.height - 2 * minMargin) / preferredSize.height,
      ),
    );
    final cardSize = preferredSize * scale;
    final groupWidth = 4 * cardSize.width + controls.width + 4 * gap;
    final startX = (size.width - groupWidth) / 2;
    final middleY = (size.height - cardSize.height) / 2;
    final positions = {
      TableSlot.left: Offset(startX, middleY),
      TableSlot.top: Offset(startX + cardSize.width + gap, minMargin),
      TableSlot.bottom: Offset(
        controls.right + gap,
        size.height - minMargin - cardSize.height,
      ),
      TableSlot.right: Offset(
        controls.right + cardSize.width + 2 * gap,
        middleY,
      ),
    };
    for (final entry in positions.entries) {
      layoutChild(entry.key, BoxConstraints.tight(cardSize));
      positionChild(entry.key, entry.value);
    }

    if (hasChild(TableSlot.lastRound)) {
      final region = lastRoundRegion(size, [
        controls,
        positions[TableSlot.top]! & cardSize,
        positions[TableSlot.bottom]! & cardSize,
        positions[TableSlot.left]! & cardSize,
        positions[TableSlot.right]! & cardSize,
      ]);
      final badge = layoutChild(
        TableSlot.lastRound,
        BoxConstraints.loose(region.size),
      );
      positionChild(
        TableSlot.lastRound,
        Offset(
          region.center.dx >= size.width / 2
              ? region.right - badge.width
              : region.left,
          region.center.dy > size.height / 2
              ? region.bottom - badge.height
              : region.top,
        ),
      );
    }
  }

  /// 「上一局」小卡最舒適的尺寸；可用區域比這小時小卡會等比縮小。
  static const Size lastRoundComfortSize = Size(80, 110);

  /// 找出「上一局」小卡可放的空白區域（不與座位卡、中央按鈕重疊）。
  /// [occupied] 依序為：中央按鈕、上、下、左、右座位。
  /// 依右上、左上、右下、左下的順序，取第一個放得下舒適尺寸的區域；
  /// 都放不下時取能讓小卡縮放比例最大的區域。
  static Rect lastRoundRegion(Size size, List<Rect> occupied) {
    final [controls, top, bottom, left, right] = occupied;
    const m = minMargin;
    const g = gap;
    final w = size.width;
    final h = size.height;
    final candidates =
        [
          // 右上：角落、上方座位與右方座位之間
          Rect.fromLTRB(top.right + g, m, w - m, right.top - g),
          Rect.fromLTRB(top.right + g, m, right.left - g, controls.top - g),
          // 左上
          Rect.fromLTRB(m, m, top.left - g, left.top - g),
          Rect.fromLTRB(left.right + g, m, top.left - g, controls.top - g),
          // 右下
          Rect.fromLTRB(bottom.right + g, right.bottom + g, w - m, h - m),
          Rect.fromLTRB(
            bottom.right + g,
            controls.bottom + g,
            right.left - g,
            h - m,
          ),
          // 左下
          Rect.fromLTRB(m, left.bottom + g, bottom.left - g, h - m),
          Rect.fromLTRB(
            left.right + g,
            controls.bottom + g,
            bottom.left - g,
            h - m,
          ),
          // 手機橫向的中央欄不放座位，可用按鈕上／下方的空間。
          Rect.fromLTRB(controls.left, m, controls.right, controls.top - g),
          Rect.fromLTRB(
            controls.left,
            controls.bottom + g,
            controls.right,
            h - m,
          ),
        ].where(
          (region) =>
              region.width > 0 &&
              region.height > 0 &&
              !occupied.any((rect) => rect.deflate(0.5).overlaps(region)),
        );

    double fit(Rect region) => math.min(
      1,
      math.min(
        region.width / lastRoundComfortSize.width,
        region.height / lastRoundComfortSize.height,
      ),
    );

    Rect? best;
    for (final region in candidates) {
      if (fit(region) >= 1) return region;
      if (best == null || fit(region) > fit(best)) best = region;
    }
    // 理論上至少有一個角落可用；萬一沒有，退回右上角的最小區域
    return best ??
        Rect.fromLTWH(
          w - m - lastRoundComfortSize.width / 2,
          m,
          lastRoundComfortSize.width / 2,
          lastRoundComfortSize.height / 2,
        );
  }

  static double _controlsLimit(double extent) =>
      extent - math.min(extent * 0.45, 2 * (seatReserve + gap + minMargin));

  @override
  bool shouldRelayout(covariant TableLayout oldDelegate) =>
      phoneLandscape != oldDelegate.phoneLandscape;
}
