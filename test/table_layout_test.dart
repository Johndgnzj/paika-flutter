import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:paika/utils/table_layout.dart';

void main() {
  // 牌局畫面可用區域（扣掉 AppBar）與底部安全區
  final cases = <String, (Size, double)>{
    '手機直向 375×700': (const Size(375, 700), 34),
    '小手機直向 320×500': (const Size(320, 500), 0),
    '平板直向 768×968': (const Size(768, 968), 20),
    '手機橫向 812×319': (const Size(812, 319), 21),
    '平板橫向 1024×700': (const Size(1024, 700), 20),
  };

  cases.forEach((name, c) {
    final (size, inset) = c;
    test('$name：卡片不超出畫面、彼此不重疊、不蓋住中央按鈕', () {
      final layout = TableLayout.compute(size, bottomInset: inset);
      final rects = layout.seatRects;
      const eps = 0.5;

      for (final r in rects) {
        expect(r.left, greaterThanOrEqualTo(TableLayout.minMargin - eps));
        expect(r.top, greaterThanOrEqualTo(TableLayout.minMargin - eps));
        expect(r.right, lessThanOrEqualTo(size.width - TableLayout.minMargin + eps));
        expect(r.bottom,
            lessThanOrEqualTo(size.height - TableLayout.minMargin - inset + eps));
        expect(r.overlaps(layout.centerButtonsRect), isFalse,
            reason: 'seat $r vs center ${layout.centerButtonsRect}');
      }
      for (var i = 0; i < 4; i++) {
        for (var j = i + 1; j < 4; j++) {
          expect(rects[i].overlaps(rects[j]), isFalse,
              reason: 'seat $i ${rects[i]} vs seat $j ${rects[j]}');
        }
      }
    });
  });

  test('左右卡片垂直置中、上下卡片與中心等距', () {
    final layout = TableLayout.compute(const Size(375, 700), bottomInset: 0);
    final rects = layout.seatRects;
    expect(rects[0].center.dy, closeTo(350, 0.5));
    expect(rects[2].center.dy, closeTo(350, 0.5));
    expect(350 - rects[1].bottom, closeTo(rects[3].top - 350, 0.5));
  });
}
