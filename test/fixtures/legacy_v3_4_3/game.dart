import 'player.dart';
import 'round.dart';
import 'settings.dart';
import 'game_event.dart';
import 'jiang.dart';

/// 遊戲狀態
enum GameStatus {
  setup,      // 設定中
  playing,    // 進行中
  finished,   // 已結束
}

/// 牌局
class Game {
  final String id;
  final String? accountId;      // 所屬帳號 ID
  final String? name;           // 牌局名稱（可選）
  final DateTime createdAt;
  final GameSettings settings;
  final List<Player> players; // 4位玩家（index = 固定座位）
  final List<Round> rounds;
  final GameStatus status;

  // ★ 遊戲進度狀態（用計數器追蹤）
  final int dealerSeat;         // 當前莊家座位 (0-3)
  final int dealerPassCount;    // 莊家輪轉計數器（核心！）
  final int consecutiveWins;    // 連莊數
  final int initialDealerSeat;  // 初始莊家座位（用於 undo 重播）

  // ★ 事件日誌（記錄 setDealer / swapPlayers 等操作）
  final List<GameEvent> events;

  // ★ 將記錄（每一將的資訊）
  final List<Jiang> jiangs;

  Game({
    required this.id,
    this.accountId,
    this.name,
    required this.createdAt,
    required this.settings,
    required this.players,
    this.rounds = const [],
    this.status = GameStatus.setup,
    this.dealerSeat = 0,
    this.dealerPassCount = 0,
    this.consecutiveWins = 0,
    this.initialDealerSeat = 0,
    this.events = const [],
    this.jiangs = const [],
  });

  // ★ 衍生計算
  /// 當前進行中的將
  Jiang? get currentJiang => jiangs.isNotEmpty ? jiangs.last : null;

  /// 第幾將（從 currentJiang 取得，沒有則推論）
  int get jiangNumber => currentJiang?.jiangNumber ?? ((dealerPassCount ~/ 16) + 1);

  /// 風圈 (0=東 1=南 2=西 3=北)
  int get windCircle {
    // 使用相對於當前將的進度
    final startCount = currentJiang?.startDealerPassCount ?? 0;
    final relativeCount = dealerPassCount - startCount;
    return (relativeCount ~/ 4) % 4;
  }

  /// 風圈內的第幾局 (0=東局 1=南局 2=西局 3=北局)
  int get juInCircle {
    // 使用相對於當前將的進度
    final startCount = currentJiang?.startDealerPassCount ?? 0;
    final relativeCount = dealerPassCount - startCount;
    return relativeCount % 4;
  }

  /// 獲取當前分數
  Map<String, int> get currentScores {
    final scores = <String, int>{};
    for (var player in players) {
      scores[player.id] = 0;
    }
    for (var round in rounds) {
      round.scoreChanges.forEach((playerId, change) {
        scores[playerId] = (scores[playerId] ?? 0) + change;
      });
    }
    return scores;
  }

  /// 獲取莊家
  Player get dealer => players[dealerSeat];

  /// 指定座位的風位索引（0=東 1=南 2=西 3=北）。牌桌、換位、指定莊家等畫面共用此規則。
  /// 指定 [nextDealerSeat] 時，預覽確認換莊後的風位。
  int seatWindIndex(
    int seat, {
    int? nextDealerSeat,
    bool recalculateWind = false,
  }) {
    final nextDealer = nextDealerSeat ?? dealerSeat;
    final startSeat = recalculateWind
        ? nextDealer
        : currentJiang?.startDealerSeat ?? (nextDealer - juInCircle + 4) % 4;
    return (seat - startSeat + 4) % 4;
  }

  /// 第 [roundIndex] 局開始時的座位排列：從目前座位反向還原之後發生的換位。
  List<Player> playersAtRound(int roundIndex) {
    final seated = List<Player>.from(players);
    final laterSwaps = events
        .where((e) =>
            e.type == GameEventType.swapPlayers &&
            e.afterRoundIndex >= roundIndex)
        .toList();
    for (final event in laterSwaps.reversed) {
      final seat1 = event.data['seat1'] as int;
      final seat2 = event.data['seat2'] as int;
      final temp = seated[seat1];
      seated[seat1] = seated[seat2];
      seated[seat2] = temp;
    }
    return seated;
  }

  /// 該局莊家的 playerId（新資料直接讀快照；舊資料依當時座位反推）
  String? dealerIdOfRound(Round round) {
    if (round.dealerId != null) return round.dealerId;
    if (round.dealerSeat < 0 || round.dealerSeat >= players.length) return null;
    final index = rounds.indexWhere((r) => r.id == round.id);
    final seated = index >= 0 ? playersAtRound(index) : players;
    return seated[round.dealerSeat].id;
  }

  /// 該局莊家（找不到時回 null）
  Player? dealerOfRound(Round round) {
    final id = dealerIdOfRound(round);
    for (final p in players) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// 獲取當前風位顯示（圈+局）
  /// 例如：東風東局、東風南局、南風西局
  String get currentWindDisplay {
    const windNames = ['東', '南', '西', '北'];
    return '${windNames[windCircle]}風${windNames[juInCircle]}局';
  }

  /// 短版風位顯示
  String get currentWindDisplayShort {
    const windNames = ['東', '南', '西', '北'];
    return '${windNames[windCircle]}${windNames[juInCircle]}';
  }

  /// 從 JSON 反序列化（支援舊格式向後相容）
  factory Game.fromJson(Map<String, dynamic> json) {
    // 向後相容：偵測舊格式
    int dealerSeat;
    int dealerPassCount;
    int initialDealerSeat;
    List<GameEvent> events;

    if (json.containsKey('dealerPassCount')) {
      // 新格式
      dealerSeat = json['dealerSeat'] as int;
      dealerPassCount = json['dealerPassCount'] as int;
      initialDealerSeat = json['initialDealerSeat'] as int? ?? 0;
      events = (json['events'] as List?)
          ?.map((e) => GameEvent.fromJson(e as Map<String, dynamic>))
          .toList() ?? [];
    } else {
      // 舊格式轉換
      final oldDealerIndex = json['dealerIndex'] as int? ?? 0;
      final oldWindIndex = json['currentWind'] as int? ?? 0;
      dealerSeat = oldDealerIndex;
      dealerPassCount = oldWindIndex * 4 + oldDealerIndex;
      initialDealerSeat = 0;
      events = [];
    }

    return Game(
      id: json['id'] as String,
      accountId: json['accountId'] as String?,
      name: json['name'] as String?,
      createdAt: DateTime.parse(json['createdAt'] as String),
      settings: GameSettings.fromJson(json['settings'] as Map<String, dynamic>),
      players: (json['players'] as List)
          .map((p) => Player.fromJson(p as Map<String, dynamic>))
          .toList(),
      rounds: (json['rounds'] as List)
          .map((r) => Round.fromJson(r as Map<String, dynamic>))
          .toList(),
      status: GameStatus.values[json['status'] as int],
      dealerSeat: dealerSeat,
      dealerPassCount: dealerPassCount,
      consecutiveWins: json['consecutiveWins'] as int? ?? 0,
      initialDealerSeat: initialDealerSeat,
      events: events,
      jiangs: (json['jiangs'] as List?)
          ?.map((j) => Jiang.fromJson(j as Map<String, dynamic>))
          .toList() ?? [],
    );
  }

  /// 序列化為 JSON
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'accountId': accountId,
      'name': name,
      'createdAt': createdAt.toIso8601String(),
      'settings': settings.toJson(),
      'players': players.map((p) => p.toJson()).toList(),
      'rounds': rounds.map((r) => r.toJson()).toList(),
      'status': status.index,
      'dealerSeat': dealerSeat,
      'dealerPassCount': dealerPassCount,
      'consecutiveWins': consecutiveWins,
      'initialDealerSeat': initialDealerSeat,
      'events': events.map((e) => e.toJson()).toList(),
      'jiangs': jiangs.map((j) => j.toJson()).toList(),
    };
  }

  /// 複製並修改
  Game copyWith({
    String? id,
    String? accountId,
    String? name,
    DateTime? createdAt,
    GameSettings? settings,
    List<Player>? players,
    List<Round>? rounds,
    GameStatus? status,
    int? dealerSeat,
    int? dealerPassCount,
    int? consecutiveWins,
    int? initialDealerSeat,
    List<GameEvent>? events,
    List<Jiang>? jiangs,
  }) {
    return Game(
      id: id ?? this.id,
      accountId: accountId ?? this.accountId,
      name: name ?? this.name,
      createdAt: createdAt ?? this.createdAt,
      settings: settings ?? this.settings,
      players: players ?? this.players,
      rounds: rounds ?? this.rounds,
      status: status ?? this.status,
      dealerSeat: dealerSeat ?? this.dealerSeat,
      dealerPassCount: dealerPassCount ?? this.dealerPassCount,
      consecutiveWins: consecutiveWins ?? this.consecutiveWins,
      initialDealerSeat: initialDealerSeat ?? this.initialDealerSeat,
      events: events ?? this.events,
      jiangs: jiangs ?? this.jiangs,
    );
  }

  /// 添加新局並更新狀態
  Game addRound(Round round) {
    final newRounds = [...rounds, round];

    // 判斷是否連莊
    bool shouldContinueDealer = false;
    if (round.winnerId == dealer.id) {
      // 放槍/自摸：單一贏家是莊家
      shouldContinueDealer = true;
    } else if (round.winnerIds.contains(dealer.id)) {
      // 一炮多響：贏家之中有莊家
      shouldContinueDealer = true;
    } else if (round.type == RoundType.draw) {
      shouldContinueDealer = true;
    } else if (round.type == RoundType.falseWin &&
        (round.scoreChanges[dealer.id] ?? 0) > 0) {
      // 詐胡者不是莊家時，莊家收賠付並連莊。
      shouldContinueDealer = true;
    }

    if (shouldContinueDealer) {
      // 連莊：dealerSeat 和 dealerPassCount 不變
      return copyWith(
        rounds: newRounds,
        consecutiveWins: consecutiveWins + 1,
      );
    } else {
      // 換莊：座位 +1，計數器 +1
      final newSeat = (dealerSeat + 1) % 4;
      final newPassCount = dealerPassCount + 1;

      return copyWith(
        rounds: newRounds,
        dealerSeat: newSeat,
        dealerPassCount: newPassCount,
        consecutiveWins: 0,
      );
    }
  }

  /// 還原上一局
  Game undoLastRound() {
    if (rounds.isEmpty) return this;

    final lastRound = rounds.last;
    final newRounds = rounds.sublist(0, rounds.length - 1);

    // Round 已保存該局開始前的莊家狀態，直接還原快照。
    // 玩家座位與 events 不重播：swapPlayers 已經反映在目前 players 中，
    // 重播事件會把同一次換位再套用一次，導致「還原上局」改變座位。
    final restoredJiangs = jiangs
        .where((j) => j.startDealerPassCount <= lastRound.dealerPassCount)
        .toList();
    // 快照的 dealerSeat 是該局當下的座位；若之後又換位，莊家已移到別的座位，
    // 需依序套用這些換位，才能讓莊家仍是同一位玩家。
    var restoredDealerSeat = lastRound.dealerSeat;
    for (final event in events) {
      if (event.type != GameEventType.swapPlayers ||
          event.afterRoundIndex < newRounds.length) {
        continue;
      }
      final seat1 = event.data['seat1'] as int;
      final seat2 = event.data['seat2'] as int;
      if (restoredDealerSeat == seat1) {
        restoredDealerSeat = seat2;
      } else if (restoredDealerSeat == seat2) {
        restoredDealerSeat = seat1;
      }
    }
    // 被還原那局之後的事件，現在變成「發生在新的最後一局之後」。
    // 必須改寫 afterRoundIndex，否則之後重記一局再還原時，
    // 這些已經反映在座位上的換位會被當成新事件再套用一次。
    final lastIndex = newRounds.length - 1;
    final rebasedEvents = events
        .map((e) => e.afterRoundIndex > lastIndex
            ? e.copyWith(afterRoundIndex: lastIndex)
            : e)
        .toList();
    return copyWith(
      rounds: newRounds,
      dealerSeat: restoredDealerSeat,
      dealerPassCount: lastRound.dealerPassCount,
      consecutiveWins: lastRound.consecutiveWins,
      jiangs: restoredJiangs,
      events: rebasedEvents,
    );
  }

}
