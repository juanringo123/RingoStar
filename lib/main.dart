import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'screens/splash_screen.dart';
import 'services/cache_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Inisialisasi native engine MediaKit (libmpv) sebelum menjalankan aplikasi.
  MediaKit.ensureInitialized();

  // Kunci orientasi layar ke Landscape untuk pengalaman Android TV / Google TV.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  runApp(const RingoStarApp());
}

class RingoStarApp extends StatefulWidget {
  const RingoStarApp({super.key});

  @override
  State<RingoStarApp> createState() => _RingoStarAppState();
}

class _RingoStarAppState extends State<RingoStarApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Pembersihan cache otomatis berkala saat aplikasi pertama kali dibuka.
    CacheService.autoClearCache(isAppLaunch: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      CacheService.autoClearCache(isAppLaunch: false);
    } else if (state == AppLifecycleState.detached) {
      CacheService.autoClearCache(isAppLaunch: false, forceOnExit: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: <ShortcutActivator, Intent>{
        ...WidgetsApp.defaultShortcuts,
        const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.gameButtonA):
            const ActivateIntent(),
      },
      child: MaterialApp(
        title: 'Ringo Star',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        home: const SplashScreen(),
      ),
    );
  }
}
