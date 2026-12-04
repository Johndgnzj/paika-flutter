import 'hand_pattern.dart';

/// 遊戲設定
class GameSettings {
  final int baseScore;      // 底分
  final int maxTai;         // 每台分數（舊名保留相容性）
  final bool selfDrawAddTai; // 自摸是否加1台
  final bool falseWinPayAll; // 詐胡是否賠三家（false=賠一家）
  final int falseWinTai;    // 詐胡賠付台數
  final bool supportMultiWin; // 是否支援一炮多響
  final bool dealerTai;     // 自動計算莊家台數（莊家+1台）
  final bool consecutiveTai; // 自動計算連莊台數（每連莊+2台）
  final List<HandPattern> customPatterns; // 使用者自訂牌型

  const GameSettings({
    this.baseScore = 50,
    this.maxTai = 20,  // 實際上是每台分數
    this.selfDrawAddTai = false,
    this.falseWinPayAll = true,
    this.falseWinTai = 8,
    this.supportMultiWin = true,
    this.dealerTai = true,
    this.consecutiveTai = true,
    this.customPatterns = const [],
  });
  
  /// 每台分數（與maxTai相同，為了語意清楚）
  int get perTai => maxTai;

  /// 預設底台組合
  static const List<Map<String, int>> defaultCombinations = [
    {'base': 50, 'max': 20},
    {'base': 100, 'max': 20},
    {'base': 100, 'max': 50},
    {'base': 300, 'max': 50},
    {'base': 500, 'max': 100},
  ];

  /// 從 JSON 反序列化
  factory GameSettings.fromJson(Map<String, dynamic> json) {
    return GameSettings(
      baseScore: json['baseScore'] as int? ?? 50,
      maxTai: json['maxTai'] as int? ?? 20,
      selfDrawAddTai: json['selfDrawAddTai'] as bool? ?? false,
      falseWinPayAll: json['falseWinPayAll'] as bool? ?? true,
      falseWinTai: json['falseWinTai'] as int? ?? 8,
      supportMultiWin: json['supportMultiWin'] as bool? ?? true,
      dealerTai: json['dealerTai'] as bool? ?? true,
      consecutiveTai: json['consecutiveTai'] as bool? ?? true,
      customPatterns: (json['customPatterns'] as List<dynamic>?)
          ?.map((e) => HandPattern.fromJson(e as Map<String, dynamic>))
          .toList() ?? [],
    );
  }

  /// 序列化為 JSON
  Map<String, dynamic> toJson() {
    return {
      'baseScore': baseScore,
      'maxTai': maxTai,
      'selfDrawAddTai': selfDrawAddTai,
      'falseWinPayAll': falseWinPayAll,
      'falseWinTai': falseWinTai,
      'supportMultiWin': supportMultiWin,
      'dealerTai': dealerTai,
      'consecutiveTai': consecutiveTai,
      'customPatterns': customPatterns.map((p) => p.toJson()).toList(),
    };
  }

  /// 複製並修改
  GameSettings copyWith({
    int? baseScore,
    int? maxTai,
    bool? selfDrawAddTai,
    bool? falseWinPayAll,
    int? falseWinTai,
    bool? supportMultiWin,
    bool? dealerTai,
    bool? consecutiveTai,
    List<HandPattern>? customPatterns,
  }) {
    return GameSettings(
      baseScore: baseScore ?? this.baseScore,
      maxTai: maxTai ?? this.maxTai,
      selfDrawAddTai: selfDrawAddTai ?? this.selfDrawAddTai,
      falseWinPayAll: falseWinPayAll ?? this.falseWinPayAll,
      falseWinTai: falseWinTai ?? this.falseWinTai,
      supportMultiWin: supportMultiWin ?? this.supportMultiWin,
      dealerTai: dealerTai ?? this.dealerTai,
      consecutiveTai: consecutiveTai ?? this.consecutiveTai,
      customPatterns: customPatterns ?? this.customPatterns,
    );
  }

  /// 把「帳號層級規則」（詐胡、一炮多響、自訂牌型）套到這份牌局設定上。
  /// 底分、每台分數與自摸／莊家／連莊加台是開局時為該牌局選定的，維持不變。
  GameSettings withAccountRulesFrom(GameSettings account) {
    return copyWith(
      falseWinPayAll: account.falseWinPayAll,
      falseWinTai: account.falseWinTai,
      supportMultiWin: account.supportMultiWin,
      customPatterns: account.customPatterns,
    );
  }

  /// 計算分數
  /// [tai] 台數
  /// [isSelfDraw] 是否自摸
  /// [isDealer] 是否莊家參與（莊家胡或被胡）
  /// [consecutiveWins] 連莊數
  /// 回傳單一玩家應付或應得的分數
  int calculateScore(
    int tai, {
    bool isSelfDraw = false,
    bool isDealer = false,
    int consecutiveWins = 0,
  }) {
    int effectiveTai = tai;
    
    // 自摸加台
    if (isSelfDraw && selfDrawAddTai) {
      effectiveTai += 1;
    }
    
    // 莊家加台（莊家胡或被胡時）
    if (isDealer && dealerTai) {
      effectiveTai += 1;
    }
    
    // 連莊加台（連莊數 × 2）
    if (consecutiveTai && consecutiveWins > 0) {
      effectiveTai += consecutiveWins * 2;
    }
    
    // 計算：底 + (台數 × 每台分數)
    return baseScore + (effectiveTai * perTai);
  }
}
