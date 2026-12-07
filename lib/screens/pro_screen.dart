import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/auth_service.dart';
import '../services/pro_service.dart';
import '../providers/game_provider.dart';
import '../models/feature_access.dart';
import 'auth_screen.dart';

class ProScreen extends StatelessWidget {
  const ProScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final pro = context.watch<ProService>();
    final auth = context.watch<AuthService>();
    final game = context.watch<GameProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('牌咖 Pro')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Icon(Icons.workspace_premium, size: 64),
          const SizedBox(height: 16),
          Text(
            pro.hasPro ? '已解鎖牌咖 Pro' : '記住每一位牌咖，累積牌桌戰績',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 16),
          ListTile(
            leading: const Icon(Icons.people),
            title: const Text('管理常用玩家'),
            subtitle: const Text('開局快速選用，玩家改名也能延續戰績'),
            trailing: Text(game.canManagePlayers ? '可用' : '未開放'),
          ),
          ListTile(
            leading: const Icon(Icons.insights),
            title: const Text('完整歷程與對手統計'),
            subtitle: const Text('累積場次、胡牌、自摸、放槍與成績趨勢'),
            trailing: Text(game.canViewStatistics ? '可用' : '未開放'),
          ),
          const Divider(),
          const Text('免費版可免註冊記分、結算及回看單場紀錄。各場獨立，紀錄保存在目前裝置。'),
          const SizedBox(height: 24),
          if (!pro.hasPro) ...[
            const Text(
              '預定推廣價 NT\$149・正式價 NT\$199\n一次性解鎖，不自動續費。',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            const Text('購買尚未開放；開賣時以商店付款畫面顯示的價格為準。'),
            const SizedBox(height: 12),
            const FilledButton(onPressed: null, child: Text('尚未開放購買')),
          ],
          if (!auth.isLoggedIn)
            TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const AuthScreen()),
              ),
              child: const Text('登入／註冊帳號'),
            ),
          if (auth.isLoggedIn)
            TextButton(
              onPressed: pro.isLoading
                  ? null
                  : () async {
                      await pro.refresh();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            pro.error ??
                                (pro.hasPro ? 'Pro 權益已更新' : '目前尚無已驗證的 Pro 權益'),
                          ),
                        ),
                      );
                    },
              child: const Text('重新確認帳號權益'),
            ),
          const SizedBox(height: 16),
          const Text('AI 求助尚未推出，未包含在本次解鎖承諾中。'),
        ],
      ),
    );
  }
}

/// The gate lives at the screen boundary, including direct navigation.
class ProGate extends StatelessWidget {
  final Widget child;
  final ManagedFeature feature;
  const ProGate({
    super.key,
    required this.child,
    this.feature = ManagedFeature.playerManagement,
  });

  @override
  Widget build(BuildContext context) =>
      (feature == ManagedFeature.statistics
          ? context.watch<GameProvider>().canViewStatistics
          : context.watch<GameProvider>().canManagePlayers)
      ? child
      : const ProScreen();
}
