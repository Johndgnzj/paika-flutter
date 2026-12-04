import 'package:flutter_test/flutter_test.dart';
import 'package:paika/models/game.dart';
import 'package:paika/models/player.dart';
import 'package:paika/models/round.dart';
import 'package:paika/models/settings.dart';
import 'package:paika/services/stats_service.dart';

Player p(String id, {String? name}) =>
    Player(id: id, name: name ?? id, emoji: '🀄', userId: 'u$id');

Round round(
  RoundType type, {
  String? winner,
  List<String> winners = const [],
  String? loser,
  Map<String, int> scores = const {},
  Map<String, int> winnerTai = const {},
}) =>
    Round(
      id: '${type.name}-$winner-$loser-${winners.join()}',
      timestamp: DateTime(2026, 12, 1),
      type: type,
      winnerId: winner,
      winnerIds: winners,
      loserId: loser,
      tai: 0,
      scoreChanges: scores,
      dealerPassCount: 0,
      dealerSeat: 3, // 莊家 D，不參與以下各局
      dealerId: 'D',
      jiangNumber: 1,
      jiangStartDealerPassCount: 0,
      winnerTaiMap: winnerTai,
    );

void main() {
  test('一炮多響計入對手勝負，且各贏家用自己的台數', () {
    final game = Game(
      id: 'g1',
      createdAt: DateTime.now(),
      settings: const GameSettings(),
      players: [p('A'), p('B'), p('C'), p('D')],
      status: GameStatus.finished,
      rounds: [
        // A、B 一炮多響，C 放槍
        round(RoundType.multiWin,
            winners: ['A', 'B'], loser: 'C', winnerTai: {'A': 2, 'B': 5}),
        // A 放槍給 B、C
        round(RoundType.multiWin,
            winners: ['B', 'C'], loser: 'A', winnerTai: {'B': 1, 'C': 1}),
      ],
    );

    final stats = StatsService.getPlayerStats(['uA'], [game]);
    final byName = {for (final o in stats.opponents) o.name: o};
    expect(byName['C']!.winsBy, 1);
    expect(byName['B']!.lossesBy, 1);
    expect(byName['C']!.lossesBy, 1);
    expect(stats.maxTai, 2);

    final statsB = StatsService.getPlayerStats(['uB'], [game]);
    expect(statsB.maxTai, 5);
  });

  test('對手以玩家檔案識別：同名不同人分開', () {
    final game = Game(
      id: 'g1',
      createdAt: DateTime.now(),
      settings: const GameSettings(),
      players: [p('A'), p('B', name: '小明'), p('C', name: '小明'), p('D')],
      status: GameStatus.finished,
    );
    final stats = StatsService.getPlayerStats(['uA'], [game]);
    expect(stats.opponents.where((o) => o.name == '小明').length, 2);
  });

  test('同分時名次相同', () {
    final game = Game(
      id: 'g1',
      createdAt: DateTime.now(),
      settings: const GameSettings(),
      players: [p('A'), p('B'), p('C'), p('D')],
      status: GameStatus.finished,
      rounds: [
        round(RoundType.win,
            winner: 'A', loser: 'C', scores: {'A': 100, 'B': 0, 'C': -100, 'D': 0}),
        round(RoundType.win,
            winner: 'B', loser: 'D', scores: {'A': 0, 'B': 100, 'C': 0, 'D': -100}),
      ],
    );
    final rankA = StatsService.getPlayerStats(['uA'], [game]).recentGames.first.rank;
    final rankB = StatsService.getPlayerStats(['uB'], [game]).recentGames.first.rank;
    expect(rankA, 1);
    expect(rankB, 1);
  });
}
