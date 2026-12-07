import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:paika/models/feature_access.dart';
import 'package:paika/models/player.dart';
import 'package:paika/models/player_profile.dart';
import 'package:paika/models/account_settings.dart';
import 'package:paika/providers/game_provider.dart';
import 'package:paika/services/auth_service.dart';
import 'package:paika/services/storage_service.dart';
import 'fixtures/legacy_v3_4_3/game.dart' as legacy;
import 'fixtures/legacy_v3_4_3/player_profile.dart' as legacy_profile;
import 'fixtures/legacy_v3_4_3/account_settings.dart' as legacy_settings;

class _Account extends AuthService {
  @override
  String get uid => 'rollback-owner';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'a missing configuration preserves legacy behavior; invalid schemas never grant access',
    () {
      expect(
        FeatureAccess.fromDocuments(config: null, entitlement: null).isLegacy,
        isTrue,
      );
      for (final config in [
        <String, dynamic>{},
        {'schemaVersion': 99, 'mode': 'legacy'},
        {'schemaVersion': 1, 'mode': 'typo'},
      ]) {
        final policy = FeatureAccess.fromDocuments(
          config: config,
          entitlement: {'active': true},
        );
        expect(policy.allows(ManagedFeature.playerManagement), isFalse);
        expect(policy.allows(ManagedFeature.statistics), isFalse);
      }
    },
  );

  test(
    'individual grants, explicit denials, revocation and global switches have defined precedence',
    () {
      const config = {'schemaVersion': 1, 'mode': 'enforced'};
      final partial = FeatureAccess.fromDocuments(
        config: config,
        entitlement: {
          'features': {'playerManagement': true, 'statistics': false},
        },
      );
      expect(partial.allows(ManagedFeature.playerManagement), isTrue);
      expect(partial.allows(ManagedFeature.statistics), isFalse);
      final denied = FeatureAccess.fromDocuments(
        config: config,
        entitlement: {
          'active': true,
          'features': {'statistics': false},
        },
      );
      expect(denied.allows(ManagedFeature.playerManagement), isTrue);
      expect(denied.allows(ManagedFeature.statistics), isFalse);
      final global = FeatureAccess.fromDocuments(
        config: {
          ...config,
          'features': {'playerManagement': false},
        },
        entitlement: {
          'features': {'playerManagement': true},
        },
      );
      expect(global.allows(ManagedFeature.playerManagement), isFalse);
      final revoked = FeatureAccess.fromDocuments(
        config: config,
        entitlement: {
          'revoked': true,
          'features': {'playerManagement': true},
        },
      );
      expect(revoked.allows(ManagedFeature.playerManagement), isFalse);
    },
  );

  test(
    'enabling and rolling back authorization keeps the active game, profiles and history readable by N-1',
    () async {
      SharedPreferences.setMockInitialValues({});
      StorageService.disableCloud();
      final auth = _Account();
      final profile = PlayerProfile(
        id: 'profile-A',
        accountId: auth.uid,
        name: '小明',
        emoji: '🀄',
        createdAt: DateTime(2026),
        lastPlayedAt: DateTime(2026),
      );
      await StorageService.savePlayerProfile(profile, accountId: auth.uid);
      await StorageService.saveAccountSettings(
        const AccountSettings(soundEnabled: false),
        accountId: auth.uid,
      );
      final provider = GameProvider();
      await provider.onAuthChanged(auth);
      provider.updateFeatureAccess(const FeatureAccess.legacy());
      expect(provider.canManagePlayers, isTrue);
      expect(provider.canViewStatistics, isTrue);
      await provider.createGame(
        players: List.generate(
          4,
          (i) => Player(id: 'p$i', name: '牌咖$i', emoji: '🀄'),
        ),
      );
      await provider.recordWin(
        winnerId: 'p1',
        loserId: 'p2',
        tai: 3,
        flowers: 0,
      );
      final gameId = provider.currentGame!.id;
      final scores = Map.of(provider.currentGame!.currentScores);
      final serializedBefore = provider.currentGame!.toJson();
      provider.updateFeatureAccess(const FeatureAccess.enforced({}));
      expect(provider.canManagePlayers, isFalse);
      expect(provider.canViewStatistics, isFalse);
      expect(provider.currentGame!.id, gameId);
      expect(provider.currentGame!.currentScores, scores);
      await expectLater(
        provider.addPlayerProfile('不得新增', '🀄'),
        throwsStateError,
      );
      provider.updateFeatureAccess(const FeatureAccess.legacy());
      expect(provider.canManagePlayers, isTrue);
      expect(provider.canViewStatistics, isTrue);
      expect(provider.currentGame!.toJson(), serializedBefore);
      await provider.finishGame();
      final persisted = await StorageService.loadGame(gameId);
      final old = legacy.Game.fromJson(persisted!.toJson());
      expect(old.currentScores, scores);
      expect(old.rounds.length, 1);
      expect(old.toJson(), persisted.toJson());
      final profiles = await StorageService.loadPlayerProfiles(
        accountId: auth.uid,
      );
      expect(profiles.any((p) => p.id == profile.id), isTrue);
      for (final p in profiles) {
        expect(
          legacy_profile.PlayerProfile.fromJson(p.toJson()).toJson(),
          p.toJson(),
        );
      }
      final settings = await StorageService.loadAccountSettings(
        accountId: auth.uid,
      );
      expect(
        legacy_settings.AccountSettings.fromJson(
          settings.toJson(),
        ).soundEnabled,
        isFalse,
      );
      provider.dispose();
      auth.dispose();
    },
  );
}
