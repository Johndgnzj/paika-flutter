import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../models/admin_stats.dart';
import '../models/game.dart';
import '../models/player_profile.dart';
import '../models/feature_access.dart';

/// 以 Firebase Auth custom claim `admin == true` 驗證管理員並提供唯讀查詢。
class AdminService with ChangeNotifier {
  AdminService({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : _providedAuth = auth,
      _providedFirestore = firestore;

  final FirebaseAuth? _providedAuth;
  final FirebaseFirestore? _providedFirestore;
  FirebaseAuth get _auth => _providedAuth ?? FirebaseAuth.instance;
  FirebaseFirestore get _firestore =>
      _providedFirestore ?? FirebaseFirestore.instance;
  StreamSubscription<User?>? _authSubscription;
  int _claimGeneration = 0;
  bool _disposed = false;

  bool _isChecking = true;
  bool _isAdmin = false;

  bool get isChecking => _isChecking;
  bool get isAdmin => _isAdmin;

  void initialize() {
    if (_providedAuth == null && Firebase.apps.isEmpty) {
      _isChecking = false;
      return;
    }
    _authSubscription?.cancel();
    _authSubscription = _auth.idTokenChanges().listen((user) {
      unawaited(_updateClaim(user));
    });
  }

  /// 重新讀取 ID token claim。敏感查詢前可使用 [forceRefresh] 取得最新 claim。
  Future<bool> refreshAdminStatus({bool forceRefresh = false}) async {
    return _updateClaim(_auth.currentUser, forceRefresh: forceRefresh);
  }

  static bool hasAdminClaim(Map<String, dynamic>? claims) =>
      claims?['admin'] == true;

  /// 依文件 ID 穩定分頁，避免一次將全部使用者讀入記憶體。
  Future<AdminUserPage> loadUsersPage({
    DocumentSnapshot<Map<String, dynamic>>? after,
    int limit = 50,
  }) async {
    if (limit <= 0) throw ArgumentError.value(limit, 'limit', '必須大於 0');
    await _requireAdmin();
    final uid = _auth.currentUser?.uid;
    Query<Map<String, dynamic>> query = _firestore
        .collection('users')
        .orderBy(FieldPath.documentId)
        .limit(limit);
    if (after != null) query = query.startAfterDocument(after);
    final snapshot = await query.get();
    _ensureStillAuthorized(uid);
    return AdminUserPage(
      users: snapshot.docs
          .map((doc) => AdminUserRecord.fromMap(doc.id, doc.data()))
          .toList(growable: false),
      cursor: snapshot.docs.lastOrNull,
      hasMore: snapshot.docs.length == limit,
    );
  }

  Future<AdminUserStats> loadUserStats(AdminUserRecord user) async {
    await _requireAdmin();
    final uid = _auth.currentUser?.uid;
    final userDoc = _firestore.collection('users').doc(user.uid);
    final (snapshot, profileSnapshot) = await (
      userDoc.collection('games').get(),
      userDoc.collection('playerProfiles').get(),
    ).wait;
    final games = <Game>[];
    var invalidGameCount = 0;
    for (final doc in snapshot.docs) {
      try {
        games.add(Game.fromJson(doc.data()));
      } on Object catch (error) {
        invalidGameCount++;
        if (kDebugMode) {
          debugPrint('[AdminService] 略過無法解析的牌局 ${doc.id}: $error');
        }
      }
    }
    final profiles = <PlayerProfile>[];
    for (final doc in profileSnapshot.docs) {
      try {
        profiles.add(PlayerProfile.fromJson(doc.data()));
      } on Object catch (error) {
        if (kDebugMode) {
          debugPrint('[AdminService] 略過無法解析的玩家檔案 ${doc.id}: $error');
        }
      }
    }
    _ensureStillAuthorized(uid);
    return AdminUserStats.aggregate(
      user,
      games,
      invalidGameCount: invalidGameCount,
      profiles: profiles,
    );
  }

  Future<Map<String, dynamic>> loadAccessConfig() async {
    await _requireAdmin();
    final uid = _auth.currentUser?.uid;
    final snapshot = await _firestore
        .doc('config/accessControl')
        .get(const GetOptions(source: Source.server));
    _ensureStillAuthorized(uid);
    return snapshot.data() ??
        {'schemaVersion': 1, 'mode': 'legacy', 'revision': 0};
  }

  Future<Map<String, dynamic>> loadUserAccess(String userId) async {
    await _requireAdmin();
    final uid = _auth.currentUser?.uid;
    final snapshot = await _firestore
        .doc('users/$userId/entitlements/pro')
        .get(const GetOptions(source: Source.server));
    _ensureStillAuthorized(uid);
    return snapshot.data() ?? {};
  }

  Future<void> saveAccessConfig({
    required String mode,
    required Map<ManagedFeature, bool> features,
    required String reason,
    required int expectedRevision,
  }) async {
    if (!['legacy', 'enforced'].contains(mode)) throw ArgumentError('無效的授權模式');
    await _saveAccessDocument(
      'config/accessControl',
      {
        'schemaVersion': 1,
        'mode': mode,
        'features': {
          for (final entry in features.entries) entry.key.name: entry.value,
        },
      },
      reason,
      expectedRevision: expectedRevision,
    );
  }

  Future<void> saveUserAccess({
    required String userId,
    required Map<ManagedFeature, bool> features,
    required String reason,
    required int expectedRevision,
  }) async {
    if (userId.isEmpty || userId.contains('/')) throw ArgumentError('無效的使用者');
    await _saveAccessDocument(
      'users/$userId/entitlements/pro',
      {
        'schemaVersion': 1,
        'overrideSource': 'manual',
        'features': {
          for (final entry in features.entries) entry.key.name: entry.value,
        },
      },
      reason,
      expectedRevision: expectedRevision,
    );
  }

  Future<void> _saveAccessDocument(
    String path,
    Map<String, dynamic> changes,
    String reason, {
    required int expectedRevision,
  }) async {
    if (reason.trim().isEmpty || reason.trim().length > 200) {
      throw ArgumentError('請填寫 1–200 字的修改原因');
    }
    if (!await refreshAdminStatus(forceRefresh: true)) {
      throw StateError('管理員權限已失效');
    }
    await _requireAdmin();
    final uid = _auth.currentUser!.uid;
    final doc = _firestore.doc(path);
    final audit = _firestore.collection('accessAudit').doc();
    await _firestore.runTransaction((transaction) async {
      final current = await transaction.get(doc);
      _ensureStillAuthorized(uid);
      final before = current.data() ?? <String, dynamic>{};
      if ((before['revision'] ?? 0) != expectedRevision) {
        throw StateError('設定已被其他管理員修改，請重新載入再儲存。');
      }
      final next = <String, dynamic>{
        ...before,
        ...changes,
        'revision': expectedRevision + 1,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': uid,
        'auditId': audit.id,
      };
      transaction.set(doc, next);
      transaction.set(audit, {
        'actorUid': uid,
        'at': FieldValue.serverTimestamp(),
        'target': path,
        'reason': reason.trim(),
        'before': before,
        'after': next,
      });
    });
    _ensureStillAuthorized(uid);
  }

  Future<bool> _updateClaim(User? user, {bool forceRefresh = false}) async {
    final generation = ++_claimGeneration;
    _isChecking = true;
    _isAdmin = false;
    _notifyListenersIfActive();
    var nextValue = false;
    if (user != null) {
      try {
        final token = await user.getIdTokenResult(forceRefresh);
        nextValue = hasAdminClaim(token.claims);
      } on Object catch (error) {
        if (kDebugMode) {
          debugPrint('[AdminService] 無法讀取管理員 claim: $error');
        }
      }
    }
    if (_disposed || generation != _claimGeneration) return _isAdmin;
    _isAdmin = nextValue;
    _isChecking = false;
    _notifyListenersIfActive();
    return _isAdmin;
  }

  Future<void> _requireAdmin() async {
    if (_disposed || _isChecking || !_isAdmin) {
      throw StateError('此功能僅限管理員使用');
    }
  }

  void _ensureStillAuthorized(String? uid) {
    if (_disposed ||
        !_isAdmin ||
        uid == null ||
        _auth.currentUser?.uid != uid) {
      throw StateError('管理員權限已失效');
    }
  }

  void _notifyListenersIfActive() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _claimGeneration++;
    _authSubscription?.cancel();
    super.dispose();
  }
}

class AdminUserPage {
  const AdminUserPage({
    required this.users,
    required this.cursor,
    required this.hasMore,
  });

  final List<AdminUserRecord> users;
  final DocumentSnapshot<Map<String, dynamic>>? cursor;
  final bool hasMore;
}
