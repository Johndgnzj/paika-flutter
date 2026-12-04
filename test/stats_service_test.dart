import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paika/models/game.dart';
import 'package:paika/models/player.dart';
import 'package:paika/models/player_profile.dart';
import 'package:paika/models/round.dart';
import 'package:paika/models/settings.dart';
import 'package:paika/providers/game_provider.dart';
import 'package:paika/screens/player_stats_screen.dart';
import 'package:paika/services/auth_service.dart';
import 'package:paika/services/stats_service.dart';
import 'package:paika/services/storage_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestAuth implements AuthService {
  @override
  String get uid => 'stats-account';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

  test('合併檔案對應同場的多個座位時，每場與每局只計一次', () {
    final now = DateTime.now();
    final games = [
      Game(
        id: 'merged',
        createdAt: now,
        settings: const GameSettings(),
        players: [
          p('A'),
          p('B'),
          p('C').copyWith(userId: 'uB'),
          p('D'),
        ],
        rounds: [round(RoundType.win, winner: 'A', loser: 'C')],
      ),
      Game(
        id: 'alias',
        createdAt: now,
        settings: const GameSettings(),
        players: [
          p('A'),
          p('B'),
          p('C').copyWith(userId: 'old-uB'),
          p('D'),
        ],
        rounds: [
          round(RoundType.multiWin, winners: ['B', 'C'], loser: 'A'),
          round(RoundType.draw),
        ],
      ),
    ];
    final stats = StatsService.getPlayerStats(
      ['uA'],
      games,
      timeRange: TimeRange.custom,
      opponentKeyOf: (p) => p.userId == 'old-uB' ? 'uB' : p.userId!,
    );
    final opponent = stats.opponents.singleWhere((o) => o.userId == 'uB');
    expect(opponent.gamesTogether, 2);
    expect(opponent.roundsTogether, 3);
    expect(opponent.winsBy, 1);
    expect(opponent.lossesBy, 1);
  });

  testWidgets('統計頁區分同名的跨帳號對手，並保留明確合併的統計', (tester) async {
    final auth = TestAuth();
    final provider = GameProvider();
    addTearDown(provider.dispose);
    final now = DateTime.now();
    final older = DateTime(now.year, now.month);
    final recent = older.add(const Duration(microseconds: 1));
    final self = PlayerProfile(
      id: 'uA',
      accountId: auth.uid,
      name: 'A',
      emoji: '🀄',
      isSelf: true,
      createdAt: now,
      lastPlayedAt: now,
    );
    final local = PlayerProfile(
      id: 'uB',
      accountId: auth.uid,
      name: '小明',
      emoji: '🀄',
      mergedProfileIds: const ['old-uB'],
      createdAt: now,
      lastPlayedAt: now,
    );

    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      await StorageService.savePlayerProfile(self, accountId: auth.uid);
      await StorageService.savePlayerProfile(local, accountId: auth.uid);
      await StorageService.saveGame(
        Game(
          id: 'shared-game',
          accountId: auth.uid,
          createdAt: recent,
          settings: const GameSettings(),
          players: [
            p('A'),
            p('B', name: '小明'),
            p('C', name: '小明'),
            p('D'),
          ],
          status: GameStatus.finished,
          rounds: [
            round(RoundType.win, winner: 'A', loser: 'B'),
            round(RoundType.win, winner: 'C', loser: 'A'),
          ],
        ),
      );
      await StorageService.saveGame(
        Game(
          id: 'old-game',
          accountId: auth.uid,
          createdAt: older,
          settings: const GameSettings(),
          players: [
            p('A'),
            p('B', name: '別名').copyWith(userId: 'old-uB'),
            p('D'),
            p('E'),
          ],
          status: GameStatus.finished,
          rounds: [round(RoundType.win, winner: 'A', loser: 'B')],
        ),
      );
      provider.onAuthChanged(auth);
      while (provider.isLoading) {
        await Future<void>.delayed(Duration.zero);
      }
    });

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(home: PlayerStatsScreen(profile: self)),
      ),
    );
    final opponents = tester.widgetList<ListTile>(
      find.widgetWithText(ListTile, '小明'),
    );
    expect(opponents, hasLength(2));
    expect(
      opponents.map((tile) => (tile.trailing! as Text).data),
      unorderedEquals(['2胡\n0放', '0胡\n1放']),
    );
  });

  test('別人自摸時計為被自摸，不算與自己無關', () {
    final game = Game(
      id: 'g1',
      createdAt: DateTime.now(),
      settings: const GameSettings(),
      players: [p('A'), p('B'), p('C'), p('D')],
      status: GameStatus.finished,
      rounds: [
        round(RoundType.selfDraw, winner: 'B'),
        round(RoundType.selfDraw, winner: 'A'),
        round(RoundType.draw),
      ],
    );
    final statsA = StatsService.getPlayerStats(['uA'], [game]);
    expect(statsA.selfDraws, 1);
    expect(statsA.selfDrawnOn, 1);
    final statsC = StatsService.getPlayerStats(['uC'], [game]);
    expect(statsC.selfDraws, 0);
    expect(statsC.selfDrawnOn, 2);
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
