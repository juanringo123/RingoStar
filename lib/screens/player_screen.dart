import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../models/xtream_models.dart';
import '../services/mpv_config.dart';
import '../services/player_manager.dart';
import '../services/storage_service.dart';
import '../services/xtream_service.dart';
import '../theme/app_theme.dart';
import '../widgets/audio_sync_dialog.dart';
import '../widgets/tv_focusable.dart';

enum PlayerMediaType { live, vod, series }

class _AspectPreset {
  final String key;
  final String label;
  final BoxFit fit;
  final double? aspectRatio;

  const _AspectPreset(this.key, this.label, this.fit, this.aspectRatio);
}

/// Video Player Native berbasis `media_kit` (`libmpv`) dengan kontrol khusus Remote Android TV:
/// - OK/Select: Tampilkan/sembunyikan overlay kontrol
/// - Atas/Bawah (saat fullscreen): Channel Zapping cepat (Live TV) / pindah episode (Series)
/// - Kiri/Kanan (VOD/Series): Seek -10s / +10s
/// - Back: Keluar dari fullscreen
class PlayerScreen extends StatefulWidget {
  final XtreamService service;
  final PlayerMediaType mediaType;
  final String title;
  final String subtitle;
  final String streamUrl;
  final String artworkUrl;
  final List<LiveStream> liveChannels;
  final List<SeriesEpisode> seriesEpisodes;
  final int initialIndex;
  final VodStream? vodStream;
  final String initialLiveFormat;

  const PlayerScreen({
    super.key,
    required this.service,
    required this.mediaType,
    required this.title,
    required this.subtitle,
    required this.streamUrl,
    this.artworkUrl = '',
    this.liveChannels = const [],
    this.seriesEpisodes = const [],
    this.initialIndex = 0,
    this.vodStream,
    this.initialLiveFormat = 'ts',
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with WidgetsBindingObserver {
  static const List<_AspectPreset> _aspectPresets = [
    _AspectPreset('fit', 'Auto (Fit)', BoxFit.contain, null),
    _AspectPreset('16:9', '16:9', BoxFit.fill, 16 / 9),
    _AspectPreset('4:3', '4:3', BoxFit.fill, 4 / 3),
    _AspectPreset('fill', 'Zoom (Crop)', BoxFit.cover, null),
    _AspectPreset('stretch', 'Stretch', BoxFit.fill, null),
  ];

  Player? _player;
  VideoController? _videoController;

  final FocusNode _rootFocusNode = FocusNode();
  final FocusNode _playPauseFocusNode = FocusNode();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  late int _currentIndex;
  late String _currentTitle;
  late String _currentSubtitle;
  late String _currentArtwork;
  late String _currentUrl;
  late String _liveFormat;

  int _aspectIndex = 0;
  bool _showOverlay = false;
  bool _showZapBanner = false;
  bool _isBuffering = true;
  bool _isPlaying = true;
  bool _userPaused = false;
  int _reconnectAttempts = 0;
  String? _errorMessage;
  String _osdMessage = '';

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  List<EpgListing> _epgListings = [];
  bool _isFavorite = false;

  Timer? _overlayTimer;
  Timer? _zapTimer;
  Timer? _osdTimer;
  Timer? _reconnectTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WakelockPlus.enable();

    _currentIndex = widget.initialIndex;
    _currentTitle = widget.title;
    _currentSubtitle = widget.subtitle;
    _currentArtwork = widget.artworkUrl;
    _currentUrl = widget.streamUrl;
    _liveFormat = widget.initialLiveFormat;

    _initPreferencesAndPlay();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      if (widget.mediaType == PlayerMediaType.live) {
        MediaPlayerManager.instance.stop();
      } else {
        MediaPlayerManager.instance.pause();
      }
    }
  }

  Future<void> _initPreferencesAndPlay() async {
    final savedRatio = await StorageService.loadAspectRatio();
    final ratioIdx = _aspectPresets.indexWhere((e) => e.key == savedRatio);
    if (ratioIdx >= 0 && mounted) {
      setState(() => _aspectIndex = ratioIdx);
    }

    await MediaPlayerManager.instance.ensureInitialized();
    final player = MediaPlayerManager.instance.player;
    final controller = MediaPlayerManager.instance.controller;
    if (!mounted || player == null || controller == null) return;

    _player = player;
    _videoController = controller;

    _subscriptions.add(
      player.stream.playing.listen((playing) {
        if (!mounted) return;
        if (playing) _reconnectAttempts = 0;
        if (_isPlaying != playing) {
          setState(() => _isPlaying = playing);
        }
      }),
    );
    _subscriptions.add(
      player.stream.completed.listen((completed) {
        if (!mounted ||
            !completed ||
            _userPaused ||
            widget.mediaType != PlayerMediaType.live) {
          return;
        }
        if (_reconnectAttempts >= 5) return;
        _reconnectAttempts++;
        _reconnectTimer?.cancel();
        _showOsd('Menyambung ulang (${_reconnectAttempts}/5)...');
        _reconnectTimer = Timer(const Duration(milliseconds: 1500), () {
          if (mounted && !_userPaused) {
            _openCurrentMedia();
          }
        });
      }),
    );
    _subscriptions.add(
      player.stream.buffering.listen((buffering) {
        if (mounted && _isBuffering != buffering) {
          setState(() => _isBuffering = buffering);
        }
      }),
    );
    _subscriptions.add(
      player.stream.position.listen((pos) {
        _position = pos;
        if (mounted && _showOverlay) {
          setState(() {});
        }
      }),
    );
    _subscriptions.add(
      player.stream.duration.listen((dur) {
        if (mounted && _duration != dur) {
          setState(() => _duration = dur);
        }
      }),
    );
    _subscriptions.add(
      player.stream.error.listen((err) {
        if (mounted && err.isNotEmpty) {
          setState(() {
            _errorMessage = err;
            _isBuffering = false;
          });
        }
      }),
    );

    setState(() {});
    await _refreshFavoriteState();
    await _openCurrentMedia();
    _showOsd(_currentTitle);

    if (widget.mediaType == PlayerMediaType.live &&
        widget.liveChannels.isNotEmpty) {
      _loadLiveEpg(widget.liveChannels[_currentIndex].streamId);
    }
  }

  Future<void> _openCurrentMedia({
    Duration debounce = Duration.zero,
    bool forceReopen = true,
  }) async {
    _userPaused = false;
    setState(() {
      _errorMessage = null;
      _isBuffering = true;
    });

    try {
      await MediaPlayerManager.instance.playUrl(
        _currentUrl,
        debounce: debounce,
        forceReopen: forceReopen,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Gagal membuka stream: $e';
          _isBuffering = false;
        });
      }
    }
  }

  Future<void> _loadLiveEpg(int streamId) async {
    final listings = await widget.service.getShortEpg(streamId, limit: 2);
    if (mounted) {
      setState(() => _epgListings = listings);
    }
  }

  Future<void> _refreshFavoriteState() async {
    final favs = await StorageService.loadFavorites();
    if (!mounted) return;

    bool found = false;
    if (widget.mediaType == PlayerMediaType.live &&
        widget.liveChannels.isNotEmpty) {
      final ch = widget.liveChannels[_currentIndex];
      found = favs.any((e) => e.uniqueKey == '${FavoriteType.live.name}_${ch.streamId}');
    } else if (widget.mediaType == PlayerMediaType.vod &&
        widget.vodStream != null) {
      found = favs.any(
        (e) => e.uniqueKey == '${FavoriteType.vod.name}_${widget.vodStream!.streamId}',
      );
    }
    setState(() => _isFavorite = found);
  }

  Future<void> _toggleFavorite() async {
    FavoriteItem? item;
    if (widget.mediaType == PlayerMediaType.live &&
        widget.liveChannels.isNotEmpty) {
      final ch = widget.liveChannels[_currentIndex];
      item = FavoriteItem(
        type: FavoriteType.live,
        id: ch.streamId,
        title: ch.name,
        imageUrl: ch.streamIcon,
        categoryId: ch.categoryId,
      );
    } else if (widget.mediaType == PlayerMediaType.vod &&
        widget.vodStream != null) {
      final vod = widget.vodStream!;
      item = FavoriteItem(
        type: FavoriteType.vod,
        id: vod.streamId,
        title: vod.name,
        imageUrl: vod.streamIcon,
        categoryId: vod.categoryId,
        extraExtension: vod.containerExtension,
      );
    }
    if (item == null) return;

    final updated = await StorageService.toggleFavorite(item);
    if (!mounted) return;
    setState(() {
      _isFavorite = updated.any((e) => e.uniqueKey == item!.uniqueKey);
    });
    _showOsd(_isFavorite ? 'Ditambahkan ke Favorit' : 'Dihapus dari Favorit');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _overlayTimer?.cancel();
    _zapTimer?.cancel();
    _osdTimer?.cancel();
    _reconnectTimer?.cancel();
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
    _rootFocusNode.dispose();
    _playPauseFocusNode.dispose();
    WakelockPlus.disable();
    MediaPlayerManager.instance.stop();
    super.dispose();
  }

  void _scheduleOverlayHide() {
    _overlayTimer?.cancel();
    if (!_showOverlay) return;
    _overlayTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && _showOverlay) {
        setState(() => _showOverlay = false);
        _rootFocusNode.requestFocus();
      }
    });
  }

  void _toggleOverlay() {
    setState(() => _showOverlay = !_showOverlay);
    if (_showOverlay) {
      _scheduleOverlayHide();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _playPauseFocusNode.requestFocus();
      });
    } else {
      _overlayTimer?.cancel();
      _rootFocusNode.requestFocus();
    }
  }

  void _showOsd(String message) {
    _osdTimer?.cancel();
    setState(() => _osdMessage = message);
    _osdTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _osdMessage = '');
    });
  }

  Future<void> _zapChannel(int delta) async {
    if (widget.mediaType == PlayerMediaType.live &&
        widget.liveChannels.length > 1) {
      final len = widget.liveChannels.length;
      final nextIndex = (_currentIndex + delta + len) % len;
      final ch = widget.liveChannels[nextIndex];
      setState(() {
        _currentIndex = nextIndex;
        _currentTitle = ch.name;
        _currentSubtitle = ch.num > 0 ? 'Saluran #${ch.num}' : 'Live TV';
        _currentArtwork = ch.streamIcon;
        _currentUrl = widget.service.buildLiveUrl(
          ch.streamId,
          extension: _liveFormat,
        );
        _epgListings = [];
        _showZapBanner = true;
      });
      _zapTimer?.cancel();
      _zapTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _showZapBanner = false);
      });
      await _refreshFavoriteState();
      await _openCurrentMedia(
        debounce: const Duration(milliseconds: 300),
        forceReopen: true,
      );
      _loadLiveEpg(ch.streamId);
    } else if (widget.mediaType == PlayerMediaType.series &&
        widget.seriesEpisodes.length > 1) {
      final len = widget.seriesEpisodes.length;
      final nextIndex = (_currentIndex + delta + len) % len;
      final ep = widget.seriesEpisodes[nextIndex];
      setState(() {
        _currentIndex = nextIndex;
        _currentTitle = 'S${ep.season}E${ep.episodeNum} - ${ep.title}';
        _currentSubtitle = 'Episode ${ep.episodeNum}';
        _currentUrl = widget.service.buildSeriesEpisodeUrl(
          ep.id,
          extension: ep.containerExtension,
        );
        _showZapBanner = true;
      });
      _zapTimer?.cancel();
      _zapTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _showZapBanner = false);
      });
      await _openCurrentMedia(
        debounce: const Duration(milliseconds: 300),
        forceReopen: true,
      );
    }
  }

  Future<void> _seekBy(Duration offset) async {
    if (widget.mediaType == PlayerMediaType.live) return;
    if (_duration <= Duration.zero) return;
    final target = _position + offset;
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > _duration ? _duration : target);
    await _player?.seek(clamped);
    final sign = offset.isNegative ? '-' : '+';
    _showOsd('Seek $sign${offset.inSeconds.abs()} detik (${_formatDuration(clamped)})');
  }

  void _cycleAspectRatio() {
    final nextIdx = (_aspectIndex + 1) % _aspectPresets.length;
    setState(() => _aspectIndex = nextIdx);
    final preset = _aspectPresets[nextIdx];
    StorageService.saveAspectRatio(preset.key);
    _showOsd('Rasio Aspek: ${preset.label}');
    _scheduleOverlayHide();
  }

  Future<void> _toggleLiveFormat() async {
    if (widget.mediaType != PlayerMediaType.live ||
        widget.liveChannels.isEmpty) {
      return;
    }
    final nextFormat = _liveFormat == 'ts' ? 'm3u8' : 'ts';
    final ch = widget.liveChannels[_currentIndex];
    setState(() {
      _liveFormat = nextFormat;
      _currentUrl = widget.service.buildLiveUrl(
        ch.streamId,
        extension: nextFormat,
      );
    });
    await StorageService.saveLiveFormat(nextFormat);
    _showOsd('Format Stream: ${nextFormat.toUpperCase()}');
    await _openCurrentMedia();
  }

  Future<void> _openTrackPicker({required bool isAudio}) async {
    final player = _player;
    if (player == null) return;
    _overlayTimer?.cancel();
    final tracks = player.state.tracks;
    final currentTrack = player.state.track;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        if (isAudio) {
          final audios = tracks.audio;
          return AlertDialog(
            title: const Text('Pilih Trek Audio (AC3 / EAC3 / Stereo)'),
            content: SizedBox(
              width: 460,
              child: audios.isEmpty
                  ? const Text('Tidak ada trek audio tambahan terdeteksi.')
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: audios.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, index) {
                        final track = audios[index];
                        final selected = currentTrack.audio.id == track.id;
                        final label = _describeAudioTrack(track, index);
                        return TvFocusable(
                          autofocus: selected || index == 0,
                          borderRadius: BorderRadius.circular(10),
                          onPressed: () {
                            player.setAudioTrack(track);
                            Navigator.of(ctx).pop();
                            _showOsd('Audio: $label');
                          },
                          builder: (_, isFocused) {
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              color: selected
                                  ? AppTheme.accentGold.withAlpha(45)
                                  : (isFocused
                                      ? AppTheme.surfaceHover
                                      : AppTheme.surface),
                              child: Row(
                                children: [
                                  Icon(
                                    selected
                                        ? Icons.check_circle_rounded
                                        : Icons.audiotrack_rounded,
                                    color: selected
                                        ? AppTheme.accentGoldBright
                                        : AppTheme.textSecondary,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      label,
                                      style: const TextStyle(
                                        color: AppTheme.textPrimary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
            actions: [
              TvFocusable(
                onPressed: () => Navigator.of(ctx).pop(),
                builder: (_, isFocused) => Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  color: isFocused
                      ? AppTheme.surfaceHover
                      : AppTheme.surface,
                  child: const Text('Tutup'),
                ),
              ),
            ],
          );
        } else {
          final subs = tracks.subtitle;
          return AlertDialog(
            title: const Text('Pilih Subtitle'),
            content: SizedBox(
              width: 460,
              child: subs.isEmpty
                  ? const Text('Tidak ada trek subtitle tersedia.')
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: subs.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, index) {
                        final track = subs[index];
                        final selected = currentTrack.subtitle.id == track.id;
                        final label = _describeSubtitleTrack(track, index);
                        return TvFocusable(
                          autofocus: selected || index == 0,
                          borderRadius: BorderRadius.circular(10),
                          onPressed: () {
                            player.setSubtitleTrack(track);
                            Navigator.of(ctx).pop();
                            _showOsd('Subtitle: $label');
                          },
                          builder: (_, isFocused) {
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              color: selected
                                  ? AppTheme.accentGold.withAlpha(45)
                                  : (isFocused
                                      ? AppTheme.surfaceHover
                                      : AppTheme.surface),
                              child: Row(
                                children: [
                                  Icon(
                                    selected
                                        ? Icons.check_circle_rounded
                                        : Icons.subtitles_rounded,
                                    color: selected
                                        ? AppTheme.accentGoldBright
                                        : AppTheme.textSecondary,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      label,
                                      style: const TextStyle(
                                        color: AppTheme.textPrimary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
            actions: [
              TvFocusable(
                onPressed: () => Navigator.of(ctx).pop(),
                builder: (_, isFocused) => Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  color: isFocused
                      ? AppTheme.surfaceHover
                      : AppTheme.surface,
                  child: const Text('Tutup'),
                ),
              ),
            ],
          );
        }
      },
    );

    if (mounted && _showOverlay) {
      _scheduleOverlayHide();
    }
  }

  String _describeAudioTrack(AudioTrack track, int index) {
    if (track.id == 'auto') return 'Otomatis (Default)';
    if (track.id == 'no') return 'Matikan Audio';
    final parts = <String>[];
    if (track.title != null && track.title!.isNotEmpty) {
      parts.add(track.title!);
    }
    if (track.language != null && track.language!.isNotEmpty) {
      parts.add(track.language!.toUpperCase());
    }
    if (track.codec != null && track.codec!.isNotEmpty) {
      parts.add(track.codec!.toUpperCase());
    }
    if (parts.isEmpty) return 'Trek Audio #${index + 1}';
    return parts.join(' • ');
  }

  String _describeSubtitleTrack(SubtitleTrack track, int index) {
    if (track.id == 'auto') return 'Otomatis';
    if (track.id == 'no') return 'Nonaktif';
    final parts = <String>[];
    if (track.title != null && track.title!.isNotEmpty) {
      parts.add(track.title!);
    }
    if (track.language != null && track.language!.isNotEmpty) {
      parts.add(track.language!.toUpperCase());
    }
    if (parts.isEmpty) return 'Subtitle #${index + 1}';
    return parts.join(' • ');
  }

  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) return '$hours:$minutes:$seconds';
    return '$minutes:$seconds';
  }

  void _handleBackNavigation() {
    if (_showOverlay) {
      _overlayTimer?.cancel();
      setState(() => _showOverlay = false);
      _rootFocusNode.requestFocus();
      return;
    }
    Navigator.of(context).pop();
  }

  KeyEventResult _handleRootKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape) {
      _handleBackNavigation();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.goBack) {
      return KeyEventResult.ignored;
    }

    if (_showOverlay) {
      _scheduleOverlayHide();
      return KeyEventResult.ignored;
    }

    // Saat overlay tersembunyi (Fullscreen bersih)
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.gameButtonA ||
        key == LogicalKeyboardKey.space) {
      _toggleOverlay();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.channelUp) {
      _zapChannel(-1);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.channelDown) {
      _zapChannel(1);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowLeft) {
      _seekBy(const Duration(seconds: -10));
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowRight) {
      _seekBy(const Duration(seconds: 10));
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.mediaPlayPause) {
      _userPaused = _isPlaying;
      MediaPlayerManager.instance.playOrPause();
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final preset = _aspectPresets[_aspectIndex];
    final currentEpg = _epgListings.isNotEmpty ? _epgListings.first : null;
    final nextEpg = _epgListings.length > 1 ? _epgListings[1] : null;
    final canZap = (widget.mediaType == PlayerMediaType.live &&
            widget.liveChannels.length > 1) ||
        (widget.mediaType == PlayerMediaType.series &&
            widget.seriesEpisodes.length > 1);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          _handleBackNavigation();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _rootFocusNode,
          autofocus: !_showOverlay,
          onKeyEvent: _handleRootKeyEvent,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggleOverlay,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Surface Video Native (libmpv / media_kit)
                if (_videoController != null)
                  Center(
                    child: RepaintBoundary(
                      child: Video(
                        controller: _videoController!,
                        controls: NoVideoControls,
                        pauseUponEnteringBackgroundMode: false,
                        fit: preset.fit,
                        aspectRatio: preset.aspectRatio,
                      ),
                    ),
                  ),

                // Indikator Buffering
                if (_isBuffering && _errorMessage == null)
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 16,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withAlpha(180),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.8,
                              color: AppTheme.accentGoldBright,
                            ),
                          ),
                          SizedBox(width: 14),
                          Text(
                            'Memuat siaran...',
                            style: TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // Banner Error Stream
                if (_errorMessage != null)
                  Center(
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 520),
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withAlpha(240),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppTheme.danger),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: AppTheme.danger,
                            size: 42,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Gagal Memutar Stream',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: AppTheme.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TvFocusable(
                                autofocus: true,
                                onPressed: _openCurrentMedia,
                                builder: (_, isFocused) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 10,
                                  ),
                                  color: isFocused
                                      ? AppTheme.accentBlueBright
                                      : AppTheme.accentBlue,
                                  child: const Text(
                                    'Coba Lagi',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              if (widget.mediaType == PlayerMediaType.live) ...[
                                const SizedBox(width: 12),
                                TvFocusable(
                                  onPressed: _toggleLiveFormat,
                                  builder: (_, isFocused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                      vertical: 10,
                                    ),
                                    color: isFocused
                                        ? AppTheme.surfaceHover
                                        : AppTheme.surfaceElevated,
                                    child: Text(
                                      'Ganti ke ${_liveFormat == 'ts' ? 'HLS (.m3u8)' : 'MPEG-TS (.ts)'}',
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(width: 12),
                              TvFocusable(
                                onPressed: () => Navigator.of(context).pop(),
                                builder: (_, isFocused) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 10,
                                  ),
                                  color: isFocused
                                      ? AppTheme.surfaceHover
                                      : AppTheme.surfaceElevated,
                                  child: const Text('Kembali'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                // OSD Singkat (Rasio Aspek, Seek, Favorit)
                if (_osdMessage.isNotEmpty)
                  Positioned(
                    top: 28,
                    right: 32,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withAlpha(230),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppTheme.accentGold),
                      ),
                      child: Text(
                        _osdMessage,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                  ),

                // OSD Channel Zapping saat tombol Atas/Bawah ditekan
                if (_showZapBanner && !_showOverlay)
                  Positioned(
                    left: 36,
                    right: 36,
                    bottom: 34,
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withAlpha(235),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppTheme.accentGold.withAlpha(180),
                          width: 1.5,
                        ),
                      ),
                      child: Row(
                        children: [
                          _buildArtworkThumb(56),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _currentTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  currentEpg != null &&
                                          currentEpg.title.isNotEmpty
                                      ? '${currentEpg.title} (${currentEpg.timeRangeLabel})'
                                      : _currentSubtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: AppTheme.accentCyan,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Text(
                            'Atas/Bawah: Ganti Saluran',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // Overlay Kontrol Player TV (OK/Select untuk Tampilkan/Sembunyikan)
                if (_showOverlay)
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withAlpha(210),
                          Colors.transparent,
                          Colors.black.withAlpha(230),
                        ],
                      ),
                    ),
                    child: SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 32,
                          vertical: 24,
                        ),
                        child: Column(
                          children: [
                            // Bar Atas: Info Saluran / Film
                            Row(
                              children: [
                                _buildArtworkThumb(54),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          if (widget.mediaType ==
                                              PlayerMediaType.live)
                                            Container(
                                              margin: const EdgeInsets.only(
                                                right: 10,
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: AppTheme.danger,
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                              ),
                                              child: Text(
                                                'LIVE • ${_liveFormat.toUpperCase()}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          Expanded(
                                            child: Text(
                                              _currentTitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 22,
                                                fontWeight: FontWeight.w800,
                                                color: AppTheme.textPrimary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        currentEpg != null &&
                                                currentEpg.title.isNotEmpty
                                            ? 'Sedang Tayang: ${currentEpg.title} (${currentEpg.timeRangeLabel})${nextEpg != null ? '  |  Berikutnya: ${nextEpg.title}' : ''}'
                                            : _currentSubtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: AppTheme.accentCyan,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.surfaceElevated
                                        .withAlpha(220),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: AppTheme.borderSubtle,
                                    ),
                                  ),
                                  child: Text(
                                    'Rasio: ${preset.label}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const Spacer(),

                            // Progress Bar untuk VOD / Series
                            if (widget.mediaType != PlayerMediaType.live) ...[
                              Row(
                                children: [
                                  Text(
                                    _formatDuration(_position),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: AppTheme.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: LinearProgressIndicator(
                                        value: _duration.inMilliseconds > 0
                                            ? (_position.inMilliseconds /
                                                    _duration.inMilliseconds)
                                                .clamp(0.0, 1.0)
                                            : 0.0,
                                        minHeight: 6,
                                        backgroundColor:
                                            Colors.white.withAlpha(55),
                                        valueColor:
                                            const AlwaysStoppedAnimation<Color>(
                                          AppTheme.accentGoldBright,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    _formatDuration(_duration),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                            ],

                            // Bar Kontrol Remote TV
                            FocusTraversalGroup(
                              policy: OrderedTraversalPolicy(),
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    _ControlButton(
                                      icon: Icons.arrow_back_rounded,
                                      label: 'Keluar',
                                      onPressed: () =>
                                          Navigator.of(context).pop(),
                                    ),
                                    const SizedBox(width: 10),
                                    if (canZap) ...[
                                      _ControlButton(
                                        icon: Icons.skip_previous_rounded,
                                        label: 'Sebelumnya',
                                        onPressed: () => _zapChannel(-1),
                                      ),
                                      const SizedBox(width: 10),
                                    ],
                                    if (widget.mediaType !=
                                        PlayerMediaType.live) ...[
                                      _ControlButton(
                                        icon: Icons.replay_10_rounded,
                                        label: '-10 Detik',
                                        onPressed: () => _seekBy(
                                          const Duration(seconds: -10),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                    ],
                                    _ControlButton(
                                      focusNode: _playPauseFocusNode,
                                      autofocus: true,
                                      isPrimary: true,
                                      icon: _isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      label: _isPlaying ? 'Jeda' : 'Putar',
                                      onPressed: () {
                                        _userPaused = _isPlaying;
                                        MediaPlayerManager.instance.playOrPause();
                                        _scheduleOverlayHide();
                                      },
                                    ),
                                    const SizedBox(width: 10),
                                    if (widget.mediaType !=
                                        PlayerMediaType.live) ...[
                                      _ControlButton(
                                        icon: Icons.forward_10_rounded,
                                        label: '+10 Detik',
                                        onPressed: () => _seekBy(
                                          const Duration(seconds: 10),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                    ],
                                    if (canZap) ...[
                                      _ControlButton(
                                        icon: Icons.skip_next_rounded,
                                        label: 'Berikutnya',
                                        onPressed: () => _zapChannel(1),
                                      ),
                                      const SizedBox(width: 10),
                                    ],
                                    _ControlButton(
                                      icon: Icons.aspect_ratio_rounded,
                                      label: 'Rasio Aspek',
                                      onPressed: _cycleAspectRatio,
                                    ),
                                    const SizedBox(width: 10),
                                    _ControlButton(
                                      icon: Icons.audiotrack_rounded,
                                      label: 'Audio',
                                      onPressed: () =>
                                          _openTrackPicker(isAudio: true),
                                    ),
                                    const SizedBox(width: 10),
                                    _ControlButton(
                                      icon: Icons.subtitles_rounded,
                                      label: 'Subtitle',
                                      onPressed: () =>
                                          _openTrackPicker(isAudio: false),
                                    ),
                                    const SizedBox(width: 10),
                                    _ControlButton(
                                      icon: Icons.sync_rounded,
                                      label:
                                          'Audio Sync (${formatAudioDelayMs(MediaPlayerManager.instance.audioDelayMs)})',
                                      onPressed: () async {
                                        _overlayTimer?.cancel();
                                        await showAudioSyncDialog(context);
                                        if (mounted) {
                                          setState(() {});
                                          _scheduleOverlayHide();
                                        }
                                      },
                                    ),
                                    if (widget.mediaType ==
                                        PlayerMediaType.live) ...[
                                      const SizedBox(width: 10),
                                      _ControlButton(
                                        icon: Icons.swap_horiz_rounded,
                                        label: _liveFormat.toUpperCase(),
                                        onPressed: _toggleLiveFormat,
                                      ),
                                    ],
                                    if (widget.mediaType !=
                                        PlayerMediaType.series) ...[
                                      const SizedBox(width: 10),
                                      _ControlButton(
                                        icon: _isFavorite
                                            ? Icons.star_rounded
                                            : Icons.star_border_rounded,
                                        label: 'Favorit',
                                        onPressed: _toggleFavorite,
                                      ),
                                    ],
                                    const SizedBox(width: 10),
                                    _ControlButton(
                                      icon: Icons.visibility_off_rounded,
                                      label: 'Sembunyikan',
                                      onPressed: _toggleOverlay,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'Tips Remote: Atas/Bawah untuk Channel Zapping  •  OK untuk Overlay  •  Back untuk Keluar',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildArtworkThumb(double size) {
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: _currentArtwork.isNotEmpty
          ? CachedNetworkImage(
              imageUrl: _currentArtwork,
              fit: BoxFit.contain,
              errorWidget: (_, __, ___) => const Icon(
                Icons.live_tv_rounded,
                color: AppTheme.accentGold,
              ),
            )
          : const Icon(
              Icons.live_tv_rounded,
              color: AppTheme.accentGold,
            ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool isPrimary;

  const _ControlButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.focusNode,
    this.autofocus = false,
    this.isPrimary = false,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(7),
      focusScale: 1.04,
      onPressed: onPressed,
      builder: (_, isFocused) {
        final bg = isPrimary
            ? (isFocused ? AppTheme.accentBlueBright : AppTheme.accentBlue)
            : (isFocused
                ? AppTheme.surfaceHover
                : AppTheme.surfacePanel.withAlpha(230));
        final fg = isPrimary ? Colors.white : AppTheme.textPrimary;

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          color: bg,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: fg, size: 22),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
