import 'dart:async';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'mpv_config.dart';
import 'storage_service.dart';

/// Singleton pengelola SATU instance global `Player` dan `VideoController` (`media_kit`)
/// untuk seluruh aplikasi (Live Preview, Fullscreen Live, dan VOD/Series Player).
///
/// Menjamin tidak ada audio/video saluran lama yang bertumpuk melalui:
/// 1. Antrean serial (`_serialQueue`) sehingga `stop()` dan `open()` tidak pernah berjalan paralel.
/// 2. Cancellation Token (`_requestToken`) + Debounce 300ms saat zapping cepat.
/// 3. Pemutusan stream lama (`await player.stop()`) sebelum `player.open(Media(newUrl))`.
/// 4. Sinkronisasi A/V konsisten (`audioOutput` + `audioDelayMs`).
class MediaPlayerManager {
  MediaPlayerManager._();

  static final MediaPlayerManager instance = MediaPlayerManager._();

  Player? _player;
  VideoController? _controller;
  String _decoderMode = 'hw_plus';
  String _audioOutput = 'audiotrack';
  int _audioDelayMs = 0;
  String? _currentUrl;

  int _requestToken = 0;
  Timer? _debounceTimer;
  Completer<void>? _pendingDebounceCompleter;
  Future<void> _serialQueue = Future<void>.value();

  Player? get player => _player;
  VideoController? get controller => _controller;
  String get decoderMode => _decoderMode;
  String get audioOutput => _audioOutput;
  int get audioDelayMs => _audioDelayMs;
  String? get currentUrl => _currentUrl;
  bool get isReady => _player != null && _controller != null;

  /// Memastikan singleton `Player` & `VideoController` sudah terinisialisasi sekali saja.
  Future<void> ensureInitialized({
    String? decoderMode,
    String? audioOutput,
    int? audioDelayMs,
  }) async {
    final targetDecoder = decoderMode ?? await StorageService.loadDecoderMode();
    final targetAo = audioOutput ?? await StorageService.loadAudioOutput();
    final targetDelay = audioDelayMs ?? await StorageService.loadAudioDelayMs();

    if (_player != null && _controller != null) {
      _decoderMode = targetDecoder;
      _audioOutput = targetAo;
      _audioDelayMs = targetDelay;
      return;
    }

    await _runSerial(() async {
      if (_player != null && _controller != null) return;
      _decoderMode = targetDecoder;
      _audioOutput = targetAo;
      _audioDelayMs = targetDelay;
      await _createPlayerInternal(targetDecoder, targetAo, targetDelay);
    });
  }

  Future<void> _createPlayerInternal(
    String decoderMode,
    String audioOutput,
    int audioDelayMs,
  ) async {
    final p = Player(
      configuration: const PlayerConfiguration(
        bufferSize: 32 * 1024 * 1024,
        title: 'Ringo Star Player',
      ),
    );
    final c = VideoController(
      p,
      configuration: buildTvVideoControllerConfig(decoderMode),
    );
    await configureIptvPlayer(
      p,
      audioOutput: audioOutput,
      audioDelayMs: audioDelayMs,
    );
    _player = p;
    _controller = c;
  }

  Future<void> _recreatePlayer({
    required String decoderMode,
    required String audioOutput,
    required int audioDelayMs,
  }) async {
    final token = ++_requestToken;
    _debounceTimer?.cancel();
    if (_pendingDebounceCompleter != null &&
        !_pendingDebounceCompleter!.isCompleted) {
      _pendingDebounceCompleter!.complete();
    }
    _pendingDebounceCompleter = null;
    _currentUrl = null;

    await _runSerial(() async {
      if (token != _requestToken) return;
      _decoderMode = decoderMode;
      _audioOutput = audioOutput;
      _audioDelayMs = audioDelayMs;

      final oldPlayer = _player;
      _player = null;
      _controller = null;
      if (oldPlayer != null) {
        try {
          await oldPlayer.stop();
        } catch (_) {}
        await oldPlayer.dispose();
      }
      if (token != _requestToken) return;
      await _createPlayerInternal(decoderMode, audioOutput, audioDelayMs);
    });
  }

  /// Mengganti mode decoder (`hw_plus`, `hw`, `sw`) dengan aman pada singleton player.
  Future<void> switchDecoderMode(String mode) async {
    await StorageService.saveDecoderMode(mode);
    await _recreatePlayer(
      decoderMode: mode,
      audioOutput: _audioOutput,
      audioDelayMs: _audioDelayMs,
    );
  }

  /// Mengganti driver output audio (`audiotrack` / `opensles`) dengan aman.
  Future<void> switchAudioOutput(String ao) async {
    await StorageService.saveAudioOutput(ao);
    await _recreatePlayer(
      decoderMode: _decoderMode,
      audioOutput: ao,
      audioDelayMs: _audioDelayMs,
    );
  }

  /// Menyetel offset sinkronisasi audio (ms) secara real-time tanpa reload stream.
  Future<void> setAudioDelayMs(int delayMs) async {
    final clamped = delayMs.clamp(-2000, 2000);
    _audioDelayMs = clamped;
    await StorageService.saveAudioDelayMs(clamped);
    final p = _player;
    if (p != null) {
      await applyAudioDelayMs(p, clamped);
    }
  }

  Future<void> _runSerial(Future<void> Function() task) {
    final next = _serialQueue.then((_) => task(), onError: (_) => task());
    _serialQueue = next.catchError((_) {});
    return next;
  }

  /// Memutar URL stream dengan urutan wajib `await stop() -> open()`,
  /// dilengkapi cancellation token dan debounce opsional untuk zapping cepat.
  Future<void> playUrl(
    String url, {
    Duration debounce = Duration.zero,
    bool forceReopen = false,
    Map<String, String>? httpHeaders,
  }) async {
    await ensureInitialized();

    final existing = _player;
    if (!forceReopen &&
        _currentUrl == url &&
        existing != null &&
        existing.state.playing) {
      return;
    }

    final token = ++_requestToken;
    _debounceTimer?.cancel();
    if (_pendingDebounceCompleter != null &&
        !_pendingDebounceCompleter!.isCompleted) {
      _pendingDebounceCompleter!.complete();
    }
    _pendingDebounceCompleter = null;

    final headers = httpHeaders ??
        const <String, String>{
          'User-Agent': 'RingoStarIPTV/1.0 (AndroidTV)',
        };

    // Putuskan stream saluran lama seketika agar suaranya tidak terus berjalan
    // saat pengguna sedang melakukan zapping / menunggu debounce.
    if (_currentUrl != url || forceReopen) {
      _currentUrl = null;
      _runSerial(() async {
        final p = _player;
        if (p != null) {
          try {
            await p.stop();
          } catch (_) {}
        }
      });
    }

    if (debounce > Duration.zero) {
      final completer = Completer<void>();
      _pendingDebounceCompleter = completer;
      _debounceTimer = Timer(debounce, () async {
        if (_pendingDebounceCompleter == completer) {
          _pendingDebounceCompleter = null;
        }
        try {
          await _enqueueStopAndOpen(token, url, headers);
          if (!completer.isCompleted) completer.complete();
        } catch (e, st) {
          if (!completer.isCompleted) completer.completeError(e, st);
        }
      });
      return completer.future;
    }

    return _enqueueStopAndOpen(token, url, headers);
  }

  Future<void> _enqueueStopAndOpen(
    int token,
    String url,
    Map<String, String> headers,
  ) {
    return _runSerial(() async {
      if (token != _requestToken) return;
      final p = _player;
      if (p == null) return;

      try {
        await p.stop();
      } catch (_) {}

      if (token != _requestToken) return;

      _currentUrl = url;
      await p.open(
        Media(url, httpHeaders: headers),
        play: true,
      );
      await applyAudioDelayMs(p, _audioDelayMs);

      // Jika saat proses open() ternyata pengguna sudah pindah ke saluran lain,
      // hentikan stream usang ini seketika agar tidak bertumpuk di latar belakang.
      if (token != _requestToken) {
        try {
          await p.stop();
        } catch (_) {}
        _currentUrl = null;
      }
    });
  }

  /// Menghentikan stream dan membatalkan antrean debounce yang tertunda.
  Future<void> stop() async {
    ++_requestToken;
    _debounceTimer?.cancel();
    if (_pendingDebounceCompleter != null &&
        !_pendingDebounceCompleter!.isCompleted) {
      _pendingDebounceCompleter!.complete();
    }
    _pendingDebounceCompleter = null;
    _currentUrl = null;
    await _runSerial(() async {
      final p = _player;
      if (p != null) {
        try {
          await p.stop();
        } catch (_) {}
      }
    });
  }

  Future<void> pause() async {
    final p = _player;
    if (p != null) {
      await p.pause();
    }
  }

  Future<void> play() async {
    final p = _player;
    if (p != null) {
      await p.play();
    }
  }

  Future<void> playOrPause() async {
    final p = _player;
    if (p != null) {
      await p.playOrPause();
    }
  }
}
