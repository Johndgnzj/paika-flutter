import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

/// 單一座位卡片的定位（top 與 bottom 擇一使用）
class SeatPosition {
  final double left;
  final double? top;
  final double? bottom;

  const SeatPosition({required this.left, this.top, this.bottom});

  /// 以估算的卡片高度換算成畫面上的矩形（供檢查重疊／超出邊界）
  Rect toRect(Size area, double cardWidth, double cardHeight) {
    final t = top ?? (area.height - bottom! - cardHeight);
    return Rect.fromLTWH(left, t, cardWidth, cardHeight);
  }
}

/// 牌局畫面的版面計算（座位卡片尺寸與位置、中央按鈕排列）
///
/// 座位 0=右、1=上、2=左、3=下（逆時針即出牌順序）。
class TableLayout {
  static const double minMargin = 6.0;
  static const double maxCardWidth = 150.0;
  static const double minCardWidth = 60.0;

  /// Material Card 預設外距（左右各 4px），卡片實際佔用寬度 = cardWidth + 2 × cardMargin
  static const double cardMargin = 4.0;

  /// 卡片與中央按鈕之間的最小間距
  static const double gap = 8.0;

  final Size area;
  final bool isLandscape;
  final double cardWidth; // 卡片內容寬度（不含 Card 外距）
  final double cardHeight; // 估算值（含 Card 外距）
  final double scaleFactor;
  final double textScale;
  final double centerScale;
  final List<SeatPosition> seats;

  const TableLayout._({
    required this.area,
    required this.isLandscape,
    required this.cardWidth,
    required this.cardHeight,
    required this.scaleFactor,
    required this.textScale,
    required this.centerScale,
    required this.seats,
  });

  /// 窄卡片時文字相對放大（與座位卡片內一致）
  static double textScaleFor(double scaleFactor) =>
      math.max(1.0, 1.2 - scaleFactor * 0.3);

  /// 卡片實際佔用寬度（含 Card 外距）
  double get outerWidth => cardWidth + 2 * cardMargin;

  /// 卡片高度估算：Card 外距 + padding + 風位 / 頭像 / 名稱 / 分數各行（含緩衝）。
  /// 係數依實際渲染量測校正（寧可略高，避免低估造成重疊）。
  static double estimateCardHeight(double cardWidth) {
    final s = cardWidth / maxCardWidth;
    return 12 + 46 * s + 168 * s * textScaleFor(s);
  }

  static double centerScaleFor(double width) => math.min(1.0, width / 400);

  /// 單顆中央按鈕的估計尺寸（四字標籤 + 圖示 + padding）
  static double centerButtonWidth(double scale) => 116 * scale;
  static double centerButtonHeight(double scale) => 44 * scale;

  /// 中央三顆按鈕的整體估計尺寸：直向排成一欄、橫向排成一列
  static Size centerButtonsSize(bool landscape, double scale) {
    final w = centerButtonWidth(scale);
    final h = centerButtonHeight(scale);
    return landscape
        ? Size(3 * w + 2 * 8 * scale, h)
        : Size(w, 3 * h + 2 * 8 * scale);
  }

  factory TableLayout.compute(Size area, {double bottomInset = 0}) {
    final w = area.width;
    final h = area.height;
    final isLandscape = w > h;
    final centerX = w / 2;
    final centerY = h / 2;
    final bottomMargin = minMargin + bottomInset;

    final centerScale = centerScaleFor(w);
    final center = centerButtonsSize(isLandscape, centerScale);
    final centerHalfH = center.height / 2;
    final centerHalfW = center.width / 2;

    // 卡片寬度：先依螢幕寬度決定，再依高度縮小，
    // 確保「上方卡片 + 中央按鈕 + 下方卡片」垂直方向放得下（手機橫放時尤其重要）。
    final maxCardHeight = math.min(
      centerY - centerHalfH - gap - minMargin,
      (h - centerY) - centerHalfH - gap - bottomMargin,
    );
    var cardWidth = math.min(w * 0.28, maxCardWidth);
    while (cardWidth > minCardWidth &&
        estimateCardHeight(cardWidth) > maxCardHeight) {
      cardWidth -= 1;
    }
    final scaleFactor = cardWidth / maxCardWidth;
    final textScale = textScaleFor(scaleFactor);
    final cardHeight = estimateCardHeight(cardWidth);
    final outerWidth = cardWidth + 2 * cardMargin;

    // 半徑：卡片與桌面中心的距離。左右卡片不可壓到中央按鈕。
    var radiusX = isLandscape
        ? math.max(outerWidth * 1.2, w * 0.35)
        : outerWidth * 0.6;
    if (!isLandscape) radiusX = math.max(radiusX, centerHalfW + gap);
    var radiusY = isLandscape
        ? math.max(cardWidth * 0.8, h * 0.35)
        : h * 0.33 * 0.6;
    radiusY = math.max(radiusY, centerHalfH + gap);

    // 上下卡片與中心等距（對稱）；下方卡片以 bottom 定位，實際高度再變也不會超出下緣。
    final edgeOffset = centerY - radiusY - cardHeight;
    final topCardTop = math.max(minMargin, edgeOffset);
    final bottomCardBottom = math.max(bottomMargin, edgeOffset);

    // 左右卡片垂直置中（用卡片高度而非寬度計算）
    final sideTop = (centerY - cardHeight / 2)
        .clamp(minMargin, math.max(minMargin, h - cardHeight - bottomMargin))
        .toDouble();

    double clampLeft(double left) => left
        .clamp(minMargin, math.max(minMargin, w - outerWidth - minMargin))
        .toDouble();

    final seats = <SeatPosition>[
      // 座位 0（右）
      SeatPosition(left: clampLeft(centerX + radiusX), top: sideTop),
      // 座位 1（上）
      SeatPosition(left: clampLeft(centerX - outerWidth / 2), top: topCardTop),
      // 座位 2（左）
      SeatPosition(
          left: clampLeft(centerX - outerWidth - radiusX), top: sideTop),
      // 座位 3（下）
      SeatPosition(
          left: clampLeft(centerX - outerWidth / 2), bottom: bottomCardBottom),
    ];

    return TableLayout._(
      area: area,
      isLandscape: isLandscape,
      cardWidth: cardWidth,
      cardHeight: cardHeight,
      scaleFactor: scaleFactor,
      textScale: textScale,
      centerScale: centerScale,
      seats: seats,
    );
  }

  /// 中央按鈕區的估計矩形
  Rect get centerButtonsRect {
    final size = centerButtonsSize(isLandscape, centerScale);
    return Rect.fromCenter(
      center: Offset(area.width / 2, area.height / 2),
      width: size.width,
      height: size.height,
    );
  }

  /// 各座位卡片的估計矩形
  List<Rect> get seatRects =>
      seats.map((s) => s.toRect(area, outerWidth, cardHeight)).toList();
}
