import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import '../models/feature_access.dart';

/// Only a server-written entitlement may unlock Pro. No local purchase switch.
class ProService extends ChangeNotifier {
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _entitlementSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _configSubscription;
  Map<String, dynamic>? _config;
  Map<String, dynamic>? _entitlement;
  bool _configKnown = false;
  FeatureAccess _access = const FeatureAccess.loading();
  String? _uid;
  int _generation = 0;
  bool _disposed = false;
  bool _hasPro = false;
  bool _isLoading = false;
  String? _error;

  bool get hasPro => _hasPro;
  bool hasProFor(String? uid) => uid != null && uid == _uid && _hasPro;
  FeatureAccess accessFor(String? uid) =>
      uid != null && uid == _uid ? _access : const FeatureAccess.loading();
  bool get isLoading => _isLoading;
  String? get error => _error;

  static bool isActiveEntitlement(Map<String, dynamic>? data) =>
      data?['active'] == true && data?['revoked'] != true;

  void initialize() {
    if (Firebase.apps.isEmpty) return;
    _authSubscription = FirebaseAuth.instance.idTokenChanges().listen(
      _watchUser,
    );
  }

  Future<void> _watchUser(User? user) async {
    final generation = ++_generation;
    await _entitlementSubscription?.cancel();
    await _configSubscription?.cancel();
    if (_disposed || generation != _generation) return;
    _uid = user?.uid;
    _hasPro = false;
    _access = const FeatureAccess.loading();
    _configKnown = false;
    _config = null;
    _entitlement = null;
    _error = null;
    _isLoading = user != null;
    notifyListeners();
    if (user == null) return;
    _configSubscription = FirebaseFirestore.instance
        .collection('config')
        .doc('accessControl')
        .snapshots(includeMetadataChanges: true)
        .listen(
          (snapshot) {
            if (_disposed || generation != _generation) return;
            // Offline cache absence does not prove there is no enforced policy.
            if (!snapshot.exists &&
                snapshot.metadata.isFromCache &&
                !_configKnown) {
              return;
            }
            _config = snapshot.data();
            _configKnown = true;
            _updateAccess();
          },
          onError: (Object error) {
            if (_disposed || generation != _generation) return;
            _error = '目前無法更新功能授權，已保留最後確認的設定。';
            notifyListeners();
          },
        );
    _entitlementSubscription = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('entitlements')
        .doc('pro')
        .snapshots()
        .listen(
          (snapshot) {
            if (_disposed || generation != _generation) return;
            _hasPro = isActiveEntitlement(snapshot.data());
            _entitlement = snapshot.data();
            _updateAccess();
            _isLoading = false;
            _error = null;
            notifyListeners();
          },
          onError: (Object error) {
            if (_disposed || generation != _generation) return;
            _isLoading = false;
            _error = '目前無法確認 Pro 權益，請稍後再試。';
            notifyListeners();
          },
        );
  }

  void _updateAccess() {
    if (_configKnown) {
      _access = FeatureAccess.fromDocuments(
        config: _config,
        entitlement: _entitlement,
      );
    }
    notifyListeners();
  }

  /// Refreshes existing server entitlement; this is not StoreKit/Play restore.
  Future<void> refresh() async {
    final uid = _uid;
    final generation = _generation;
    if (uid == null) return;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('entitlements')
          .doc('pro')
          .get(const GetOptions(source: Source.server));
      if (_disposed || generation != _generation) return;
      _hasPro = isActiveEntitlement(snapshot.data());
      _entitlement = snapshot.data();
      final configSnapshot = await FirebaseFirestore.instance
          .collection('config')
          .doc('accessControl')
          .get(const GetOptions(source: Source.server));
      if (_disposed || generation != _generation) return;
      _config = configSnapshot.data();
      _configKnown = true;
      _updateAccess();
      _error = null;
    } catch (_) {
      if (_disposed || generation != _generation) return;
      _error = '目前無法確認 Pro 權益，請稍後再試。';
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _authSubscription?.cancel();
    _entitlementSubscription?.cancel();
    _configSubscription?.cancel();
    super.dispose();
  }
}
