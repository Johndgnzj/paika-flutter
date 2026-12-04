import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../firebase_options.dart';

/// Firebase 初始化服務（靜默整合）
class FirebaseInitService {
  static bool _initialized = false;

  static const _useEmulator = bool.fromEnvironment('USE_EMULATOR');
  static const _emulatorHost = 'localhost';

  /// 是否已初始化
  static bool get isInitialized => _initialized;

  /// 初始化 Firebase（App 啟動時呼叫一次）
  static Future<void> initialize() async {
    if (_initialized) return;

    // 1. Firebase Core
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    // 2. 本機測試：以 --dart-define=USE_EMULATOR=true 啟動時改連 Firebase 模擬器
    if (_useEmulator) {
      final auth = FirebaseAuth.instance;
      await auth.useAuthEmulator(_emulatorHost, 9099);
      // Web 的 initializeApp 會先還原已保存的登入狀態；若有保存，之後連模擬器會被
      // FlutterFire 靜默忽略而改連正式環境。模擬器模式不保存登入狀態，重新整理後
      // 才能穩定連到模擬器（需重新登入）。
      if (kIsWeb) await auth.setPersistence(Persistence.NONE);
      FirebaseFirestore.instance.useFirestoreEmulator(_emulatorHost, 8080);
    }

    // 3. Firestore 離線快取設定（模擬器每次啟動資料都是空的，不保留快取）
    FirebaseFirestore.instance.settings = Settings(
      persistenceEnabled: !_useEmulator,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );

    _initialized = true;

    if (kDebugMode) {
      print('[Firebase] Initialized (auth managed by AuthService)');
    }
  }
}
