import 'package:flutter/material.dart';
import 'services/auth_service.dart';
import 'services/paso_nodo_service.dart';
import 'services/tts_service.dart';
import 'screens/login_screen.dart';
import 'screens/home_chofer_screen.dart';
import 'screens/home_admin_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AuthService.init();
  PasoNodoService.initialize();
  await TtsService.init();
  runApp(const ValidadorApp());
}

class ValidadorApp extends StatelessWidget {
  const ValidadorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BipWay Validador',
      debugShowCheckedModeBanner: false,
      navigatorKey: AuthService.navigatorKey,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1565C0),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
        ),
        cardTheme: CardThemeData(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      home: AuthService.isLoggedIn
          ? (AuthService.esAdmin
              ? const HomeAdminScreen()
              : AuthService.esChofer
                  ? const HomeChoferScreen()
                  : const LoginScreen())
          : const LoginScreen(),
    );
  }
}
