import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paika/models/player_profile.dart';
import 'package:paika/widgets/player_avatar.dart';

PlayerProfile selfProfile({String emoji = '🐯'}) => PlayerProfile(
      id: 'self',
      accountId: 'account',
      name: 'jay',
      emoji: emoji,
      isSelf: true,
      createdAt: DateTime(2026),
      lastPlayedAt: DateTime(2026),
    );

Future<void> pump(WidgetTester tester, Widget child) =>
    tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: child))));

void main() {
  testWidgets('有自己的玩家檔案時，與首頁相同顯示其頭像，不顯示帳號字首', (tester) async {
    await pump(
      tester,
      SelfAccountAvatar(selfProfile: selfProfile(), size: 56),
    );
    expect(find.text('🐯'), findsOneWidget);
    expect(find.text('J'), findsNothing);
    expect(find.text('j'), findsNothing);
  });

  testWidgets('沒有自己的玩家檔案也沒有帳號照片時，與首頁相同顯示 🀄', (tester) async {
    await pump(tester, const SelfAccountAvatar(selfProfile: null));
    expect(find.text('🀄'), findsOneWidget);
  });

  testWidgets('沒有自己的玩家檔案但有帳號照片時，顯示照片', (tester) async {
    // 1x1 透明 PNG
    const png =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
    await pump(
      tester,
      const SelfAccountAvatar(selfProfile: null, accountPhotoData: png),
    );
    final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
    expect(avatar.backgroundImage, isA<MemoryImage>());
    expect(find.text('🀄'), findsNothing);
  });
}
