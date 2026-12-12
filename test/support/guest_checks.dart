import 'package:shared_preferences/shared_preferences.dart';
import 'package:paika/models/access_policy.dart';
import 'package:paika/models/player.dart';
import 'package:paika/models/settings.dart';
import 'package:paika/providers/game_provider.dart';
import 'package:paika/services/auth_service.dart';
import 'package:paika/services/pro_service.dart';
import 'package:paika/services/storage_service.dart';

List<Player> players() => List.generate(
  4,
  (i) => Player(
    id: 'seat-$i',
    userId: 'old-profile-$i',
    name: '玩家$i',
    emoji: '🀄',
  ),
);

Future<(AuthService, GameProvider)> guestSession() async {
  final auth = AuthService();
  await auth.initialize();
  await auth.continueAsGuest();
  final provider = GameProvider();
  await provider.onAuthChanged(auth);
  return (auth, provider);
}

final Map<String, Future<void> Function()> guestChecks = {};

void registerGuestChecks() {
  addGuestCheck(
    'guest works without Firebase, persists a complete game, and resumes after restart',
    () async {
      final (auth, provider) = await guestSession();
      await provider.createGame(
        players: players(),
        customSettings: const GameSettings(
          dealerTai: false,
          consecutiveTai: false,
        ),
      );
      check(provider.currentGame!.players.every((p) => p.userId == null), true);
      await provider.recordWin(
        winnerId: 'seat-1',
        loserId: 'seat-2',
        tai: 3,
        flowers: 0,
      );
      await provider.recordSelfDraw(winnerId: 'seat-3', tai: 2, flowers: 0);
      await provider.recordWin(
        winnerId: 'seat-0',
        loserId: 'seat-3',
        tai: 1,
        flowers: 0,
      );
      final gameId = provider.currentGame!.id;
      provider.dispose();
      auth.dispose();

      final nextAuth = AuthService();
      await nextAuth.initialize();
      check(nextAuth.isGuest, true);
      final resumed = GameProvider();
      await resumed.onAuthChanged(nextAuth);
      check(resumed.currentGame!.id, gameId);
      check(resumed.currentGame!.currentScores, {
        'seat-0': -20,
        'seat-1': 20,
        'seat-2': -200,
        'seat-3': 200,
      });
      await resumed.finishGame();
      check(resumed.currentGame, null);
      check(resumed.gameHistory.where((g) => g.id == gameId).length, 1);
      check(
        (await StorageService.loadPlayerProfiles(
          accountId: AccessPolicy.guestAccountId,
        )).isEmpty,
        true,
      );
      check(
        (await StorageService.loadPlayers(
          accountId: AccessPolicy.guestAccountId,
        )).isEmpty,
        true,
      );
      resumed.dispose();
      nextAuth.dispose();
    },
  );

  addGuestCheck(
    'guest settings and history survive logout and are not claimed by a registered account',
    () async {
      final (auth, provider) = await guestSession();
      await provider.createGame(players: players());
      final guestGameId = provider.currentGame!.id;
      await provider.updateSettings(provider.settings.copyWith(falseWinTai: 5));
      await provider.setSoundEnabled(false);
      await provider.finishGame();
      await auth.logout();
      await provider.onAuthChanged(auth);
      check(provider.gameHistory.isEmpty, true);
      await StorageService.migrateOrphanGames('other-account');
      check(
        (await StorageService.loadGames(accountId: 'other-account')).isEmpty,
        true,
      );
      await auth.continueAsGuest();
      await provider.onAuthChanged(auth);
      check(provider.gameHistory.single.id, guestGameId);
      check(provider.settings.falseWinTai, 5);
      check(provider.accountSettings.soundEnabled, false);
      provider.dispose();
      auth.dispose();
    },
  );

  addGuestCheck(
    'a guest cannot gain player management even if Pro is toggled by another session',
    () async {
      final (auth, provider) = await guestSession();
      provider.updateProAccess(true);
      check(provider.canManagePlayers, false);
      var denied = false;
      try {
        await provider.addPlayerProfile('不應建立', '🀄');
      } on StateError {
        denied = true;
      }
      check(denied, true);
      await provider.savePlayers(players());
      check(
        (await StorageService.loadPlayers(
          accountId: AccessPolicy.guestAccountId,
        )).isEmpty,
        true,
      );
      provider.dispose();
      auth.dispose();
    },
  );

  addGuestCheck(
    'entitlement parsing fails closed and handles revocation',
    () async {
      check(ProService.isActiveEntitlement(null), false);
      check(ProService.isActiveEntitlement({'active': 'true'}), false);
      check(ProService.isActiveEntitlement({'active': true}), true);
      check(
        ProService.isActiveEntitlement({'active': true, 'revoked': true}),
        false,
      );
      check(
        AccessPolicy.canManagePlayers(accountId: 'registered', pro: false),
        false,
      );
      check(
        AccessPolicy.canManagePlayers(accountId: 'registered', pro: true),
        true,
      );
    },
  );
}

void addGuestCheck(String name, Future<void> Function() run) {
  guestChecks[name] = () async {
    SharedPreferences.setMockInitialValues({});
    StorageService.disableCloud();
    await run();
  };
}

void check(Object? actual, Object? expected) {
  if (actual is Map && expected is Map) {
    if (actual.length == expected.length &&
        actual.keys.every((key) => actual[key] == expected[key])) {
      return;
    }
  } else if (actual == expected) {
    return;
  }
  throw StateError('Expected $expected, received $actual');
}
