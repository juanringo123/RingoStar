import 'package:flutter/material.dart';
import '../models/xtream_models.dart';
import '../services/storage_service.dart';
import '../services/xtream_service.dart';
import '../theme/app_theme.dart';
import '../widgets/tv_focusable.dart';
import '../widgets/tv_text_field.dart';
import 'dashboard_screen.dart';

/// Halaman Login Xtream Codes API khusus layar TV Landscape dengan navigasi D-Pad penuh.
class LoginScreen extends StatefulWidget {
  final XtreamCredentials? initialCredentials;
  final String? initialError;

  const LoginScreen({
    super.key,
    this.initialCredentials,
    this.initialError,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final TextEditingController _serverController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;

  final FocusNode _serverFocus = FocusNode();
  final FocusNode _usernameFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();
  final FocusNode _loginButtonFocus = FocusNode();

  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _serverController = TextEditingController(
      text: widget.initialCredentials?.serverUrl ?? '',
    );
    _usernameController = TextEditingController(
      text: widget.initialCredentials?.username ?? '',
    );
    _passwordController = TextEditingController(
      text: widget.initialCredentials?.password ?? '',
    );
    _errorMessage = widget.initialError;
  }

  @override
  void dispose() {
    _serverController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _serverFocus.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    _loginButtonFocus.dispose();
    super.dispose();
  }

  Future<void> _submitLogin() async {
    if (_isLoading) return;

    final server = _serverController.text.trim();
    final username = _usernameController.text.trim();
    final password = _passwordController.text;

    if (server.isEmpty || username.isEmpty || password.isEmpty) {
      setState(() {
        _errorMessage = 'Server URL, Username, dan Password wajib diisi.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final creds = XtreamCredentials(
      serverUrl: server,
      username: username,
      password: password,
    );
    final service = XtreamService(creds);

    try {
      final auth = await service.authenticate();
      await StorageService.saveCredentials(creds);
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
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
    } catch (e) {
      service.dispose();
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Gagal login ke server: $e';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-0.5, -0.4),
            radius: 1.2,
            colors: [
              Color(0xFF17223B),
              AppTheme.background,
            ],
          ),
        ),
        child: SafeArea(
          child: Row(
            children: [
              // Panel Kiri: Branding & Panduan Remote TV
              Expanded(
                flex: 5,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 48,
                    vertical: 36,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [
                                  AppTheme.accentGold,
                                  AppTheme.accentGoldBright,
                                ],
                              ),
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: AppTheme.accentGold.withAlpha(80),
                                  blurRadius: 20,
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.star_rounded,
                              color: AppTheme.background,
                              size: 40,
                            ),
                          ),
                          const SizedBox(width: 18),
                          const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Ringo Star',
                                style: TextStyle(
                                  fontSize: 34,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                              Text(
                                'Native Android TV IPTV Player',
                                style: TextStyle(
                                  fontSize: 15,
                                  color: AppTheme.accentCyan,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 36),
                      const Text(
                        'Masuk dengan Akun Xtream Codes',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Nikmati siaran Live TV, Movies (VOD), dan Series langsung di layar TV Anda dengan dukungan akselerasi hardware, audio AC3/EAC3, serta kontrol remote TV yang responsif.',
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 28),
                      _buildHintRow(
                        Icons.gamepad_rounded,
                        'Gunakan D-Pad Atas/Bawah untuk berpindah kolom.',
                      ),
                      const SizedBox(height: 10),
                      _buildHintRow(
                        Icons.keyboard_rounded,
                        'Tekan tombol OK/Select pada kolom untuk membuka keyboard TV.',
                      ),
                      const SizedBox(height: 10),
                      _buildHintRow(
                        Icons.bookmark_added_rounded,
                        'Kredensial disimpan otomatis agar tidak perlu login ulang.',
                      ),
                    ],
                  ),
                ),
              ),

              // Panel Kanan: Form Login Xtream Codes
              Expanded(
                flex: 6,
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 40,
                      vertical: 24,
                    ),
                    child: FocusTraversalGroup(
                      policy: OrderedTraversalPolicy(),
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 520),
                        padding: const EdgeInsets.all(28),
                        decoration: BoxDecoration(
                          color: AppTheme.surface.withAlpha(235),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: AppTheme.borderSubtle,
                            width: 1.4,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(120),
                              blurRadius: 32,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Xtream Codes API Login',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 20),
                            TvTextField(
                              controller: _serverController,
                              outerFocusNode: _serverFocus,
                              autofocus: true,
                              label: 'Server URL',
                              hint: 'http://contoh-server.com:8080',
                              icon: Icons.dns_rounded,
                              keyboardType: TextInputType.url,
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 14),
                            TvTextField(
                              controller: _usernameController,
                              outerFocusNode: _usernameFocus,
                              label: 'Username',
                              hint: 'Masukkan username Xtream',
                              icon: Icons.person_rounded,
                              keyboardType: TextInputType.text,
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 14),
                            TvTextField(
                              controller: _passwordController,
                              outerFocusNode: _passwordFocus,
                              label: 'Password',
                              hint: 'Masukkan password',
                              icon: Icons.lock_rounded,
                              obscureText: true,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _loginButtonFocus.requestFocus(),
                            ),
                            if (_errorMessage != null) ...[
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: AppTheme.danger.withAlpha(35),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: AppTheme.danger.withAlpha(180),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.error_outline_rounded,
                                      color: AppTheme.danger,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _errorMessage!,
                                        style: const TextStyle(
                                          color: Color(0xFFFCA5A5),
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 22),
                            TvFocusable(
                              focusNode: _loginButtonFocus,
                              focusScale: 1.03,
                              borderRadius: BorderRadius.circular(12),
                              onPressed: _submitLogin,
                              builder: (context, isFocused) {
                                return Container(
                                  height: 52,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: isFocused
                                          ? [
                                              AppTheme.accentGoldBright,
                                              AppTheme.accentGold,
                                            ]
                                          : [
                                              AppTheme.accentGold,
                                              const Color(0xFFD97706),
                                            ],
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: _isLoading
                                      ? const SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.8,
                                            color: AppTheme.background,
                                          ),
                                        )
                                      : const Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.login_rounded,
                                              color: AppTheme.background,
                                              size: 22,
                                            ),
                                            SizedBox(width: 10),
                                            Text(
                                              'Masuk ke Ringo Star',
                                              style: TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w800,
                                                color: AppTheme.background,
                                              ),
                                            ),
                                          ],
                                        ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHintRow(IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, size: 18, color: AppTheme.accentGoldBright),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 13,
              color: AppTheme.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
