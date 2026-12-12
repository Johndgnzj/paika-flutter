import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paika/models/game.dart';
import 'package:paika/models/hand_pattern.dart';
import 'package:paika/models/player.dart';
import 'package:paika/models/player_profile.dart';
import 'package:paika/models/round.dart';
import 'package:paika/models/settings.dart';
import 'package:paika/providers/game_provider.dart';
import 'package:paika/screens/game_detail_screen.dart';
import 'package:paika/screens/player_stats_screen.dart';
import 'package:paika/services/auth_service.dart';
import 'package:paika/services/stats_service.dart';
import 'package:paika/services/storage_service.dart';
import 'package:paika/widgets/quick_score_dialog.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const custom = HandPattern(id: 'custom-eight', name: '自訂滿貫', referenceTai: 8);
List<Player> players() => List.generate(
  4,
  (i) => Player(
    id: 'p$i',
    name: ['甲', '乙', '丙', '丁'][i],
    emoji: '🀄',
    userId: 'profile-$i',
  ),
);
Round recorded({
  RoundType type = RoundType.win,
  List<String> ids = const [],
  List<String> winners = const [],
  Map<String, List<String>> byWinner = const {},
}) => Round(
  id: 'r1',
  timestamp: DateTime.now(),
  type: type,
  winnerId: type == RoundType.multiWin ? null : 'p0',
  winnerIds: winners,
  loserId: 'p3',
  tai: 8,
  scoreChanges: {'p0': 100, 'p3': -100},
  dealerPassCount: 0,
  dealerSeat: 0,
  jiangNumber: 1,
  jiangStartDealerPassCount: 0,
  handPatternIds: ids,
  winnerHandPatterns: byWinner,
);
Game gameWith(
  List<Round> rounds, {
  List<HandPattern> customPatterns = const [custom],
}) => Game(
  id: 'pattern-game',
  createdAt: DateTime.now(),
  settings: GameSettings(customPatterns: customPatterns),
  players: players(),
  status: GameStatus.finished,
  rounds: rounds,
);

class _Auth extends AuthService {
  @override
  String get uid => 'pattern-account';
}

class _ViewProvider extends GameProvider {
  final List<Game> games;
  final List<HandPattern> patterns;
  _ViewProvider({this.games = const [], this.patterns = const [custom]});
  @override
  bool get canViewStatistics => true;
  @override
  bool get canManagePlayers => true;
  @override
  List<Game> get gameHistory => games;
  @override
  GameSettings get settings => GameSettings(customPatterns: patterns);
}

Widget app(GameProvider provider, Widget child) =>
    ChangeNotifierProvider<GameProvider>.value(
      value: provider,
      child: MaterialApp(home: child),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('舊一炮多響共用欄位只歸給首位贏家，明確空清單優先，重複 ID 不重計', () {
    final old = recorded(
      type: RoundType.multiWin,
      winners: ['p0', 'p1'],
      ids: [custom.id, custom.id],
    );
    expect(old.patternIdsForWinner('p0'), [custom.id]);
    expect(old.patternIdsForWinner('p1'), isEmpty);
    expect(old.patternIdsForWinner('p3'), isEmpty);
    final explicitEmpty = recorded(
      type: RoundType.multiWin,
      winners: ['p0', 'p1'],
      ids: [custom.id],
      byWinner: {'p0': []},
    );
    expect(explicitEmpty.patternIdsForWinner('p0'), isEmpty);
  });

  test('胡牌、自摸與各別一炮多響牌型計入各自贏家，不計給輸家', () {
    final game = gameWith([
      recorded(ids: [custom.id, custom.id]),
      recorded(type: RoundType.selfDraw, ids: [custom.id]),
      recorded(
        type: RoundType.multiWin,
        winners: ['p0', 'p1'],
        byWinner: {
          'p0': [custom.id],
          'p1': ['qingyise'],
        },
      ),
    ]);
    PlayerStats stats(int seat) => StatsService.getPlayerStats(
      ['profile-$seat'],
      [game],
      timeRange: TimeRange.all,
    );
    expect(
      stats(0).handPatternStats.singleWhere((p) => p.id == custom.id).count,
      3,
    );
    expect(
      stats(1).handPatternStats.singleWhere((p) => p.id == 'qingyise').count,
      1,
    );
    expect(
      stats(1).handPatternStats.singleWhere((p) => p.id == custom.id).count,
      0,
    );
    expect(
      stats(3).handPatternStats.singleWhere((p) => p.id == custom.id).count,
      0,
    );
  });

  test('已設定但未達成的自訂牌型顯示 0，既有系統牌型仍正常統計', () {
    final stats = StatsService.getPlayerStats(
      ['profile-0'],
      [
        gameWith([
          recorded(ids: ['hunyise']),
        ]),
      ],
      timeRange: TimeRange.all,
    );
    expect(
      stats.handPatternStats.singleWhere((p) => p.id == custom.id).count,
      0,
    );
    expect(
      stats.handPatternStats.singleWhere((p) => p.id == 'hunyise').count,
      1,
    );
    final empty = StatsService.getPlayerStats(
      ['profile-0'],
      [],
      customPatterns: [custom],
    );
    expect(empty.handPatternStats.single.name, custom.name);
    expect(empty.handPatternStats.single.count, 0);
  });

  test('舊局只有 ID 時可用帳號牌型補名稱，局內快照優先，未知 ID 仍保留次數', () {
    final old = gameWith([
      recorded(ids: [custom.id, 'removed-id']),
    ], customPatterns: []);
    final fallback = StatsService.getPlayerStats(
      ['profile-0'],
      [old],
      timeRange: TimeRange.all,
      customPatterns: [custom],
    );
    expect(
      fallback.handPatternStats.singleWhere((p) => p.id == custom.id).name,
      custom.name,
    );
    expect(
      fallback.handPatternStats.singleWhere((p) => p.id == 'removed-id').count,
      1,
    );
    final renamed = custom.copyWith(name: '後來改名', referenceTai: 16);
    final snapshot = StatsService.getPlayerStats(
      ['profile-0'],
      [
        gameWith([
          recorded(ids: [custom.id]),
        ]),
      ],
      timeRange: TimeRange.all,
      customPatterns: [renamed],
    );
    final saved = snapshot.handPatternStats.singleWhere(
      (p) => p.id == custom.id,
    );
    expect(saved.name, custom.name);
    expect(saved.referenceTai, 8);
  });

  testWidgets('手機局數詳情把系統、自訂與舊一炮多響牌型標示在對應贏家成績下方', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final provider = _ViewProvider();
    addTearDown(provider.dispose);
    final game = gameWith([
      recorded(
        type: RoundType.multiWin,
        winners: ['p0', 'p1'],
        ids: [custom.id],
        byWinner: {
          'p1': ['hunyise'],
        },
      ),
    ]);
    await tester.pumpWidget(app(provider, GameDetailScreen(game: game)));
    await tester.tap(find.text('局數詳情'));
    await tester.pumpAndSettle();
    expect(find.text('甲：自訂滿貫'), findsOneWidget);
    expect(find.text('乙：混一色'), findsOneWidget);
    expect(find.text('乙：自訂滿貫'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('玩家統計沒有場次也列出帳號自訂牌型與零次', (tester) async {
    final provider = _ViewProvider();
    addTearDown(provider.dispose);
    final now = DateTime.now();
    final profile = PlayerProfile(
      id: 'profile-0',
      accountId: 'pattern-account',
      name: '甲',
      emoji: '🀄',
      createdAt: now,
      lastPlayedAt: now,
    );
    await tester.pumpWidget(app(provider, PlayerStatsScreen(profile: profile)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(custom.name));
    expect(find.text(custom.name), findsOneWidget);
    expect(find.text('×0'), findsOneWidget);
    expect(find.text('未達成的自訂牌型以 0 次顯示'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('玩家統計顯示實際達成的自訂牌型名稱與次數', (tester) async {
    final provider = _ViewProvider(
      games: [
        gameWith([
          recorded(ids: [custom.id]),
        ], customPatterns: []),
      ],
      patterns: [custom],
    );
    addTearDown(provider.dispose);
    final now = DateTime.now();
    final profile = PlayerProfile(
      id: 'profile-0',
      accountId: 'pattern-account',
      name: '甲',
      emoji: '🀄',
      createdAt: now,
      lastPlayedAt: now,
    );
    await tester.pumpWidget(app(provider, PlayerStatsScreen(profile: profile)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(custom.name));
    expect(find.text(custom.name), findsOneWidget);
    expect(find.text('×1'), findsOneWidget);
    expect(find.text('×0'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('快速記分選自訂牌型後，保存重載、局數詳情與玩家統計均保留', (tester) async {
    final auth = _Auth();
    final provider = GameProvider();
    addTearDown(auth.dispose);
    addTearDown(provider.dispose);
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      StorageService.disableCloud();
      await provider.onAuthChanged(auth);
      provider.updateProAccess(true);
      await provider.updateSettings(
        const GameSettings(customPatterns: [custom]),
      );
      await provider.createGame(players: players());
    });
    final game = provider.currentGame!;
    await tester.pumpWidget(
      app(
        provider,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => QuickScoreDialog(
                  game: game,
                  selectedPlayer: game.players[0],
                  prefillLoser: game.players[3],
                ),
              ),
              child: const Text('記分'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('記分'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('特殊牌型'));
    await tester.pumpAndSettle();
    final choice = find.widgetWithText(FilterChip, '自訂滿貫(8)');
    await tester.ensureVisible(choice);
    await tester.tap(choice);
    await tester.ensureVisible(find.text('✓ 確認'));
    await tester.tap(find.text('✓ 確認'));
    await tester.pumpAndSettle();
    expect(provider.currentGame!.rounds.single.handPatternIds, [custom.id]);
    final loaded = await tester.runAsync(
      () => StorageService.loadGame(game.id),
    );
    expect(loaded!.rounds.single.handPatternIds, [custom.id]);
    final scores = Map.of(loaded.currentScores);
    await tester.pumpWidget(app(provider, GameDetailScreen(game: loaded)));
    await tester.tap(find.text('局數詳情'));
    await tester.pumpAndSettle();
    expect(find.text('甲：自訂滿貫'), findsOneWidget);
    final stats = StatsService.getPlayerStats(
      [loaded.players.first.userId!],
      [loaded],
      timeRange: TimeRange.all,
    );
    expect(
      stats.handPatternStats.singleWhere((p) => p.id == custom.id).count,
      1,
    );
    expect(loaded.currentScores, scores);
  });
}
