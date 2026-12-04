import '../models/game.dart';
import '../models/round.dart';
import '../models/settings.dart';

/// 分數計算服務
class CalculationService {
  /// 計算胡牌（放槍）的分數變化
  static Map<String, int> calculateWin({
    required Game game,
    required String winnerId,
    required String loserId,
    required int tai,
    required int flowers,
    DiceRuleMode diceMode = DiceRuleMode.none,
    int diceFactor = 1,
  }) {
    final settings = game.settings;
    final totalTai = tai + flowers;

    // 檢查是否涉及莊家（莊家胡或莊家被胡）
    final dealer = game.dealer;
    final isDealerInvolved = (winnerId == dealer.id || loserId == dealer.id);

    final score = applyDiceRule(
      settings.calculateScore(
        totalTai,
        isDealer: isDealerInvolved,
        consecutiveWins: isDealerInvolved ? game.consecutiveWins : 0,
      ),
      settings,
      diceMode,
      diceFactor,
    );

    final changes = <String, int>{};
    for (var player in game.players) {
      if (player.id == winnerId) {
        changes[player.id] = score;
      } else if (player.id == loserId) {
        changes[player.id] = -score;
      } else {
        changes[player.id] = 0;
      }
    }
    
    return changes;
  }

  /// 計算自摸的分數變化
  static Map<String, int> calculateSelfDraw({
    required Game game,
    required String winnerId,
    required int tai,
    required int flowers,
    DiceRuleMode diceMode = DiceRuleMode.none,
    int diceFactor = 1,
  }) {
    final settings = game.settings;
    final totalTai = tai + flowers;

    final dealer = game.dealer;
    final isWinnerDealer = (winnerId == dealer.id);

    final changes = <String, int>{};

    if (isWinnerDealer) {
      // 莊家自摸：三家各付相同金額（含莊家倍＋連莊）
      final score = applyDiceRule(
        settings.calculateScore(
          totalTai,
          isSelfDraw: true,
          isDealer: true,
          consecutiveWins: game.consecutiveWins,
        ),
        settings,
        diceMode,
        diceFactor,
      );
      for (var player in game.players) {
        if (player.id == winnerId) {
          changes[player.id] = score * 3;
        } else {
          changes[player.id] = -score;
        }
      }
    } else {
      // 非莊家自摸：莊家付「莊家倍＋連莊」，閒家付基本分
      final dealerScore = applyDiceRule(
        settings.calculateScore(
          totalTai,
          isSelfDraw: true,
          isDealer: true,
          consecutiveWins: game.consecutiveWins,
        ),
        settings,
        diceMode,
        diceFactor,
      );
      final nonDealerScore = applyDiceRule(
        settings.calculateScore(
          totalTai,
          isSelfDraw: true,
          isDealer: false,
          consecutiveWins: 0,
        ),
        settings,
        diceMode,
        diceFactor,
      );

      int winnerTotal = 0;
      for (var player in game.players) {
        if (player.id == winnerId) continue;
        if (player.id == dealer.id) {
          changes[player.id] = -dealerScore;
          winnerTotal += dealerScore;
        } else {
          changes[player.id] = -nonDealerScore;
          winnerTotal += nonDealerScore;
        }
      }
      changes[winnerId] = winnerTotal;
    }
    
    return changes;
  }

  /// 計算詐胡的分數變化
  static Map<String, int> calculateFalseWin({
    required Game game,
    required String falserId,
  }) {
    final settings = game.settings;
    final penalty = settings.calculateScore(settings.falseWinTai);
    
    final changes = <String, int>{};
    
    // 「只賠莊家」時若詐胡者本身就是莊家，沒有莊家可收，改為賠三家，維持零和。
    final payAll = settings.falseWinPayAll || falserId == game.dealer.id;
    if (payAll) {
      // 賠三家
      for (var player in game.players) {
        if (player.id == falserId) {
          changes[player.id] = -penalty * 3;
        } else {
          changes[player.id] = penalty;
        }
      }
    } else {
      // 只賠莊家
      final dealer = game.dealer;
      for (var player in game.players) {
        if (player.id == falserId) {
          changes[player.id] = -penalty;
        } else if (player.id == dealer.id) {
          changes[player.id] = penalty;
        } else {
          changes[player.id] = 0;
        }
      }
    }
    
    return changes;
  }

  /// 計算一炮多響的分數變化
  static Map<String, int> calculateMultiWin({
    required Game game,
    required List<String> winnerIds,
    required String loserId,
    required Map<String, int> taiMap,  // {winnerId: tai}
    required Map<String, int> flowerMap, // {winnerId: flowers}
  }) {
    final settings = game.settings;
    final changes = <String, int>{};
    final dealer = game.dealer;
    
    // 初始化所有玩家分數為 0
    for (var player in game.players) {
      changes[player.id] = 0;
    }
    
    // 計算每個贏家應得的分數
    int totalLoss = 0;
    for (var winnerId in winnerIds) {
      final tai = taiMap[winnerId] ?? 0;
      final flowers = flowerMap[winnerId] ?? 0;
      
      // 檢查是否涉及莊家（贏家是莊家或放槍者是莊家）
      final isDealerInvolved = (winnerId == dealer.id || loserId == dealer.id);
      
      final score = settings.calculateScore(
        tai + flowers,
        isDealer: isDealerInvolved,
        consecutiveWins: isDealerInvolved ? game.consecutiveWins : 0,
      );
      
      changes[winnerId] = (changes[winnerId] ?? 0) + score;
      totalLoss += score;
    }
    
    // 放槍者全賠
    changes[loserId] = -totalLoss;
    
    return changes;
  }

  /// 計算流局（簡化版：不處理聽牌）
  static Map<String, int> calculateDraw({
    required Game game,
  }) {
    // 簡化版：流局不計分
    final changes = <String, int>{};
    for (var player in game.players) {
      changes[player.id] = 0;
    }
    return changes;
  }

  /// 套用骰規（倍數規則）到單一筆分數
  ///
  /// [score] 為 `底 + 有效台數 × 每台分數` 的結果。
  /// - [DiceRuleMode.total]：整體加倍 → score × factor
  /// - [DiceRuleMode.tai]：台數加倍 → 底 + (台部分 × factor)
  /// 只影響金額，不影響台數；factor <= 1 或 none 時原值回傳。
  static int applyDiceRule(
    int score,
    GameSettings settings,
    DiceRuleMode mode,
    int factor,
  ) {
    if (mode == DiceRuleMode.none || factor <= 1) return score;
    switch (mode) {
      case DiceRuleMode.total:
        return score * factor;
      case DiceRuleMode.tai:
        final taiPortion = score - settings.baseScore;
        return settings.baseScore + taiPortion * factor;
      case DiceRuleMode.none:
        return score;
    }
  }

  /// 格式化分數顯示（加上 + / - 符號）
  static String formatScore(int score) {
    if (score > 0) {
      return '+$score';
    } else if (score < 0) {
      return '$score';
    } else {
      return '0';
    }
  }

  /// 計算預覽（不儲存，用於顯示）
  static String getScorePreview({
    required GameSettings settings,
    required int tai,
    required int flowers,
    required bool isSelfDraw,
    required bool isDealer,
    required int consecutiveWins,
  }) {
    final baseTai = tai + flowers;
    int effectiveTai = baseTai;
    
    // 計算有效台數
    if (isSelfDraw && settings.selfDrawAddTai) {
      effectiveTai += 1;
    }
    if (isDealer && settings.dealerTai) {
      effectiveTai += 1;
    }
    if (settings.consecutiveTai && consecutiveWins > 0) {
      effectiveTai += consecutiveWins * 2;
    }
    
    final score = settings.calculateScore(
      baseTai,
      isSelfDraw: isSelfDraw,
      isDealer: isDealer,
      consecutiveWins: consecutiveWins,
    );
    
    // 組合說明文字
    String taiBreakdown = '$baseTai 台';
    if (isSelfDraw && settings.selfDrawAddTai) {
      taiBreakdown += ' + 1台(自摸)';
    }
    if (isDealer && settings.dealerTai) {
      taiBreakdown += ' + 1台(莊家)';
    }
    if (settings.consecutiveTai && consecutiveWins > 0) {
      taiBreakdown += ' + ${consecutiveWins * 2} 台(連莊×$consecutiveWins)';
    }
    
    if (baseTai != effectiveTai) {
      taiBreakdown += ' = $effectiveTai 台';
    }
    
    if (isSelfDraw) {
      return '$taiBreakdown\n'
             '${settings.baseScore} + ($effectiveTai × ${settings.perTai}) = $score\n'
             '三家各付 $score，贏家共得 ${score * 3}';
    } else {
      return '$taiBreakdown\n'
             '${settings.baseScore} + ($effectiveTai × ${settings.perTai}) = $score';
    }
  }

  /// 計算某一局的有效台數（含自摸、莊家、連莊加台），與實際計分規則一致。
  /// 用於音效判斷、公告與統計顯示等需要完整台數的場景。
  ///
  /// - 莊家以「該局當時」的莊家判斷（換位後也正確）。
  /// - 莊家台與連莊台只在莊家參與（莊家胡或莊家放槍；自摸時莊家必定參與）時加。
  /// - 一炮多響依 [winnerId] 取該贏家自己的台數（未指定時取第一位贏家）。
  static int effectiveTaiFromRound(
    Game game,
    Round round, {
    String? winnerId,
  }) {
    final settings = game.settings;
    final dealerId = game.dealerIdOfRound(round);

    int tai = round.tai + round.flowers;
    bool dealerInvolved;
    switch (round.type) {
      case RoundType.win:
        dealerInvolved = dealerId != null &&
            (round.winnerId == dealerId || round.loserId == dealerId);
        break;
      case RoundType.multiWin:
        final wid = winnerId ??
            (round.winnerIds.isNotEmpty ? round.winnerIds.first : null);
        dealerInvolved = dealerId != null &&
            (wid == dealerId || round.loserId == dealerId);
        if (wid != null && round.winnerTaiMap.containsKey(wid)) {
          tai = round.winnerTaiMap[wid]!;
        } else if (wid != null) {
          // 舊資料沒有各贏家台數：由該贏家實得金額反推（底 + 有效台 × 每台）
          final amount = round.scoreChanges[wid];
          if (amount != null &&
              settings.perTai > 0 &&
              amount >= settings.baseScore &&
              (amount - settings.baseScore) % settings.perTai == 0) {
            return (amount - settings.baseScore) ~/ settings.perTai;
          }
        }
        break;
      case RoundType.selfDraw:
        // 自摸時莊家必定參與（莊家自摸或莊家付錢）
        dealerInvolved = true;
        break;
      case RoundType.falseWin:
      case RoundType.draw:
        dealerInvolved = false;
        break;
    }

    if (round.type == RoundType.selfDraw && settings.selfDrawAddTai) {
      tai += 1;
    }
    if (dealerInvolved && settings.dealerTai) {
      tai += 1;
    }
    if (dealerInvolved && settings.consecutiveTai && round.consecutiveWins > 0) {
      tai += round.consecutiveWins * 2;
    }
    return tai;
  }
}
