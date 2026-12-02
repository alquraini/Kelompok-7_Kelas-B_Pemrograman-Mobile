import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'core/theme/app_theme.dart';
import 'providers/app_routes.dart';
import 'providers/auth_provider.dart';
import 'providers/split_bill_provider.dart';
import 'screens/splash_screen.dart';
import 'screens/home_screen.dart';
import 'screens/auth_screen.dart';
import 'screens/create_bill_screen.dart';
import 'screens/bill_detail_screen.dart';
import 'screens/split_result_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/history_screen.dart';
import 'services/preferences_service.dart';

const FirebaseOptions _webFirebaseOptions = FirebaseOptions(
  apiKey: 'AIzaSyAjPIATK8au6nf42mCbSusctHwDQOBTwIM',
  authDomain: 'split-bill-app-cfd21.firebaseapp.com',
  projectId: 'split-bill-app-cfd21',
  storageBucket: 'split-bill-app-cfd21.firebasestorage.app',
  messagingSenderId: '788665107919',
  appId: '1:788665107919:web:5ec82dc4286f89631d7eba',
  measurementId: 'G-6JXLQQWRZL',
);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (kIsWeb) {
      await Firebase.initializeApp(options: _webFirebaseOptions);
    } else {
      await Firebase.initializeApp();
    }
  } catch (e) {
    debugPrint('Firebase initialization skipped/failed: $e');
  }
  runApp(const SplitBillApp());
}

class SplitBillApp extends StatelessWidget {
  final AppInitialPreferences? initialPreferences;
  const SplitBillApp({super.key, this.initialPreferences});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => SplitBillProvider()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Split Bill App',
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: ThemeMode.light,
        initialRoute: AppRoutes.splash,
        routes: {
          AppRoutes.splash: (context) => const SplashScreen(),
          AppRoutes.login: (context) => const AuthScreen(),
          AppRoutes.home: (context) => const HomeScreen(),
          AppRoutes.createBill: (context) => const CreateBillScreen(),
          AppRoutes.billDetail: (context) => const BillDetailScreen(),
          AppRoutes.splitResult: (context) => const SplitResultScreen(),
          AppRoutes.profile: (context) => const ProfileScreen(),
          AppRoutes.history: (context) => const HistoryScreen(),
        },
      ),
    );
  }
}