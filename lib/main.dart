import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'providers/game_provider.dart';
import 'services/admin_service.dart';
import 'services/auth_service.dart';
import 'services/firebase_init_service.dart';
import 'services/pro_service.dart';
import 'screens/admin_stats_screen.dart';
import 'screens/home_screen.dart';
import 'screens/auth_screen.dart';
import 'utils/theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await FirebaseInitService.initialize();
  } catch (error) {
    // A network/configuration failure must not prevent local score keeping.
    debugPrint('帳號服務啟動失敗，本機免費記牌仍可使用。');
  }
  runApp(const MahjongScorerApp());
}

class MahjongScorerApp extends StatelessWidget {
  const MahjongScorerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthService()..initialize()),
        ChangeNotifierProvider(create: (_) => AdminService()..initialize()),
        ChangeNotifierProvider(create: (_) => ProService()..initialize()),
        ChangeNotifierProxyProvider2<AuthService, ProService, GameProvider>(
          create: (_) => GameProvider(),
          update: (_, authService, proService, gameProvider) {
            return gameProvider!
              ..onAuthChanged(authService)
              ..updateFeatureAccess(proService.accessFor(authService.uid));
          },
        ),
      ],
      child: Consumer2<AuthService, GameProvider>(
        builder: (context, authService, gameProvider, _) {
          return MaterialApp(
            title: '牌咖 Paika',
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: gameProvider.themeMode,
            // 繁體中文在地化（日期選擇器等 Material/Cupertino 內建元件）
            locale: const Locale('zh', 'TW'),
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [
              Locale('zh', 'TW'),
              Locale('zh', 'HK'),
              Locale('en'),
            ],
            routes: {
              AdminStatsScreen.routeName: (_) => const AdminStatsScreen(),
            },
            home: !authService.isReady
                ? const Scaffold(
                    body: Center(child: CircularProgressIndicator()),
                  )
                : authService.isLoggedIn || authService.isGuest
                ? const HomeScreen()
                : const AuthScreen(),
            debugShowCheckedModeBanner: false,
          );
        },
      ),
    );
  }
}
