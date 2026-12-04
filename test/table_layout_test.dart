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
      await showGame(
        tester,
        size: size,
        padding: safeInset,
        textScale: textScale,
      );
      final cards = tester
          .widgetList<Card>(find.byType(Card))
          .map((card) => tester.getRect(find.byWidget(card)))
          .toList();
      final controls = [
        '流局',
        '一炮多響',
        '數位骰子',
      ].map((label) => tester.getRect(centerControl(label)));
      final bounds = Rect.fromLTRB(
        safeInset.left,
        tester.getBottomLeft(find.byType(AppBar)).dy,
        size.width - safeInset.right,
        size.height - safeInset.bottom,
      ).inflate(0.5);

      expect(cards, hasLength(4));
      final elements = [...cards, ...controls];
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
      final tableCenterY = bounds.center.dy;
      expect(cards[0].center.dy, closeTo(tableCenterY, 0.5));
      expect(cards[2].center.dy, closeTo(tableCenterY, 0.5));
      expect(
        cards[3].top - tableCenterY,
        closeTo(tableCenterY - cards[1].bottom, 0.5),
      );
    });
  }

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
