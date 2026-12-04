import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paika/models/player.dart';
import 'package:paika/providers/game_provider.dart';
import 'package:paika/screens/game_play_screen.dart';
import 'package:paika/widgets/multi_win_dialog.dart';
import 'package:paika/widgets/swap_position_dialog.dart';
import 'package:provider/provider.dart';

class _PendingReorderProvider extends GameProvider {
  final readyToSave = Completer<void>();
  int confirmations = 0;

  @override
  Future<void> reorderPlayers({
    required String gameId,
    required List<String> playerIds,
  }) async {
    confirmations++;
    await readyToSave.future;
    await super.reorderPlayers(gameId: gameId, playerIds: playerIds);
  }
}

Future<GameProvider> showGame(
  WidgetTester tester, {
  GameProvider? gameProvider,
  Size size = const Size(800, 600),
  EdgeInsets padding = EdgeInsets.zero,
  double textScale = 1,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  // 讓 MediaQuery 的螢幕尺寸與測試畫面一致（窄螢幕工具列依此判斷）
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final provider = gameProvider ?? GameProvider();
  addTearDown(provider.dispose);
  await provider.createGame(
    players: [
      'Alice',
      'Bob',
      'Charlie',
      'Diana',
    ].map((name) => Player(id: name, name: name, emoji: '🀄')).toList(),
  );
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: provider,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            padding: padding,
            viewPadding: padding,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: const GamePlayScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return provider;
}

Finder centerControl(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(Container)).first;

void main() {
  testWidgets('換位儲存中重複確認只提交一次', (tester) async {
    final provider = _PendingReorderProvider();
    await showGame(tester, gameProvider: provider);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('換位置'));
    await tester.pumpAndSettle();

    final dialog = find.byType(SwapPositionDialog);
    for (final name in ['Alice', 'Charlie', 'Bob', 'Alice']) {
      await tester.tap(find.descendant(of: dialog, matching: find.text(name)));
      await tester.pumpAndSettle();
    }
    final confirm = find.widgetWithText(ElevatedButton, '✓ 確認');
    await tester.tap(confirm);
    await tester.tap(confirm);
    await tester.pump();

    expect(provider.confirmations, 1);
    expect(tester.widget<ElevatedButton>(confirm).onPressed, isNull);

    provider.readyToSave.complete();
    await tester.pumpAndSettle();
    final game = provider.currentGame!;
    expect(dialog, findsNothing);
    expect(game.players.map((p) => p.id), ['Charlie', 'Alice', 'Bob', 'Diana']);
    expect(game.dealer.id, 'Alice');
    expect(game.events, hasLength(2));
  });

  const cases = [
    (Size(375, 756), EdgeInsets.only(bottom: 34), 1.0),
    (Size(320, 556), EdgeInsets.zero, 1.0),
    (Size(768, 1024), EdgeInsets.only(bottom: 20), 1.0),
    (Size(812, 375), EdgeInsets.only(left: 24, right: 24, bottom: 21), 1.0),
    (Size(1024, 756), EdgeInsets.only(bottom: 20), 1.0),
    (Size(500, 400), EdgeInsets.zero, 1.0),
    (Size(812, 375), EdgeInsets.only(bottom: 21), 2.0),
    (Size(414, 600), EdgeInsets.zero, 2.0),
  ];

  for (final (size, safeInset, textScale) in cases) {
    testWidgets('座位和按鈕不重疊：$size，文字倍率 $textScale', (tester) async {
      final provider = await showGame(
        tester,
        size: size,
        padding: safeInset,
        textScale: textScale,
      );
      final bounds = Rect.fromLTRB(
        safeInset.left,
        tester.getBottomLeft(find.byType(AppBar)).dy,
        size.width - safeInset.right,
        size.height - safeInset.bottom,
      ).inflate(0.5);
      List<Rect> cardRects() => tester
          .widgetList<Card>(find.byType(Card))
          .map((card) => tester.getRect(find.byWidget(card)))
          .toList();

      // 開局時四張卡同高，上下、左右對稱
      final initial = cardRects();
      final tableCenterY = bounds.center.dy;
      expect(initial[0].center.dy, closeTo(tableCenterY, 0.5));
      expect(initial[2].center.dy, closeTo(tableCenterY, 0.5));
      expect(
        initial[3].top - tableCenterY,
        closeTo(tableCenterY - initial[1].bottom, 0.5),
      );

      // 一炮多響後「上一局」小卡最高（兩位贏家＋放槍者），也不能遮住座位或按鈕
      await provider.recordMultiWin(
        winnerIds: ['Bob', 'Charlie'],
        loserId: 'Diana',
        taiMap: {'Bob': 1, 'Charlie': 2},
        flowerMap: {},
      );
      await tester.pumpAndSettle();
      final cards = cardRects();
      final controls = [
        '流局',
        '一炮多響',
        '數位骰子',
      ].map((label) => tester.getRect(centerControl(label)));
      final lastRound = tester.getRect(
        find
            .ancestor(of: find.text('上一局'), matching: find.byType(Container))
            .first,
      );

      expect(cards, hasLength(4));
      final elements = [...cards, ...controls, lastRound];
      for (var i = 0; i < elements.length; i++) {
        final rect = elements[i];
        expect(
          bounds.contains(rect.topLeft),
          isTrue,
          reason: '$rect vs $bounds',
        );
        expect(
          bounds.contains(rect.bottomRight),
          isTrue,
          reason: '$rect vs $bounds',
        );
        for (final other in elements.skip(i + 1)) {
          expect(
            rect.overlaps(other),
            isFalse,
            reason: '$rect overlaps $other',
          );
        }
      }
    });
  }

  testWidgets('窄螢幕標題完整顯示，音效與自動更新模式收進選單', (tester) async {
    await showGame(tester, size: const Size(320, 568));
    final title = find.text('東風東局');
    expect(title, findsOneWidget);
    expect(tester.getSize(title).width, greaterThan(60));
    expect(find.byIcon(Icons.monitor), findsNothing);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('自動更新模式'), findsOneWidget);
    expect(find.textContaining('音效'), findsOneWidget);
  });

  testWidgets('寬螢幕維持原本的工具列按鈕', (tester) async {
    await showGame(tester, size: const Size(800, 600));
    expect(find.byIcon(Icons.monitor), findsOneWidget);
  });

  testWidgets('莊家卡面不透明，莊家標籤顯示連莊數', (tester) async {
    final provider = await showGame(tester);
    // 莊家 Alice 自摸 → 連 1
    await provider.recordSelfDraw(winnerId: 'Alice', tai: 0, flowers: 0);
    await tester.pumpAndSettle();
    final dealerCard = tester.widget<Card>(
      find.ancestor(of: find.text('Alice'), matching: find.byType(Card)),
    );
    expect(dealerCard.color, isNotNull);
    expect(dealerCard.color!.a, 1.0);
    expect(find.text('莊 連1'), findsOneWidget);

    // 非莊家卡面是中性灰（R=G=B），與莊家的金色卡面不同
    final seatCard = tester.widget<Card>(
      find.ancestor(of: find.text('Bob'), matching: find.byType(Card)),
    );
    final gray = seatCard.color!;
    expect(gray.r, gray.g);
    expect(gray.g, gray.b);
    expect(gray, isNot(dealerCard.color));
  });

  testWidgets('橫向加大文字時仍能點擊一炮多響', (tester) async {
    await showGame(tester, size: const Size(812, 375), textScale: 2);
    await tester.tap(centerControl('一炮多響'));
    await tester.pumpAndSettle();
    expect(find.byType(MultiWinDialog), findsOneWidget);
  });

  for (final startJiang in [false, true]) {
    for (final recalculate in [false, true]) {
      testWidgets('指定莊家預覽與牌桌一致（已開將 $startJiang、重算 $recalculate）', (
        tester,
      ) async {
        final provider = await showGame(tester);
        if (startJiang) {
          await provider.recordDraw();
          await tester.pumpAndSettle();
        }

        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('指定莊家'));
        await tester.pumpAndSettle();
        final bob = find.ancestor(
          of: find.text('Bob').last,
          matching: find.byType(ChoiceChip),
        );
        await tester.tap(bob);
        if (recalculate) {
          await tester.tap(find.widgetWithText(SwitchListTile, '重新計算圈風'));
        }
        await tester.pumpAndSettle();
        final wind = startJiang && !recalculate ? '南' : '東';
        expect(
          find.descendant(of: bob, matching: find.text(' ($wind)')),
          findsOneWidget,
        );

        await tester.tap(find.text('確認'));
        await tester.pumpAndSettle();
        final bobCard = find.ancestor(
          of: find.text('Bob'),
          matching: find.byType(Card),
        );
        expect(
          find.descendant(of: bobCard, matching: find.text(wind)),
          findsOneWidget,
        );
      });
    }
  }
}
