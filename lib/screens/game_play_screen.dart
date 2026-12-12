import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:wakelock_plus/wakelock_plus.dart';
import '../providers/game_provider.dart';
import '../models/game.dart';
import '../models/player.dart';
import '../services/calculation_service.dart';
import '../models/round.dart';
import '../services/firestore_service.dart';
import '../services/sound_service.dart';
import '../services/voice_scoring_service.dart';
import '../utils/constants.dart';
import '../utils/table_layout.dart';
import '../widgets/animation_helpers.dart';
import '../widgets/multi_win_dialog.dart';
import '../widgets/swap_position_dialog.dart';
import '../widgets/draw_dialog.dart';
import '../widgets/quick_score_dialog.dart';
import '../widgets/voice_input_overlay.dart';
import '../widgets/player_avatar.dart';
import '../widgets/settlement_dialog.dart';
import 'game_detail_screen.dart';
import '../widgets/win_announcement_overlay.dart';

/// 螢幕寬度小於此值時，AppBar 只保留語音與選單按鈕，其餘收進選單
const double _compactAppBarWidth = 400;

class GamePlayScreen extends StatefulWidget {
  const GamePlayScreen({super.key});

  @override
  State<GamePlayScreen> createState() => _GamePlayScreenState();
}

class _GamePlayScreenState extends State<GamePlayScreen>
    with WidgetsBindingObserver {
  late stt.SpeechToText _speech;
  bool _isListening = false;
  String _currentRecognizedText = '';
  bool _hasShownVoicePermissionInfo = false;

  // 自動更新模式
  bool _isMonitorMode = false;
  Timer? _monitorTimer;
  int _monitorCountdown = 10;
  bool _isMonitorRefreshing = false;

  // 胡牌公告 overlay
  int _prevRoundCount = 0;
  bool _showWinAnnouncement = false;
  Round? _announcedRound;
  Game? _announcedGame;
  bool _manualAnnouncement = false; // true = 手動叫出，不播音效

  // GameProvider listener（用於偵測新局）
  GameProvider? _gameProvider;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _speech = stt.SpeechToText();
    // 牌局進行中保持螢幕喚醒（手機網頁：Screen Wake Lock API；不支援時自動忽略）
    unawaited(WakelockPlus.enable().catchError((Object _) {}));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provider = context.read<GameProvider>();
    if (_gameProvider != provider) {
      _gameProvider?.removeListener(_onGameChanged);
      _gameProvider = provider;
      _gameProvider!.addListener(_onGameChanged);
    }
  }

  /// GameProvider 變化時呼叫（在 build 外，安全 setState）
  void _onGameChanged() {
    if (!_isMonitorMode || !mounted) return;
    final game = _gameProvider?.currentGame;
    if (game == null) return;

    final newCount = game.rounds.length;
    if (newCount > _prevRoundCount && game.rounds.isNotEmpty) {
      final latestRound = game.rounds.last;
      final isWinRound =
          latestRound.type == RoundType.win ||
          latestRound.type == RoundType.selfDraw ||
          latestRound.type == RoundType.multiWin;
      if (isWinRound && !_showWinAnnouncement) {
        setState(() {
          _showWinAnnouncement = true;
          _announcedRound = latestRound;
          _announcedGame = game;
          _manualAnnouncement = false;
        });
      }
    }
    if (newCount != _prevRoundCount) {
      setState(() => _prevRoundCount = newCount);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_speech.cancel().catchError((Object _) {}));
    SoundService.stop();
    _gameProvider?.removeListener(_onGameChanged);
    _monitorTimer?.cancel();
    // 離開牌局畫面，恢復正常待機行為
    unawaited(WakelockPlus.disable().catchError((Object _) {}));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    unawaited(_speech.cancel().catchError((Object _) {}));
    SoundService.stop();
    if (mounted && _isListening) setState(() => _isListening = false);
  }

  // --- 監測模式 ---

  void _enterMonitorMode(Game game) {
    if (context.read<GameProvider>().isGuest) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('免註冊牌局保存在本機；跨裝置記分板需要登入帳號。')));
      return;
    }
    _monitorTimer?.cancel();
    setState(() {
      _isMonitorMode = true;
      _monitorCountdown = 10;
      _isMonitorRefreshing = false;
      _prevRoundCount = game.rounds.length; // 從當前局數開始計，不回放舊公告
      _showWinAnnouncement = false;
    });
    _monitorTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _monitorCountdown--;
        if (_monitorCountdown <= 0) {
          _monitorCountdown = 10;
          _monitorRefresh(game.id);
        }
      });
    });
  }

  void _exitMonitorMode() {
    _monitorTimer?.cancel();
    _monitorTimer = null;
    setState(() => _isMonitorMode = false);
  }

  Future<void> _monitorRefresh(String gameId) async {
    if (_isMonitorRefreshing) return;
    setState(() => _isMonitorRefreshing = true);
    try {
      // 備用輪詢：直接從 Firestore 拉最新資料並更新 provider
      // （real-time stream 應已在跑，此為保險機制）
      final game = await FirestoreService.loadGame(gameId);
      if (game != null && mounted) {
        context.read<GameProvider>().applyRemoteGame(game);
      }
    } finally {
      if (mounted) setState(() => _isMonitorRefreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 窄螢幕把音效與自動更新模式收進選單，讓標題（圈風局數、連莊）完整顯示
    final compactAppBar =
        MediaQuery.sizeOf(context).width < _compactAppBarWidth;
    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: Consumer<GameProvider>(
              builder: (context, provider, _) {
                final game = provider.currentGame;
                if (game == null) return const Text('遊戲');

                return FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${game.currentWindDisplay}${game.consecutiveWins > 0 ? " 連 ${game.consecutiveWins}" : ""}',
                  ),
                );
              },
            ),
            actions: [
              // 音效快速開關
              if (!compactAppBar)
                Consumer<GameProvider>(
                  builder: (context, provider, _) {
                    final enabled = provider.accountSettings.soundEnabled;
                    return IconButton(
                      icon: Icon(enabled ? Icons.volume_up : Icons.volume_off),
                      tooltip: enabled ? '關閉音效' : '開啟音效',
                      onPressed: () => provider.setSoundEnabled(!enabled),
                    );
                  },
                ),
              IconButton(
                icon: Icon(
                  _isListening ? Icons.mic : Icons.mic_none,
                  color: _isListening ? Colors.red : null,
                ),
                onPressed: _toggleVoiceScoring,
                tooltip: '語音記分',
              ),
              if (!compactAppBar)
                Consumer<GameProvider>(
                  builder: (context, provider, _) {
                    final game = provider.currentGame;
                    if (game == null) return const SizedBox.shrink();
                    return IconButton(
                      icon: const Icon(Icons.monitor),
                      tooltip: '自動更新模式',
                      onPressed: () => _enterMonitorMode(game),
                    );
                  },
                ),
              PopupMenuButton<String>(
                onSelected: (value) {
                  final provider = context.read<GameProvider>();
                  switch (value) {
                    case 'sound':
                      provider.setSoundEnabled(
                        !provider.accountSettings.soundEnabled,
                      );
                      break;
                    case 'monitor':
                      final game = provider.currentGame;
                      if (game != null) _enterMonitorMode(game);
                      break;
                    case 'detail':
                      _showGameDetail();
                      break;
                    case 'dealer':
                      _showSetDealerDialog();
                      break;
                    case 'swap':
                      _showSwapDialog();
                      break;
                    case 'undo':
                      _undoLastRound();
                      break;
                    case 'settle':
                      _showSettlementDialog();
                      break;
                    case 'finish':
                      _finishGame();
                      break;
                  }
                },
                itemBuilder: (context) {
                  final soundEnabled = context
                      .read<GameProvider>()
                      .accountSettings
                      .soundEnabled;
                  return [
                    if (compactAppBar) ...[
                      PopupMenuItem(
                        value: 'sound',
                        child: Row(
                          children: [
                            Icon(
                              soundEnabled ? Icons.volume_off : Icons.volume_up,
                            ),
                            const SizedBox(width: 8),
                            Text(soundEnabled ? '關閉音效' : '開啟音效'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'monitor',
                        child: Row(
                          children: [
                            Icon(Icons.monitor),
                            SizedBox(width: 8),
                            Text('自動更新模式'),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(),
                    ],
                    const PopupMenuItem(
                      value: 'detail',
                      child: Row(
                        children: [
                          Icon(Icons.info_outline),
                          SizedBox(width: 8),
                          Text('查看詳情'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'dealer',
                      child: Row(
                        children: [
                          Icon(Icons.person_pin),
                          SizedBox(width: 8),
                          Text('指定莊家'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'swap',
                      child: Row(
                        children: [
                          Icon(Icons.swap_horiz),
                          SizedBox(width: 8),
                          Text('換位置'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'undo',
                      child: Row(
                        children: [
                          Icon(Icons.undo),
                          SizedBox(width: 8),
                          Text('還原上局'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'settle',
                      child: Row(
                        children: [
                          Icon(Icons.calculate),
                          SizedBox(width: 8),
                          Text('結算'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'finish',
                      child: Row(
                        children: [
                          Icon(Icons.stop),
                          SizedBox(width: 8),
                          Text('結束牌局'),
                        ],
                      ),
                    ),
                  ];
                },
              ),
            ],
          ),
          body: Consumer<GameProvider>(
            builder: (context, provider, _) {
              final game = provider.currentGame;
              if (game == null) {
                return const Center(child: Text('沒有進行中的遊戲'));
              }

              return _buildMahjongTable(game);
            },
          ),
        ),

        // 語音輸入視覺反饋 overlay
        if (_isListening)
          VoiceInputOverlay(
            recognizedText: _currentRecognizedText,
            isListening: _isListening,
            onCancel: () async {
              setState(() {
                _isListening = false;
                _currentRecognizedText = '';
              });
              await _speech.stop();
            },
            onRetry: () async {
              // 重新開始語音辨識
              setState(() => _currentRecognizedText = '');
              await _speech.stop();
              await Future.delayed(const Duration(milliseconds: 300));
              _toggleVoiceScoring(); // 重新開始
            },
            onConfirm: () async {
              // 確認並處理語音輸入
              final text = _currentRecognizedText;
              setState(() {
                _isListening = false;
                _currentRecognizedText = '';
              });
              await _speech.stop();
              if (text.isNotEmpty) {
                _processVoiceInput(text);
              }
            },
          ),

        // 自動更新模式 badge（右下角小標示）
        if (_isMonitorMode && !_showWinAnnouncement)
          Positioned(right: 12, bottom: 20, child: _buildMonitorBadge()),

        // 胡牌全屏公告
        if (_showWinAnnouncement &&
            _announcedRound != null &&
            _announcedGame != null)
          Positioned.fill(
            child: Consumer<GameProvider>(
              builder: (context, provider, _) => WinAnnouncementOverlay(
                game: _announcedGame!,
                round: _announcedRound!,
                soundEnabled: provider.accountSettings.soundEnabled,
                soundVolume: provider.accountSettings.soundVolume,
                playSound: !_manualAnnouncement,
                autoClose: !_manualAnnouncement,
                onDismiss: () {
                  if (mounted) {
                    setState(() {
                      _showWinAnnouncement = false;
                      _announcedRound = null;
                      _announcedGame = null;
                      _manualAnnouncement = false;
                    });
                  }
                },
              ),
            ),
          ),
      ],
    );
  }

  /// 右上角「上一局」簡易卡片
  Widget _buildLastRoundCard(Game game, Round lastRound) {
    final winners = lastRound.type == RoundType.multiWin
        ? lastRound.winnerIds
              .map((id) {
                try {
                  return game.players.firstWhere((p) => p.id == id);
                } catch (_) {
                  return null;
                }
              })
              .whereType<Player>()
              .toList()
        : [
            if (lastRound.winnerId != null)
              () {
                try {
                  return game.players.firstWhere(
                    (p) => p.id == lastRound.winnerId,
                  );
                } catch (_) {
                  return null;
                }
              }(),
          ].whereType<Player>().toList();

    final typeIcon = lastRound.type == RoundType.selfDraw
        ? '🀄'
        : lastRound.type == RoundType.multiWin
        ? '🎯'
        : '🏆';

    return GestureDetector(
      onTap: () => _showLastRoundAnnouncement(game),
      child: Container(
        // 最小寬 80，分數位數較多（如 -1000）時自動加寬，避免溢出
        constraints: const BoxConstraints(minWidth: 80),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              typeIcon,
              style: const TextStyle(
                fontSize: 18,
                decoration: TextDecoration.none,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '上一局',
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 10,
                decoration: TextDecoration.none,
              ),
            ),
            const SizedBox(height: 4),
            // 每位贏家簡易分數
            ...winners.take(3).map((w) {
              final change = lastRound.scoreChanges[w.id] ?? 0;
              return Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  PlayerGameAvatar(player: w, size: 16),
                  const SizedBox(width: 2),
                  Text(
                    '+$change',
                    style: const TextStyle(
                      color: Colors.greenAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              );
            }),
            // 放槍者
            if (lastRound.loserId != null)
              () {
                try {
                  final loser = game.players.firstWhere(
                    (p) => p.id == lastRound.loserId,
                  );
                  final change = lastRound.scoreChanges[loser.id] ?? 0;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      PlayerGameAvatar(player: loser, size: 16),
                      const SizedBox(width: 2),
                      Text(
                        '$change',
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 11,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  );
                } catch (_) {
                  return const SizedBox.shrink();
                }
              }(),
          ],
        ),
      ),
    );
  }

  Widget _buildMonitorBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _isMonitorRefreshing
              ? const SizedBox(
                  width: 10,
                  height: 10,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: Colors.greenAccent,
                  ),
                )
              : const Icon(Icons.sync, color: Colors.greenAccent, size: 12),
          const SizedBox(width: 5),
          Text(
            '自動更新 ${_monitorCountdown}s',
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: _exitMonitorMode,
            child: const Icon(Icons.close, color: Colors.white38, size: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildMahjongTable(Game game) {
    final scores = game.currentScores;
    final lastRound = game.rounds.isEmpty ? null : game.rounds.last;
    final lastWinRound =
        lastRound != null &&
            (lastRound.type == RoundType.win ||
                lastRound.type == RoundType.selfDraw ||
                lastRound.type == RoundType.multiWin)
        ? lastRound
        : null;
    return SafeArea(
      top: false,
      maintainBottomViewPadding: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final landscape = width > constraints.maxHeight;
          final phoneLandscape =
              MediaQuery.sizeOf(context).shortestSide < 600 &&
              MediaQuery.orientationOf(context) == Orientation.landscape;
          return Stack(
            children: [
              // 麻將桌背景
              Center(
                child: Container(
                  width: constraints.maxWidth * 0.9,
                  height: constraints.maxHeight * 0.7,
                  decoration: BoxDecoration(
                    color: AppConstants.tableGreen.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: AppConstants.tableGreen,
                      width: 4,
                    ),
                  ),
                ),
              ),

              CustomMultiChildLayout(
                delegate: TableLayout(phoneLandscape: phoneLandscape),
                children: [
                  LayoutId(
                    id: TableSlot.controls,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: _buildCenterControls(
                        width,
                        landscape && !phoneLandscape,
                      ),
                    ),
                  ),
                  ..._buildPlayerPositions(
                    game,
                    scores,
                    TableLayout.cardWidthFor(width),
                    equalCardHeight: phoneLandscape,
                  ),
                  // 上一局結果小卡：由 TableLayout 放在不遮住座位卡的角落
                  if (lastWinRound != null)
                    LayoutId(
                      id: TableSlot.lastRound,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _buildLastRoundCard(game, lastWinRound),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCenterControls(double width, bool landscape) {
    final scale = TableLayout.centerScaleFor(width);
    final buttons = [
      _buildCenterButton(
        icon: Icons.nature,
        label: AppConstants.drawLabel,
        onTap: _showDrawDialog,
        scale: scale,
      ),
      _buildCenterButton(
        icon: Icons.casino,
        label: AppConstants.diceLabel,
        onTap: _showDiceDialog,
        scale: scale,
      ),
      _buildCenterButton(
        icon: Icons.whatshot,
        label: AppConstants.multiWinLabel,
        onTap: _showMultiWinDialog,
        scale: scale,
      ),
    ];
    return Flex(
      direction: landscape ? Axis.horizontal : Axis.vertical,
      mainAxisSize: MainAxisSize.min,
      spacing: TableLayout.gap * scale,
      children: buttons,
    );
  }

  List<Widget> _buildPlayerPositions(
    Game game,
    Map<String, int> scores,
    double cardWidth, {
    bool equalCardHeight = false,
  }) {
    final players = game.players;
    const seats = [
      TableSlot.right,
      TableSlot.top,
      TableSlot.left,
      TableSlot.bottom,
    ];

    return List.generate(4, (index) {
      final player = players[index];
      final score = scores[player.id] ?? 0;
      final isDealer = game.dealerSeat == index;
      // 風位標籤：相對於本將起莊座位（整個將都不變），與換位／指定莊家畫面共用規則
      final windPos = game.seatWindIndex(index);
      return LayoutId(
        id: seats[index],
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: _buildPlayerCard(
            player: player,
            score: score,
            windIndex: windPos,
            isDealer: isDealer,
            consecutiveWins: isDealer ? game.consecutiveWins : 0,
            onTap: () => _showPlayerActionDialog(player),
            cardWidth: cardWidth,
            cardHeight: equalCardHeight
                ? TableLayout.phoneCardHeightFor(cardWidth)
                : null,
          ),
        ),
      );
    });
  }

  Widget _buildPlayerCard({
    required Player player,
    required int score,
    required int windIndex,
    required bool isDealer,
    required int consecutiveWins,
    required VoidCallback onTap,
    required double cardWidth,
    double? cardHeight,
  }) {
    final s = cardWidth / TableLayout.maxCardWidth;
    final textScale = TableLayout.textScaleFor(s);
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // 莊家卡面：在卡片底色上疊一層淡金色後轉為不透明，避免牌桌框線透出、文字變淡
    final dealerCardColor = Color.alphaBlend(
      AppConstants.dealerColor.withValues(alpha: 0.16),
      colorScheme.surfaceContainerLow,
    );
    // 非莊家卡面：中性灰（主題底色偏金），與莊家的金色卡面明顯區隔
    final seatCardColor = isDark
        ? AppConstants.seatCardColorDark
        : AppConstants.seatCardColorLight;

    return TapScaleWrapper(
      onTap: onTap,
      child: Card(
        elevation: isDealer ? 6 : 4,
        margin: const EdgeInsets.all(TableLayout.cardMargin),
        color: isDealer ? dealerCardColor : seatCardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16 * s),
          side: isDealer
              ? BorderSide(color: AppConstants.dealerColor, width: 2.5 * s)
              : BorderSide.none,
        ),
        child: Container(
          width: cardWidth,
          height: cardHeight,
          padding: EdgeInsets.all(12 * s),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: cardWidth - 24 * s,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 風位 + 莊家標示
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          AppConstants.windNames[windIndex],
                          style: TextStyle(
                            fontSize: 18 * s * textScale,
                            fontWeight: FontWeight.bold,
                            color: Colors.blue,
                          ),
                        ),
                        if (isDealer) ...[
                          SizedBox(width: 6 * s),
                          // 金底深字的標籤，淺色與深色主題都清楚
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6 * s,
                              vertical: 1 * s,
                            ),
                            decoration: BoxDecoration(
                              color: AppConstants.dealerColor,
                              borderRadius: BorderRadius.circular(8 * s),
                            ),
                            child: Text(
                              consecutiveWins > 0 ? '莊 連$consecutiveWins' : '莊',
                              style: TextStyle(
                                fontSize: 14 * s * textScale,
                                fontWeight: FontWeight.bold,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  SizedBox(height: 8 * s),

                  // 頭像（有上傳照片則顯示照片，否則顯示 emoji）
                  PlayerGameAvatar(player: player, size: 46 * s * textScale),

                  SizedBox(height: 4 * s),

                  // 名稱
                  Text(
                    player.name,
                    style: TextStyle(
                      fontSize: 18 * s * textScale,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),

                  SizedBox(height: 8 * s),

                  // 分數（動畫）
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: AnimatedScoreText(
                      score: score,
                      style: TextStyle(
                        fontSize: 48 * s * textScale,
                        fontWeight: FontWeight.bold,
                        color: score > 0
                            ? AppConstants.winColor
                            : score < 0
                            ? AppConstants.loseColor
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCenterButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    double scale = 1.0,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return TapScaleWrapper(
      key: ValueKey('table-action-$label'),
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: 16 * scale,
          vertical: 12 * scale,
        ),
        decoration: BoxDecoration(
          color: isDark ? Colors.grey.shade800 : Colors.grey.shade200,
          borderRadius: BorderRadius.circular(20 * scale),
          border: Border.all(
            color: isDark ? Colors.grey.shade600 : Colors.grey.shade400,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 18 * scale,
              color: isDark ? Colors.grey.shade200 : Colors.grey.shade700,
            ),
            SizedBox(width: 4 * scale),
            Text(
              label,
              style: TextStyle(
                fontSize: 14 * scale,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey.shade200 : Colors.grey.shade700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showGameDetail() {
    final provider = context.read<GameProvider>();
    final game = provider.currentGame;

    if (game == null) return;

    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => GameDetailScreen(game: game)),
    );
  }

  /// 切換語音記分狀態
  void _toggleVoiceScoring() async {
    if (_isListening) {
      // 停止錄音
      setState(() {
        _isListening = false;
        _currentRecognizedText = '';
      });
      await _speech.stop();
    } else {
      // 首次使用：顯示說明對話框
      if (!_hasShownVoicePermissionInfo) {
        final shouldContinue = await _showVoicePermissionInfo();
        if (!shouldContinue) return;
        setState(() => _hasShownVoicePermissionInfo = true);
      }

      // 開始錄音
      final available = await _speech.initialize(
        onStatus: (status) {
          if (status == 'done' || status == 'notListening') {
            setState(() => _isListening = false);
          }
        },
        onError: (error) {
          setState(() {
            _isListening = false;
            _currentRecognizedText = '';
          });
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('語音辨識錯誤: ${error.errorMsg}')),
            );
          }
        },
      );

      if (!available) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('語音辨識功能不可用')));
        }
        return;
      }

      setState(() {
        _isListening = true;
        _currentRecognizedText = '';
      });

      await _speech.listen(
        onResult: (result) {
          // 即時更新辨識文字
          setState(() {
            _currentRecognizedText = result.recognizedWords;
          });

          // 不在這裡自動處理，等使用者點擊「確認」
        },
        localeId: 'zh_TW',
        listenOptions: stt.SpeechListenOptions(
          listenMode: stt.ListenMode.confirmation,
        ),
      );
    }
  }

  /// 顯示語音權限說明對話框
  Future<bool> _showVoicePermissionInfo() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.mic, color: Colors.red, size: 28),
            SizedBox(width: 8),
            Text('語音記分功能'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '📢 功能說明',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                '使用語音記分可以快速記錄牌局結果，說出：\n'
                '• 「小明胡阿華5台」\n'
                '• 「莊家自摸3台」\n'
                '系統會自動辨識並開啟記分視窗。',
                style: TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.amber),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.lightbulb, color: Colors.amber, size: 20),
                        SizedBox(width: 8),
                        Text(
                          '提高辨識準確度',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 8),
                    Text(
                      '建議玩家名稱使用繁體中文，可以大幅提升語音辨識的準確率。',
                      style: TextStyle(fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                '🔒 隱私說明',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                '首次使用需授予麥克風與語音辨識權限。辨識由系統或瀏覽器提供，可能需要網路並由其服務處理語音。牌咖不另行儲存錄音；辨識結果由您確認後才會記分。',
                style: TextStyle(fontSize: 13, color: Colors.grey),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('開始使用'),
          ),
        ],
      ),
    );

    return result ?? false;
  }

  /// 處理語音輸入
  void _processVoiceInput(String text) {
    final provider = context.read<GameProvider>();
    final game = provider.currentGame;

    if (game == null) return;

    // 解析語音指令
    final result = VoiceScoringService.parse(text, game);

    if (result.isValid) {
      // 解析成功，開啟快速記分對話框並預填
      showDialog(
        context: context,
        builder: (context) => QuickScoreDialog(
          game: game,
          selectedPlayer: result.winner!,
          prefillLoser: result.loser,
          prefillSelfDraw: result.isSelfDraw,
          prefillTai: result.tai,
        ),
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('辨識成功：${result.recognizedText}'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } else {
      // 解析失敗，顯示錯誤或部分結果
      if (mounted) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('語音辨識'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('辨識文字：${result.recognizedText}'),
                const SizedBox(height: 8),
                if (result.error != null)
                  Text(
                    '錯誤：${result.error}',
                    style: const TextStyle(color: Colors.red),
                  ),
                const SizedBox(height: 16),
                const Text(
                  '支援格式：',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Text('• 胡牌：「小明胡阿華5台」'),
                const Text('• 自摸：「莊家自摸3台」'),
                const Text('• 支援風位：東家、南家、西家、北家'),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('關閉'),
              ),
              if (result.winner != null)
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    showDialog(
                      context: context,
                      builder: (context) => QuickScoreDialog(
                        game: game,
                        selectedPlayer: result.winner!,
                        prefillLoser: result.loser,
                        prefillSelfDraw: result.isSelfDraw,
                        prefillTai: result.tai,
                      ),
                    );
                  },
                  child: const Text('手動調整'),
                ),
            ],
          ),
        );
      }
    }
  }

  void _showPlayerActionDialog(Player player) {
    final provider = context.read<GameProvider>();
    final game = provider.currentGame;

    if (game == null) return;

    showDialog(
      context: context,
      builder: (context) =>
          QuickScoreDialog(game: game, selectedPlayer: player),
    );
  }

  void _showMultiWinDialog() {
    final provider = context.read<GameProvider>();
    final game = provider.currentGame;

    if (game == null) return;

    showDialog(
      context: context,
      builder: (context) => MultiWinDialog(game: game),
    );
  }

  void _showDrawDialog() {
    final provider = context.read<GameProvider>();
    final game = provider.currentGame;

    if (game == null) return;

    showDialog(
      context: context,
      builder: (context) => DrawDialog(game: game),
    );
  }

  void _showDiceDialog() {
    showDialog(context: context, builder: (context) => const _DiceDialog());
  }

  /// 顯示上一局結果（不播音效）
  void _showLastRoundAnnouncement(Game game) {
    if (game.rounds.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('目前沒有任何局數記錄')));
      return;
    }
    final lastRound = game.rounds.last;
    final isWinRound =
        lastRound.type == RoundType.win ||
        lastRound.type == RoundType.selfDraw ||
        lastRound.type == RoundType.multiWin;
    if (!isWinRound) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('上一局為流局或詐胡，無公告可顯示')));
      return;
    }
    setState(() {
      _showWinAnnouncement = true;
      _announcedRound = lastRound;
      _announcedGame = game;
      _manualAnnouncement = true;
    });
  }

  void _showSetDealerDialog() {
    final provider = context.read<GameProvider>();
    final game = provider.currentGame;

    if (game == null) return;

    showDialog(
      context: context,
      builder: (context) => _SetDealerDialog(game: game),
    );
  }

  void _showSwapDialog() {
    final provider = context.read<GameProvider>();
    final game = provider.currentGame;

    if (game == null) return;

    showDialog(
      context: context,
      builder: (context) => SwapPositionDialog(game: game),
    );
  }

  void _showSettlementDialog() {
    final provider = context.read<GameProvider>();
    final game = provider.currentGame;

    if (game == null) return;

    showDialog(
      context: context,
      builder: (context) => SettlementDialog(game: game),
    );
  }

  Future<void> _undoLastRound() async {
    final provider = context.read<GameProvider>();
    final game = provider.currentGame;

    if (game == null || game.rounds.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('沒有可還原的紀錄')));
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('確認還原'),
        content: const Text('確定要還原上一局嗎？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('確認'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await provider.undoLastRound();
    }
  }

  Future<void> _finishGame() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('結束牌局'),
        content: const Text('確定要結束當前牌局嗎？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('確定'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      await context.read<GameProvider>().finishGame();
      if (mounted) {
        Navigator.pop(context);
      }
    }
  }
}

// 胡牌對話框
class _WinDialog extends StatefulWidget {
  final Game game;
  final Player winner;

  const _WinDialog({required this.game, required this.winner});

  @override
  State<_WinDialog> createState() => _WinDialogState();
}

class _WinDialogState extends State<_WinDialog> {
  Player? _loser;
  int _tai = 0;
  int _flowers = 0;

  @override
  Widget build(BuildContext context) {
    final losers = widget.game.players
        .where((p) => p.id != widget.winner.id)
        .toList();

    final provider = context.read<GameProvider>();
    final settings = widget.game.settings;

    return AlertDialog(
      title: Text('${widget.winner.emoji} ${widget.winner.name} 胡牌'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('誰放槍？', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: losers.map((player) {
                return ChoiceChip(
                  label: Text('${player.emoji} ${player.name}'),
                  selected: _loser == player,
                  onSelected: (selected) {
                    setState(() {
                      _loser = selected ? player : null;
                    });
                  },
                );
              }).toList(),
            ),

            const SizedBox(height: 16),

            const Text('台數：', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: AppConstants.commonTai.map((tai) {
                return ChoiceChip(
                  label: Text('$tai 台'),
                  selected: _tai == tai,
                  onSelected: (selected) {
                    setState(() {
                      _tai = tai;
                    });
                  },
                );
              }).toList(),
            ),

            const SizedBox(height: 8),
            TextField(
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '自訂台數',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (value) {
                final parsed = int.tryParse(value);
                if (parsed != null) {
                  setState(() {
                    _tai = parsed;
                  });
                }
              },
            ),

            const SizedBox(height: 16),

            TextField(
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '花牌',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              controller: TextEditingController(text: _flowers.toString()),
              onChanged: (value) {
                final parsed = int.tryParse(value);
                if (parsed != null) {
                  setState(() {
                    _flowers = parsed;
                  });
                }
              },
            ),

            if (_loser != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.blue.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  CalculationService.getScorePreview(
                    settings: settings,
                    tai: _tai,
                    flowers: _flowers,
                    isSelfDraw: false,
                    isDealer:
                        (widget.winner.id == widget.game.dealer.id ||
                        _loser!.id == widget.game.dealer.id),
                    consecutiveWins: widget.game.consecutiveWins,
                  ),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        ElevatedButton(
          onPressed: _loser == null
              ? null
              : () async {
                  await provider.recordWin(
                    winnerId: widget.winner.id,
                    loserId: _loser!.id,
                    tai: _tai,
                    flowers: _flowers,
                  );
                  if (context.mounted) {
                    Navigator.pop(context);
                  }
                },
          child: const Text('確認'),
        ),
      ],
    );
  }
}

// 自摸對話框
class _SelfDrawDialog extends StatefulWidget {
  final Game game;
  final Player winner;

  const _SelfDrawDialog({required this.game, required this.winner});

  @override
  State<_SelfDrawDialog> createState() => _SelfDrawDialogState();
}

class _SelfDrawDialogState extends State<_SelfDrawDialog> {
  int _tai = 0;
  int _flowers = 0;

  @override
  Widget build(BuildContext context) {
    final provider = context.read<GameProvider>();
    final settings = widget.game.settings;

    return AlertDialog(
      title: Text('${widget.winner.emoji} ${widget.winner.name} 自摸'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('台數：', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: AppConstants.commonTai.map((tai) {
                return ChoiceChip(
                  label: Text('$tai 台'),
                  selected: _tai == tai,
                  onSelected: (selected) {
                    setState(() {
                      _tai = tai;
                    });
                  },
                );
              }).toList(),
            ),

            const SizedBox(height: 8),
            TextField(
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '自訂台數',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (value) {
                final parsed = int.tryParse(value);
                if (parsed != null) {
                  setState(() {
                    _tai = parsed;
                  });
                }
              },
            ),

            const SizedBox(height: 16),

            TextField(
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '花牌',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              controller: TextEditingController(text: _flowers.toString()),
              onChanged: (value) {
                final parsed = int.tryParse(value);
                if (parsed != null) {
                  setState(() {
                    _flowers = parsed;
                  });
                }
              },
            ),

            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                CalculationService.getScorePreview(
                  settings: settings,
                  tai: _tai,
                  flowers: _flowers,
                  isSelfDraw: true,
                  isDealer: (widget.winner.id == widget.game.dealer.id),
                  consecutiveWins: widget.game.consecutiveWins,
                ),
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        ElevatedButton(
          onPressed: () async {
            await provider.recordSelfDraw(
              winnerId: widget.winner.id,
              tai: _tai,
              flowers: _flowers,
            );
            if (context.mounted) {
              Navigator.pop(context);
            }
          },
          child: const Text('確認'),
        ),
      ],
    );
  }
}

// 骰子滾動動畫對話框
class _DiceDialog extends StatefulWidget {
  const _DiceDialog();

  @override
  State<_DiceDialog> createState() => _DiceDialogState();
}

class _DiceDialogState extends State<_DiceDialog>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  final math.Random _random = math.Random();

  int _displayDice1 = 1;
  int _displayDice2 = 1;
  int _displayDice3 = 1;
  late int _finalDice1;
  late int _finalDice2;
  late int _finalDice3;
  bool _isRolling = true;

  @override
  void initState() {
    super.initState();
    _finalDice1 = _random.nextInt(6) + 1;
    _finalDice2 = _random.nextInt(6) + 1;
    _finalDice3 = _random.nextInt(6) + 1;

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    _controller.addListener(_onAnimationUpdate);
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        setState(() {
          _isRolling = false;
          _displayDice1 = _finalDice1;
          _displayDice2 = _finalDice2;
          _displayDice3 = _finalDice3;
        });
      }
    });

    _controller.forward();
  }

  void _onAnimationUpdate() {
    final progress = _controller.value;
    if (progress < 0.8) {
      setState(() {
        _displayDice1 = _random.nextInt(6) + 1;
        _displayDice2 = _random.nextInt(6) + 1;
        _displayDice3 = _random.nextInt(6) + 1;
      });
    }
  }

  void _reroll() {
    setState(() {
      _isRolling = true;
      _finalDice1 = _random.nextInt(6) + 1;
      _finalDice2 = _random.nextInt(6) + 1;
      _finalDice3 = _random.nextInt(6) + 1;
    });
    _controller.forward(from: 0.0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('🎲 ${AppConstants.diceLabel}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildAnimatedDice(_displayDice1),
              const SizedBox(width: 12),
              _buildAnimatedDice(_displayDice2),
              const SizedBox(width: 12),
              _buildAnimatedDice(_displayDice3),
            ],
          ),
          const SizedBox(height: 16),
          AnimatedOpacity(
            opacity: _isRolling ? 0.0 : 1.0,
            duration: const Duration(milliseconds: 200),
            child: Text(
              '合計：${_finalDice1 + _finalDice2 + _finalDice3}',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: _reroll, child: const Text('再擲一次')),
        ElevatedButton(
          onPressed: _isRolling ? null : () => Navigator.pop(context),
          child: const Text('確定'),
        ),
      ],
    );
  }

  Widget _buildAnimatedDice(int value) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final shakeOffset = _isRolling
            ? math.sin(_controller.value * 20 * math.pi) *
                  3 *
                  (1 - _controller.value)
            : 0.0;
        return Transform.translate(
          offset: Offset(shakeOffset, 0),
          child: Image.asset(
            'assets/images/dice-$value.png',
            width: 52,
            height: 52,
          ),
        );
      },
    );
  }
}

// 指定莊家對話框
class _SetDealerDialog extends StatefulWidget {
  final Game game;

  const _SetDealerDialog({required this.game});

  @override
  State<_SetDealerDialog> createState() => _SetDealerDialogState();
}

class _SetDealerDialogState extends State<_SetDealerDialog> {
  late int _selectedDealer;
  bool _resetConsecutiveWins = true;
  bool _recalculateWind = false;

  @override
  void initState() {
    super.initState();
    _selectedDealer = widget.game.dealerSeat;
  }

  @override
  Widget build(BuildContext context) {
    String windLabel(int playerIndex) {
      final windPos = widget.game.seatWindIndex(
        playerIndex,
        nextDealerSeat: _selectedDealer,
        recalculateWind: _recalculateWind,
      );
      return AppConstants.windNames[windPos];
    }

    return AlertDialog(
      title: const Text('指定莊家'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('選擇新莊家：', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(4, (index) {
                final player = widget.game.players[index];
                final isSelected = _selectedDealer == index;
                return ChoiceChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PlayerGameAvatar(player: player, size: 22),
                      const SizedBox(width: 4),
                      Text(player.name),
                      Text(
                        ' (${windLabel(index)})',
                        style: const TextStyle(color: Colors.grey),
                      ),
                    ],
                  ),
                  selected: isSelected,
                  onSelected: (selected) {
                    setState(() {
                      _selectedDealer = index;
                    });
                  },
                );
              }),
            ),

            if (_recalculateWind) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.amber.shade700),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      color: Colors.amber.shade700,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '所選玩家將成為東家，風圈重置為東風',
                        style: TextStyle(
                          color: Colors.amber.shade700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 20),
            const Divider(),
            const SizedBox(height: 12),

            SwitchListTile(
              title: const Text('重置連莊數'),
              subtitle: const Text('連莊數歸零'),
              value: _resetConsecutiveWins,
              contentPadding: EdgeInsets.zero,
              onChanged: (value) {
                setState(() => _resetConsecutiveWins = value);
              },
            ),

            SwitchListTile(
              title: const Text('重新計算圈風'),
              subtitle: const Text('風圈重置為東風'),
              value: _recalculateWind,
              contentPadding: EdgeInsets.zero,
              onChanged: (value) {
                setState(() => _recalculateWind = value);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        ElevatedButton(
          onPressed: () async {
            final provider = context.read<GameProvider>();
            await provider.setDealer(
              dealerSeat: _selectedDealer,
              resetConsecutiveWins: _resetConsecutiveWins,
              recalculateWind: _recalculateWind,
            );
            if (context.mounted) {
              Navigator.pop(context);
            }
          },
          child: const Text('確認'),
        ),
      ],
    );
  }
}
