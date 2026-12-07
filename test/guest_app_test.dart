import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:paika/main.dart';
import 'package:paika/providers/game_provider.dart';
import 'package:paika/screens/auth_screen.dart';
import 'package:paika/screens/game_play_screen.dart';
import 'package:paika/screens/home_screen.dart';

void main() {
  testWidgets('a new installation can start and persist a game without Firebase or registration', (tester) async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: '牌咖', packageName: 'test.paika', version: 'test',
      buildNumber: '1', buildSignature: '',
    );
    await tester.pumpWidget(const MahjongScorerApp());
    await tester.pumpAndSettle();
    expect(find.byType(AuthScreen), findsOneWidget);
    await tester.tap(find.text('免註冊，開始記牌'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    await tester.tap(find.text('開始新局'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('開始打牌'));
    await tester.tap(find.text('開始打牌'));
    await tester.pumpAndSettle();
    expect(find.byType(GamePlayScreen), findsOneWidget);
    final provider = tester.element(find.byType(GamePlayScreen)).read<GameProvider>();
    expect(provider.isGuest, isTrue);
    expect(provider.currentGame, isNotNull);
    expect(provider.canManagePlayers, isFalse);
    expect(provider.error, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
