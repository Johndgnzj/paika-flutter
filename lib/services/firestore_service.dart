import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import '../models/account_settings.dart';
import '../models/game.dart';
import '../models/player.dart';
import '../models/player_profile.dart';
import '../models/settings.dart';

/// Firestore 雲端服務
class FirestoreService {
  static String? get signedInUid => _uid;
  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static String? get _uid =>
      Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser?.uid;

  static DocumentReference? get _userDoc {
    final uid = _uid;
    if (uid == null) return null;
    return _db.collection('users').doc(uid);
  }

  // --- User Profile ---

  /// 建立/更新用戶 profile
  static Future<void> saveUserProfile(String displayName, String email) async {
    final doc = _userDoc;
    if (doc == null) return;

    await doc.set({
      'displayName': displayName,
      'email': email,
      'updatedAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // --- Games ---

  /// 儲存牌局
  static Future<void> saveGame(Game game) async {
    final doc = _userDoc;
    if (doc == null) return;

    await doc.collection('games').doc(game.id).set(game.toJson());
  }

  /// 載入單一牌局（監測模式用）
  static Future<Game?> loadGame(String gameId) async {
    final doc = _userDoc;
    if (doc == null) return null;

    final snapshot = await doc.collection('games').doc(gameId).get();
    if (!snapshot.exists) return null;
    return Game.fromJson(snapshot.data()!);
  }

  /// 載入所有牌局
  static Future<List<Game>> loadGames() async {
    final doc = _userDoc;
    if (doc == null) return [];

    final snapshot = await doc.collection('games').get();
    return snapshot.docs.map((d) => Game.fromJson(d.data())).toList();
  }

  /// 刪除牌局
  static Future<void> deleteGame(String gameId) async {
    final doc = _userDoc;
    if (doc == null) return;

    await doc.collection('games').doc(gameId).delete();
  }

  // --- Settings ---

  /// 儲存設定
  static Future<void> saveSettings(GameSettings settings) async {
    final doc = _userDoc;
    if (doc == null) return;

    await doc.collection('settings').doc('default').set(settings.toJson());
  }

  /// 載入設定
  static Future<GameSettings?> loadSettings() async {
    final doc = _userDoc;
    if (doc == null) return null;

    final snapshot = await doc.collection('settings').doc('default').get();
    if (!snapshot.exists) return null;
    return GameSettings.fromJson(snapshot.data()!);
  }

  // --- Account Settings ---

  /// 儲存帳號設定
  static Future<void> saveAccountSettings(AccountSettings settings) async {
    final doc = _userDoc;
    if (doc == null) return;

    await doc.collection('settings').doc('account').set(settings.toJson());
  }

  /// 載入帳號設定
  static Future<AccountSettings?> loadAccountSettings() async {
    final doc = _userDoc;
    if (doc == null) return null;

    final snapshot = await doc.collection('settings').doc('account').get();
    if (!snapshot.exists) return null;
    return AccountSettings.fromJson(snapshot.data()!);
  }

  /// 即時監聯帳號設定變化
  static Stream<AccountSettings?> accountSettingsStream() {
    final doc = _userDoc;
    if (doc == null) return const Stream.empty();
    return doc.collection('settings').doc('account').snapshots().map((
      snapshot,
    ) {
      if (!snapshot.exists) return null;
      return AccountSettings.fromJson(snapshot.data()!);
    });
  }

  // --- Account Avatar ---

  /// 帳號頭像快取（uid -> base64 data；含「查無」結果以 null 表示）
  /// 避免 PlayerAvatar 在牌局中隨計分頻繁 rebuild 時重複讀取 Firestore 造成閃爍
  static final Map<String, String?> _accountAvatarCache = {};
  static final Map<String, Stream<String?>> _accountAvatarStreams = {};

  /// 同步取得已快取的帳號頭像；尚未快取時回傳 null（呼叫端可改走非同步載入）
  static String? cachedAccountAvatarByUid(String uid) =>
      _accountAvatarCache[uid];

  /// 儲存帳號頭像 base64 data
  static Future<void> saveAccountAvatar(String data) async {
    final doc = _userDoc;
    if (doc == null) return;

    await doc.collection('accountAvatar').doc('default').set({
      'data': data,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    // 寫入成功後只更新自己的快取，避免清空其他好友的最新資料。
    final uid = _uid;
    if (uid != null) _accountAvatarCache[uid] = data;
  }

  /// 載入帳號頭像 base64 data
  static Future<String?> loadAccountAvatar() async {
    final doc = _userDoc;
    if (doc == null) return null;

    final snapshot = await doc.collection('accountAvatar').doc('default').get();
    if (!snapshot.exists) return null;
    return snapshot.data()?['data'] as String?;
  }

  /// 即時監聽帳號頭像變化
  static Stream<String?> accountAvatarStream() {
    final doc = _userDoc;
    if (doc == null) return const Stream.empty();
    return doc.collection('accountAvatar').doc('default').snapshots().map((
      snapshot,
    ) {
      if (!snapshot.exists) return null;
      return snapshot.data()?['data'] as String?;
    });
  }

  /// 載入其他帳號的頭像 base64 data（用於顯示 accountAvatar 類型的頭像）
  static Future<String?> loadAccountAvatarByUid(String uid) async {
    if (_accountAvatarCache.containsKey(uid)) {
      return _accountAvatarCache[uid];
    }
    final snapshot = await _db
        .collection('users')
        .doc(uid)
        .collection('accountAvatar')
        .doc('default')
        .get();
    String? data;
    if (snapshot.exists) {
      data = snapshot.data()?['data'] as String?;
    }
    _accountAvatarCache[uid] = data;
    return data;
  }

  /// 即時監聽其他帳號的頭像，讓好友換圖後所有裝置同步更新
  static Stream<String?> accountAvatarStreamByUid(String uid) {
    return _accountAvatarStreams.putIfAbsent(uid, () {
      return _db
          .collection('users')
          .doc(uid)
          .collection('accountAvatar')
          .doc('default')
          .snapshots()
          .map((snapshot) {
            final raw = snapshot.exists ? (snapshot.data()?['data']) : null;
            final data = raw is String && raw.isNotEmpty ? raw : null;
            _accountAvatarCache[uid] = data;
            return data;
          })
          .asBroadcastStream();
    });
  }

  // --- Player Profiles ---

  /// 儲存玩家檔案
  static Future<void> savePlayerProfile(PlayerProfile profile) async {
    final doc = _userDoc;
    if (doc == null) return;

    await doc
        .collection('playerProfiles')
        .doc(profile.id)
        .set(profile.toJson());
  }

  /// 載入所有玩家檔案
  static Future<List<PlayerProfile>> loadPlayerProfiles() async {
    final doc = _userDoc;
    if (doc == null) return [];

    final snapshot = await doc.collection('playerProfiles').get();
    return snapshot.docs.map((d) => PlayerProfile.fromJson(d.data())).toList();
  }

  /// 刪除玩家檔案
  static Future<void> deletePlayerProfile(String id) async {
    final doc = _userDoc;
    if (doc == null) return;

    await doc.collection('playerProfiles').doc(id).delete();
  }

  // --- Saved Players ---

  /// 儲存快速選擇列表
  static Future<void> saveSavedPlayers(List<Player> players) async {
    final doc = _userDoc;
    if (doc == null) return;

    await doc.collection('savedPlayers').doc('default').set({
      'players': players.map((p) => p.toJson()).toList(),
    });
  }

  /// 載入快速選擇列表
  static Future<List<Player>> loadSavedPlayers() async {
    final doc = _userDoc;
    if (doc == null) return [];

    final snapshot = await doc.collection('savedPlayers').doc('default').get();
    if (!snapshot.exists) return [];
    final data = snapshot.data()!;
    final list = data['players'] as List? ?? [];
    return list.map((p) => Player.fromJson(p as Map<String, dynamic>)).toList();
  }

  // --- Current Game ---

  /// 儲存目前進行中的牌局 ID（null 表示無進行中牌局）
  static Future<void> saveCurrentGameId(String? gameId) async {
    final doc = _userDoc;
    if (doc == null) return;
    await doc.set({'currentGameId': gameId}, SetOptions(merge: true));
  }

  /// 讀取目前進行中的牌局 ID
  static Future<String?> loadCurrentGameId() async {
    final doc = _userDoc;
    if (doc == null) return null;
    final snapshot = await doc.get();
    if (!snapshot.exists) return null;
    final data = snapshot.data() as Map<String, dynamic>?;
    return data?['currentGameId'] as String?;
  }

  /// 讀取特定帳號的牌局（用於跨帳號監控）
  static Future<Game?> loadGameWithUid(String uid, String gameId) async {
    final snapshot = await _db
        .collection('users')
        .doc(uid)
        .collection('games')
        .doc(gameId)
        .get();
    if (!snapshot.exists) return null;
    return Game.fromJson(snapshot.data()!);
  }

  /// 即時監聽特定帳號的牌局變化（用於跨帳號監控）
  static Stream<Game?> gameStreamWithUid(String uid, String gameId) {
    return _db
        .collection('users')
        .doc(uid)
        .collection('games')
        .doc(gameId)
        .snapshots()
        .map((snapshot) {
          if (!snapshot.exists) return null;
          return Game.fromJson(snapshot.data()!);
        });
  }

  // --- Real-time Streams ---

  /// 即時監聽 currentGameId 變化（跨裝置同步進行中牌局）
  static Stream<String?> currentGameIdStream() {
    final doc = _userDoc;
    if (doc == null) return const Stream.empty();
    return doc.snapshots().map((snapshot) {
      if (!snapshot.exists) return null;
      final data = snapshot.data() as Map<String, dynamic>?;
      return data?['currentGameId'] as String?;
    });
  }

  /// 即時監聽特定牌局內容變化
  static Stream<Game?> gameStream(String gameId) {
    final doc = _userDoc;
    if (doc == null) return const Stream.empty();
    return doc.collection('games').doc(gameId).snapshots().map((snapshot) {
      if (!snapshot.exists) return null;
      return Game.fromJson(snapshot.data()!);
    });
  }

  /// 即時監聽牌局變化
  static Stream<List<Game>> gamesStream() {
    final doc = _userDoc;
    if (doc == null) return const Stream.empty();
    return doc
        .collection('games')
        .snapshots()
        .map(
          (snapshot) =>
              snapshot.docs.map((d) => Game.fromJson(d.data())).toList(),
        );
  }

  /// 即時監聽玩家檔案變化
  static Stream<List<PlayerProfile>> playerProfilesStream() {
    final doc = _userDoc;
    if (doc == null) return const Stream.empty();
    return doc
        .collection('playerProfiles')
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((d) => PlayerProfile.fromJson(d.data()))
              .toList(),
        );
  }

  /// 即時監聽快速選擇列表變化
  static Stream<List<Player>> savedPlayersStream() {
    final doc = _userDoc;
    if (doc == null) return const Stream.empty();
    return doc.collection('savedPlayers').doc('default').snapshots().map((
      snapshot,
    ) {
      if (!snapshot.exists) return <Player>[];
      final data = snapshot.data()!;
      final list = data['players'] as List? ?? [];
      return list
          .map((p) => Player.fromJson(p as Map<String, dynamic>))
          .toList();
    });
  }

  /// 即時監聽設定變化
  static Stream<GameSettings?> settingsStream() {
    final doc = _userDoc;
    if (doc == null) return const Stream.empty();
    return doc.collection('settings').doc('default').snapshots().map((
      snapshot,
    ) {
      if (!snapshot.exists) return null;
      return GameSettings.fromJson(snapshot.data()!);
    });
  }

  // --- Linked Sources (跨帳號場次查詢) ---

  /// 儲存連結來源（兌換連結碼後呼叫，記錄我可以查詢哪個帳號的場次）
  static Future<void> saveLinkedSource({
    required String ownerUid,
    required String profileId,
  }) async {
    final uid = _uid;
    if (uid == null) return;
    await _db
        .collection('users')
        .doc(uid)
        .collection('linkedSources')
        .doc(ownerUid)
        .set({'ownerUid': ownerUid, 'profileId': profileId});
  }

  /// 移除連結來源（解除連結時呼叫）
  static Future<void> removeLinkedSource(String ownerUid) async {
    final uid = _uid;
    if (uid == null) return;
    await _db
        .collection('users')
        .doc(uid)
        .collection('linkedSources')
        .doc(ownerUid)
        .delete();
  }

  /// 載入所有連結來源
  static Future<List<LinkedSource>> loadLinkedSources() async {
    final uid = _uid;
    if (uid == null) return [];
    final snapshot = await _db
        .collection('users')
        .doc(uid)
        .collection('linkedSources')
        .get();
    return snapshot.docs.map((d) {
      final data = d.data();
      return LinkedSource(
        ownerUid: data['ownerUid'] as String,
        profileId: data['profileId'] as String,
      );
    }).toList();
  }

  /// 從其他帳號載入我參與的場次（跨帳號查詢）
  static Future<List<Game>> loadLinkedGames(
    String ownerUid,
    String myProfileId,
  ) async {
    final snapshot = await _db
        .collection('users')
        .doc(ownerUid)
        .collection('games')
        .get();
    return snapshot.docs
        .map((d) => Game.fromJson(d.data()))
        .where((g) => g.players.any((p) => p.userId == myProfileId))
        .toList();
  }

  /// 更新玩家檔案的 linkedAccountId（連結操作，用 merge 方式只更新該欄位）
  static Future<void> updateProfileLinkedAccountId({
    required String ownerUid,
    required String profileId,
    required String linkedAccountId,
  }) async {
    await _db
        .collection('users')
        .doc(ownerUid)
        .collection('playerProfiles')
        .doc(profileId)
        .update({'linkedAccountId': linkedAccountId});
  }

  // --- Link Codes ---

  /// 儲存連結碼到全域 linkCodes collection（任何登入用戶皆可讀取）
  static Future<void> saveLinkCode({
    required String code,
    required String playerProfileId,
    required String fromAccountId,
    required DateTime expiresAt,
  }) async {
    await _db.collection('linkCodes').doc(code).set({
      'code': code,
      'playerProfileId': playerProfileId,
      'fromAccountId': fromAccountId,
      'createdAt': DateTime.now().toIso8601String(),
      'expiresAt': expiresAt.toIso8601String(),
    });
  }

  /// 讀取連結碼
  static Future<Map<String, dynamic>?> loadLinkCode(String code) async {
    final snapshot = await _db.collection('linkCodes').doc(code).get();
    if (!snapshot.exists) return null;
    return snapshot.data();
  }

  /// 刪除連結碼（兌換後或清理用）
  static Future<void> deleteLinkCode(String code) async {
    await _db.collection('linkCodes').doc(code).delete();
  }

  // --- Sync ---

  /// 從雲端同步所有資料到本地（回傳各類資料供呼叫端寫入 SharedPreferences）
  static Future<SyncResult?> syncFromCloud() async {
    final doc = _userDoc;
    if (doc == null) return null;

    try {
      final results = await Future.wait([
        loadGames(),
        loadSettings(),
        loadPlayerProfiles(),
        loadSavedPlayers(),
        loadAccountSettings(),
      ]);

      return SyncResult(
        games: results[0] as List<Game>,
        settings: results[1] as GameSettings?,
        playerProfiles: results[2] as List<PlayerProfile>,
        savedPlayers: results[3] as List<Player>,
        accountSettings: results[4] as AccountSettings?,
      );
    } catch (e) {
      if (kDebugMode) {
        print('[Firestore] syncFromCloud failed: $e');
      }
      return null;
    }
  }
}

/// 同步結果容器
class SyncResult {
  final List<Game> games;
  final GameSettings? settings;
  final List<PlayerProfile> playerProfiles;
  final List<Player> savedPlayers;
  final AccountSettings? accountSettings;

  SyncResult({
    required this.games,
    required this.settings,
    required this.playerProfiles,
    required this.savedPlayers,
    this.accountSettings,
  });
}

/// 連結來源（我連結到的另一個帳號及對應的玩家 profile）
class LinkedSource {
  final String ownerUid;
  final String profileId;

  const LinkedSource({required this.ownerUid, required this.profileId});
}
