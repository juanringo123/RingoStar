import 'package:flutter/material.dart';
import '../models/xtream_models.dart';
import '../services/storage_service.dart';
import '../services/xtream_service.dart';
import '../theme/app_theme.dart';
import 'dashboard_screen.dart';
import 'login_screen.dart';

/// Layar pembuka yang memeriksa kredensial tersimpan di SharedPreferences
/// untuk melakukan auto-login ke server Xtream Codes.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  String _statusText = 'Memeriksa sesi login...';

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final savedCreds = await StorageService.loadCredentials();
    if (!mounted) return;

    if (savedCreds == null) {
      _goToLogin();
      return;
    }

    setState(() {
      _statusText = 'Menghubungkan ke ${savedCreds.normalizedUrl}...';
    });

    final service = XtreamService(savedCreds);
    try {
      final auth = await service.authenticate();
      if (!mounted) {
        service.dispose();
        return;
      }
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => DashboardScreen(
            service: service,
            authResponse: auth,
          ),
        ),
      );
    } on XtreamException catch (e) {
      service.dispose();
      if (!mounted) return;
      _goToLogin(initialCredentials: savedCreds, initialError: e.message);
    } catch (e) {
      service.dispose();
      if (!mounted) return;
      _goToLogin(
        initialCredentials: savedCreds,
        initialError: 'Gagal melakukan auto-login: $e',
      );
    }
  }

  void _goToLogin({
    XtreamCredentials? initialCredentials,
    String? initialError,
  }) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => LoginScreen(
          initialCredentials: initialCredentials,
          initialError: initialError,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: AppTheme.accentBlue,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.star_rounded,
                color: Colors.white,
                size: 52,
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Ringo Star',
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Android TV Xtream Codes Player',
              style: TextStyle(
                fontSize: 14,
                color: AppTheme.accentBlueBright,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 28),
            const SizedBox(
              width: 34,
              height: 34,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: AppTheme.accentGoldBright,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              _statusText,
              style: const TextStyle(
                fontSize: 14,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
