import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paika/models/player.dart';
import 'package:paika/models/player_profile.dart';
import 'package:paika/providers/game_provider.dart';
import 'package:paika/screens/game_setup_screen.dart';
import 'package:provider/provider.dart';

class _ProfileGameProvider extends GameProvider {
  @override
  bool get canManagePlayers => true;
  final profile = PlayerProfile(
    id: 'profile-1',
    accountId: 'account-1',
    name: 'Photo Player',
    emoji: '🐯',
    avatarType: AvatarType.customPhoto,
    customPhotoData:
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/p2cAAAAASUVORK5CYII=',
    createdAt: DateTime(2026),
    lastPlayedAt: DateTime(2026),
  );

  @override
  List<PlayerProfile> get playerProfiles => [profile];

  @override
  PlayerProfile? profileForPlayer(Player player) =>
      player.userId == profile.id ? profile : null;
}

void main() {
  testWidgets('selected existing profile photo appears in setup seat', (
    tester,
  ) async {
    final provider = _ProfileGameProvider();
    await tester.pumpWidget(
      ChangeNotifierProvider<GameProvider>.value(
        value: provider,
        child: const MaterialApp(home: GameSetupScreen()),
      ),
    );

    await tester.ensureVisible(find.byTooltip('選擇已有玩家').first);
    await tester.tap(find.byTooltip('選擇已有玩家').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Photo Player'));
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('🐯'), findsNothing);
  });
}
