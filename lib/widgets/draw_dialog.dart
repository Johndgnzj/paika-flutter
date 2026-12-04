import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/game.dart';
import '../providers/game_provider.dart';

/// 流局對話框 - 簡化版，直接確認即可
class DrawDialog extends StatelessWidget {
  final Game game;

  const DrawDialog({super.key, required this.game});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('🌊 流局'),
      content: const Text('確定要流局嗎？\n莊家將會連莊。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        ElevatedButton(
          onPressed: () async {
            await _recordDraw(context);
            if (context.mounted) {
              Navigator.pop(context);
            }
          },
          child: const Text('確認流局'),
        ),
      ],
    );
  }

  Future<void> _recordDraw(BuildContext context) async {
    // 由 provider 以最新牌局狀態建立快照（含換將判斷）
    await context.read<GameProvider>().recordDraw();
  }
}
