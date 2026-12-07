import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../providers/game_provider.dart';
import '../models/player.dart';
import '../models/settings.dart';
import '../utils/constants.dart';
import '../widgets/animation_helpers.dart';
import '../widgets/player_avatar.dart';
import 'game_play_screen.dart';
import 'pro_screen.dart';

class GameSetupScreen extends StatefulWidget {
  const GameSetupScreen({super.key});

  @override
  State<GameSetupScreen> createState() => _GameSetupScreenState();
}

class _GameSetupScreenState extends State<GameSetupScreen> {
  final _uuid = const Uuid();
  bool _initialized = false;
  bool _starting = false;

  // 玩家資料
  late List<Player> _players;
  late List<TextEditingController> _nameControllers;

  // 設定
  int _baseScore = 50;
  int _maxTai = 20;
  bool _selfDrawAddTai = false;
  bool _dealerTai = true;
  bool _consecutiveTai = true;

  @override
  void initState() {
    super.initState();

    // 預設玩家（若無歷史紀錄時使用）
    _players = List.generate(4, (index) {
      return Player(
        id: _uuid.v4(),
        name: AppConstants.defaultNames[index],
        emoji: AppConstants.defaultEmojis[index],
      );
    });

    _nameControllers = List.generate(4, (index) {
      return TextEditingController(text: _players[index].name);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;

    // 從上一局載入玩家（若存在）
    final history = Provider.of<GameProvider>(
      context,
      listen: false,
    ).gameHistory;
    if (context.read<GameProvider>().canManagePlayers && history.isNotEmpty) {
      final lastGame = history.first; // 最新在前
      for (int i = 0; i < 4 && i < lastGame.players.length; i++) {
        _players[i] = Player(
          id: _uuid.v4(), // 新 ID，避免與舊局衝突
          name: lastGame.players[i].name,
          emoji: lastGame.players[i].emoji,
          userId: lastGame.players[i].userId, // 保留 profile 綁定
        );
        _nameControllers[i].text = _players[i].name;
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _nameControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('新局設定')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 底台設定
            _buildScoreSettings(),
            const SizedBox(height: 32),

            // 進階設定
            _buildAdvancedSettings(),
            const SizedBox(height: 32),

            // 玩家設定
            _buildPlayersSection(),
            const SizedBox(height: 32),

            // 開始按鈕
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _starting ? null : _startGame,
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                ),
                child: const Text('開始打牌', style: TextStyle(fontSize: 22)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScoreSettings() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '底台設定',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),

        // 快速選擇
        const Text('快速選擇：', style: TextStyle(fontSize: 16, color: Colors.grey)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: GameSettings.defaultCombinations.map((combo) {
            final base = combo['base']!;
            final max = combo['max']!;
            final isSelected = base == _baseScore && max == _maxTai;

            return FilterChip(
              label: Text('$base×$max'),
              selected: isSelected,
              onSelected: (selected) {
                setState(() {
                  _baseScore = base;
                  _maxTai = max;
                });
              },
            );
          }).toList(),
        ),

        const SizedBox(height: 16),

        // 自訂底分
        Row(
          children: [
            const Expanded(
              flex: 2,
              child: Text('底：', style: TextStyle(fontSize: 16)),
            ),
            Expanded(
              flex: 3,
              child: TextField(
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  suffixText: '元',
                  isDense: true,
                ),
                controller: TextEditingController(text: _baseScore.toString()),
                onChanged: (value) {
                  final parsed = int.tryParse(value);
                  if (parsed != null) {
                    setState(() {
                      _baseScore = parsed;
                    });
                  }
                },
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // 上限台數
        Row(
          children: [
            const Expanded(
              flex: 2,
              child: Text('台：', style: TextStyle(fontSize: 16)),
            ),
            Expanded(
              flex: 3,
              child: TextField(
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  suffixText: '台',
                  isDense: true,
                ),
                controller: TextEditingController(text: _maxTai.toString()),
                onChanged: (value) {
                  final parsed = int.tryParse(value);
                  if (parsed != null) {
                    setState(() {
                      _maxTai = parsed;
                    });
                  }
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAdvancedSettings() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '進階設定',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),

        SwitchListTile(
          title: const Text('自摸加台', style: TextStyle(fontSize: 16)),
          subtitle: const Text('自摸時額外加 1 台', style: TextStyle(fontSize: 14)),
          value: _selfDrawAddTai,
          onChanged: (value) {
            setState(() {
              _selfDrawAddTai = value;
            });
          },
          contentPadding: const EdgeInsets.symmetric(vertical: 4),
        ),

        SwitchListTile(
          title: const Text('自動計算莊家台數', style: TextStyle(fontSize: 16)),
          subtitle: const Text('莊家胡牌自動多算 1 台', style: TextStyle(fontSize: 14)),
          value: _dealerTai,
          onChanged: (value) {
            setState(() {
              _dealerTai = value;
            });
          },
          contentPadding: const EdgeInsets.symmetric(vertical: 4),
        ),

        SwitchListTile(
          title: const Text('自動計算連莊台數', style: TextStyle(fontSize: 16)),
          subtitle: const Text('連莊時自動多算對應台數', style: TextStyle(fontSize: 14)),
          value: _consecutiveTai,
          onChanged: (value) {
            setState(() {
              _consecutiveTai = value;
            });
          },
          contentPadding: const EdgeInsets.symmetric(vertical: 4),
        ),
      ],
    );
  }

  Widget _buildPlayersSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '玩家設定',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),

        // 四個玩家
        Column(
          children: List.generate(4, (index) {
            return _buildPlayerCard(index);
          }),
        ),
      ],
    );
  }

  Widget _buildPlayerCard(int index) {
    final player = _players[index];
    final windName = AppConstants.windNames[index];

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            // 風位
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Center(
                child: Text(
                  windName,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),

            const SizedBox(width: 12),

            // Emoji
            InkWell(
              onTap: () => _editEmoji(index),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: PlayerGameAvatar(player: player, size: 28),
              ),
            ),

            const SizedBox(width: 12),

            // 名稱
            Expanded(
              child: TextField(
                decoration: const InputDecoration(
                  hintText: '輸入名稱',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                controller: _nameControllers[index],
                onChanged: (value) {
                  _players[index] = player.copyWith(name: value);
                },
              ),
            ),

            const SizedBox(width: 8),

            // 選擇已有玩家
            IconButton(
              icon: const Icon(Icons.person_search, size: 24),
              tooltip: '選擇已有玩家',
              onPressed: () => _showProfilePicker(index),
            ),
          ],
        ),
      ),
    );
  }

  void _showProfilePicker(int index) {
    if (!context.read<GameProvider>().canManagePlayers) {
      Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => const ProScreen()),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      builder: (sheetContext) {
        final profiles = context.read<GameProvider>().playerProfiles;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  '選擇玩家',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              const Divider(height: 1),
              // 即時新增玩家
              ListTile(
                leading: Icon(
                  Icons.person_add,
                  color: Theme.of(sheetContext).colorScheme.primary,
                ),
                title: Text(
                  '新增玩家',
                  style: TextStyle(
                    color: Theme.of(sheetContext).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showAddPlayerDialog(index);
                },
              ),
              const Divider(height: 1),
              if (profiles.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Text('尚未登錄任何玩家', style: TextStyle(color: Colors.grey)),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: profiles.length,
                    itemBuilder: (context, i) {
                      final profile = profiles[i];
                      return ListTile(
                        leading: PlayerAvatar(profile: profile, size: 28),
                        title: Text(profile.name),
                        onTap: () {
                          setState(() {
                            _players[index] = _players[index].copyWith(
                              userId: profile.id,
                              name: profile.name,
                              emoji: profile.emoji,
                            );
                            _nameControllers[index].text = profile.name;
                          });
                          Navigator.pop(context);
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// 即時新增玩家檔案，並帶入指定座位
  void _showAddPlayerDialog(int index) {
    final nameController = TextEditingController();
    String selectedEmoji = AppConstants.availableEmojis.first;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (dialogCtx, setLocal) {
            return AlertDialog(
              title: const Text('新增玩家'),
              content: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: () => _pickEmoji(
                      dialogCtx,
                      (e) => setLocal(() => selectedEmoji = e),
                    ),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(dialogCtx).colorScheme.outlineVariant,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        selectedEmoji,
                        style: const TextStyle(fontSize: 28),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: nameController,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: '玩家名稱',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('取消'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final name = nameController.text.trim();
                    if (name.isEmpty) return;
                    final provider = context.read<GameProvider>();
                    final profile = await provider.addPlayerProfile(
                      name,
                      selectedEmoji,
                    );
                    if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                    if (!mounted) return;
                    if (profile != null) {
                      setState(() {
                        _players[index] = _players[index].copyWith(
                          userId: profile.id,
                          name: profile.name,
                          emoji: profile.emoji,
                        );
                        _nameControllers[index].text = profile.name;
                      });
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('新增失敗，請確認已登入')),
                      );
                    }
                  },
                  child: const Text('新增'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// 共用的 emoji 選擇器
  void _pickEmoji(BuildContext ctx, void Function(String) onPicked) {
    showDialog(
      context: ctx,
      builder: (gridCtx) => AlertDialog(
        title: const Text('選擇圖示'),
        content: SizedBox(
          width: double.maxFinite,
          child: GridView.count(
            shrinkWrap: true,
            crossAxisCount: 4,
            children: AppConstants.availableEmojis.map((emoji) {
              return InkWell(
                onTap: () {
                  onPicked(emoji);
                  Navigator.pop(gridCtx);
                },
                child: Center(
                  child: Text(emoji, style: const TextStyle(fontSize: 32)),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  void _editEmoji(int index) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('選擇圖示'),
          content: SizedBox(
            width: double.maxFinite,
            child: GridView.count(
              shrinkWrap: true,
              crossAxisCount: 4,
              children: AppConstants.availableEmojis.map((emoji) {
                return InkWell(
                  onTap: () {
                    setState(() {
                      _players[index] = _players[index].copyWith(emoji: emoji);
                    });
                    Navigator.pop(context);
                  },
                  child: Center(
                    child: Text(emoji, style: const TextStyle(fontSize: 32)),
                  ),
                );
              }).toList(),
            ),
          ),
        );
      },
    );
  }

  Future<void> _startGame() async {
    if (_starting) return;
    // 驗證
    if (_players.any((p) => p.name.trim().isEmpty)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('請填寫所有玩家名稱')));
      return;
    }

    final provider = context.read<GameProvider>();
    // 以帳號設定為基礎（保留詐胡規則、自訂牌型等），再套上本局選定的底台與加台規則
    final settings = provider.settings.copyWith(
      baseScore: _baseScore,
      maxTai: _maxTai,
      selfDrawAddTai: _selfDrawAddTai,
      dealerTai: _dealerTai,
      consecutiveTai: _consecutiveTai,
    );

    setState(() => _starting = true);
    try {
      await provider.createGame(players: _players, customSettings: settings);
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        FadeSlidePageRoute(page: const GamePlayScreen()),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('無法建立牌局，請重試。')));
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }
}
