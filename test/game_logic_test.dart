import 'package:flutter_test/flutter_test.dart';
import 'package:paika/models/game.dart';
import 'package:paika/models/hand_pattern.dart';
import 'package:paika/models/player.dart';
import 'package:paika/models/round.dart';
import 'package:paika/models/settings.dart';
import 'package:paika/providers/game_provider.dart';
import 'package:paika/services/calculation_service.dart';
import 'package:paika/services/sound_service.dart';
import 'package:paika/services/stats_service.dart';

Player p(String id) => Player(id: id, name: id, emoji: '🀄', userId: 'u$id');

List<Player> fourPlayers() => [p('A'), p('B'), p('C'), p('D')];

/// 不連帳號的 GameProvider：不會寫入 Storage / Firestore，可直接測牌局操作
Future<GameProvider> newProvider({GameSettings? settings}) async {
  final provider = GameProvider();
  await provider.createGame(players: fourPlayers(), customSettings: settings);
  return provider;
}

void main() {
  group('還原上局', () {
    test('還原 → 重記 → 再還原，不會重複套用舊的換位', () async {
      final provider = await newProvider(); // 莊 A @ seat0
      // B 胡 C → 莊家下莊，莊 B @ seat1
      await provider.recordWin(winnerId: 'B', loserId: 'C', tai: 0, flowers: 0);
      expect(provider.currentGame!.dealer.id, 'B');
      await provider.swapPlayers(0, 1); // A<->B，莊 B 移到 seat0
      expect(provider.currentGame!.dealer.id, 'B');

      await provider.undoLastRound();
      expect(provider.currentGame!.dealer.id, 'A');

      // 莊家 A 胡 → 連莊
      await provider.recordWin(winnerId: 'A', loserId: 'C', tai: 0, flowers: 0);
      expect(provider.currentGame!.dealer.id, 'A');

      await provider.undoLastRound();
      expect(provider.currentGame!.dealer.id, 'A');
      expect(provider.currentGame!.consecutiveWins, 0);
    });

    test('連續還原兩局，莊家仍是同一位玩家', () async {
      final provider = await newProvider(); // 莊 A
      await provider.recordWin(winnerId: 'B', loserId: 'C', tai: 0, flowers: 0); // 莊→B
      await provider.recordWin(winnerId: 'C', loserId: 'D', tai: 0, flowers: 0); // 莊→C
      await provider.swapPlayers(1, 3); // B<->D

      await provider.undoLastRound();
      expect(provider.currentGame!.dealer.id, 'B');
      await provider.undoLastRound();
      expect(provider.currentGame!.dealer.id, 'A');
      expect(provider.currentGame!.rounds, isEmpty);
    });
  });

  group('流局', () {
    test('第 16 次過莊後的第一局是流局時，記為第 2 將東風東局', () async {
      final provider = await newProvider(); // 莊 A @ seat0
      // 每局都由莊家下家胡莊家 → 每局過莊一次，共 16 次
      for (var i = 0; i < 16; i++) {
        final game = provider.currentGame!;
        final dealer = game.dealer.id;
        final next = game.players[(game.dealerSeat + 1) % 4].id;
        await provider.recordWin(winnerId: next, loserId: dealer, tai: 0, flowers: 0);
      }
      await provider.recordDraw();

      final draw = provider.currentGame!.rounds.last;
      expect(draw.type, RoundType.draw);
      expect(draw.jiangNumber, 2);
      expect(draw.windDisplay, '東風東局');
      expect(provider.currentGame!.jiangs.length, 2);
      // 流局莊家連莊
      expect(provider.currentGame!.consecutiveWins, 1);
    });
  });

  group('設定', () {
    test('修改設定不會覆蓋進行中牌局的底台與加台規則', () async {
      final provider = await newProvider(
        settings: const GameSettings(
          baseScore: 100,
          maxTai: 50,
          dealerTai: false,
          consecutiveTai: false,
        ),
      );
      await provider.updateSettings(provider.settings.copyWith(
        falseWinTai: 4,
        customPatterns: [HandPattern(id: 'x', name: '自訂', referenceTai: 3)],
      ));

      final s = provider.currentGame!.settings;
      expect(s.baseScore, 100);
      expect(s.perTai, 50);
      expect(s.dealerTai, isFalse);
      expect(s.consecutiveTai, isFalse);
      expect(s.falseWinTai, 4);
      expect(s.customPatterns.map((e) => e.id), ['x']);
    });
  });

  group('詐胡', () {
    test('只賠莊家、詐胡者是莊家 → 改賠三家，總和為 0', () {
      final game = Game(
        id: 'g',
        createdAt: DateTime(2026),
        settings: const GameSettings(falseWinPayAll: false),
        players: fourPlayers(),
        status: GameStatus.playing,
      );
      final c = CalculationService.calculateFalseWin(game: game, falserId: 'A');
      final penalty = game.settings.calculateScore(game.settings.falseWinTai);
      expect(c, {'A': -penalty * 3, 'B': penalty, 'C': penalty, 'D': penalty});
    });

    test('只賠莊家、詐胡者不是莊家 → 只賠莊家', () {
      final game = Game(
        id: 'g',
        createdAt: DateTime(2026),
        settings: const GameSettings(falseWinPayAll: false),
        players: fourPlayers(),
        status: GameStatus.playing,
      );
      final c = CalculationService.calculateFalseWin(game: game, falserId: 'B');
      final penalty = game.settings.calculateScore(game.settings.falseWinTai);
      expect(c, {'A': penalty, 'B': -penalty, 'C': 0, 'D': 0});
    });
  });

  group('換位', () {
    test('換位一次更新座位、莊家和可回放的事件', () async {
      const from = ['A', 'B', 'C', 'D'];
      for (final (to, swapCount) in [
        (['C', 'A', 'B', 'D'], 2),
        (['B', 'C', 'D', 'A'], 3),
        (['D', 'A', 'B', 'C'], 3),
        (['B', 'A', 'D', 'C'], 2),
        (from, 0),
      ]) {
        final provider = await newProvider();
        await provider.recordDraw();
        final updates = <Game>[];
        provider.addListener(() => updates.add(provider.currentGame!));

        final gameId = provider.currentGame!.id;
        await provider.reorderPlayers(gameId: gameId, playerIds: to);
        await provider.reorderPlayers(gameId: gameId, playerIds: to);
        final game = provider.currentGame!;

        expect(game.players.map((p) => p.id), to);
        expect(game.dealer.id, 'A');
        expect(game.dealerSeat, to.indexOf('A'));
        expect(
          game.events.map((event) => event.afterRoundIndex),
          List.filled(swapCount, 0),
        );
        expect(game.playersAtRound(0).map((p) => p.id), from);
        expect(updates, swapCount == 0 ? isEmpty : equals([game]));
        provider.dispose();
      }
    });
  });

  group('風位標示', () {
    test('第一局前指定莊家（不重算圈風），莊家座位顯示為東', () async {
      final provider = await newProvider();
      await provider.setDealer(
          dealerSeat: 2, resetConsecutiveWins: true, recalculateWind: false);
      final game = provider.currentGame!;
      expect(game.seatWindIndex(2), 0);
      expect(game.seatWindIndex(3), 1);

      // 記完第一局後風位不會跳動
      await provider.recordWin(winnerId: game.dealer.id, loserId: 'A', tai: 0, flowers: 0);
      expect(provider.currentGame!.seatWindIndex(2), 0);
    });
  });

  group('有效台數', () {
    Game base({int consecutive = 0}) => Game(
          id: 'g',
          createdAt: DateTime(2026),
          settings: const GameSettings(),
          players: fourPlayers(),
          status: GameStatus.playing,
          consecutiveWins: consecutive,
        );

    Round round(Game g, RoundType type,
            {String? winner, String? loser, int tai = 0}) =>
        Round(
          id: 'r${g.rounds.length}',
          timestamp: DateTime(2026),
          type: type,
          winnerId: winner,
          loserId: loser,
          tai: tai,
          scoreChanges: const {},
          dealerPassCount: g.dealerPassCount,
          dealerSeat: g.dealerSeat,
          consecutiveWins: g.consecutiveWins,
          jiangNumber: 1,
          jiangStartDealerPassCount: 0,
        );

    test('莊家未參與時不加莊家台與連莊台（與實際計分一致）', () {
      final g = base(consecutive: 2);
      final r = round(g, RoundType.win, winner: 'B', loser: 'C', tai: 3);
      final game = g.copyWith(rounds: [r]);
      expect(CalculationService.effectiveTaiFromRound(game, r), 3);

      final amount = CalculationService.calculateWin(
          game: g, winnerId: 'B', loserId: 'C', tai: 3, flowers: 0)['B']!;
      expect(amount, g.settings.baseScore + 3 * g.settings.perTai);
    });

    test('莊家參與時加 1 + 連莊×2', () {
      final g = base(consecutive: 2);
      final r = round(g, RoundType.win, winner: 'B', loser: 'A', tai: 3);
      expect(
          CalculationService.effectiveTaiFromRound(g.copyWith(rounds: [r]), r),
          3 + 1 + 4);
    });

    test('舊資料（無 dealerId）換位後仍以當時的莊家判斷', () async {
      final provider = await newProvider(); // 莊 A @ seat0
      await provider.recordWin(winnerId: 'B', loserId: 'C', tai: 0, flowers: 0);
      await provider.swapPlayers(0, 1);
      final game = provider.currentGame!;
      final r = game.rounds.first;
      // 模擬舊資料：移除 dealerId
      final legacy = Round.fromJson(r.toJson()..remove('dealerId'));
      final legacyGame = game.copyWith(rounds: [legacy]);
      expect(legacyGame.dealerIdOfRound(legacy), 'A');
      expect(CalculationService.effectiveTaiFromRound(legacyGame, legacy), 0);
    });

    test('一炮多響依各贏家自己的台數', () async {
      final provider = await newProvider(); // 莊 A
      await provider.recordMultiWin(
        winnerIds: ['B', 'C'],
        loserId: 'D',
        taiMap: {'B': 2, 'C': 7},
        flowerMap: {'B': 1, 'C': 0},
      );
      final game = provider.currentGame!;
      final r = game.rounds.last;
      expect(
        CalculationService.effectiveTaiFromRound(game, r, winnerId: 'B'),
        3,
      );
      expect(
        CalculationService.effectiveTaiFromRound(game, r, winnerId: 'C'),
        7,
      );

      expect(
        SoundService.selectEffect(game: game, round: r),
        SoundEffects.highTai,
      );
    });

    test('舊的一炮多響保留已記錄的台數，底台被覆蓋時不以得分反推', () async {
      final provider = await newProvider(
        settings: const GameSettings(baseScore: 100, maxTai: 50),
      );
      await provider.recordMultiWin(
        winnerIds: ['B', 'C'],
        loserId: 'D',
        taiMap: {'B': 1, 'C': 3},
        flowerMap: {},
      );
      final originalGame = provider.currentGame!;
      final legacy = Round.fromJson(
        originalGame.rounds.single.toJson()..remove('winnerTaiMap'),
      );
      // 舊版本更新帳號規則時，會把已記過分的牌局底台覆蓋成預設的 50/20。
      final game = originalGame.copyWith(
        settings: const GameSettings(),
        rounds: [legacy],
      );

      expect(legacy.scoreChanges, {'A': 0, 'B': 150, 'C': 250, 'D': -400});
      expect(legacy.recordedMultiWinTai('B'), 1);
      expect(legacy.recordedMultiWinTai('C'), isNull);
      for (final id in ['B', 'C']) {
        expect(
          CalculationService.effectiveTaiFromRound(game, legacy, winnerId: id),
          isNull,
        );
        final stats = StatsService.getPlayerStats(
          ['u$id'],
          [game],
          timeRange: TimeRange.custom,
        );
        expect(stats.wins, 1);
        expect(stats.bestRound!.amount, legacy.scoreChanges[id]);
        expect(stats.bestRound!.tai, isNull);
        expect(stats.bestRound!.recordedTai, legacy.recordedMultiWinTai(id));
        expect(stats.taiDistribution, isEmpty);
      }
      expect(
        SoundService.selectEffect(game: game, round: legacy),
        SoundEffects.multiWin,
      );
    });
  });
}
