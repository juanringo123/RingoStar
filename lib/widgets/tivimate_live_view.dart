import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../models/xtream_models.dart';
import '../services/mpv_config.dart';
import '../services/player_manager.dart';
import '../services/storage_service.dart';
import '../services/xtream_service.dart';
import '../theme/app_theme.dart';
import 'audio_sync_dialog.dart';
import 'tv_focusable.dart';

class _AspectPreset {
  final String key;
  final String label;
  final BoxFit fit;
  final double? aspectRatio;

  const _AspectPreset(this.key, this.label, this.fit, this.aspectRatio);
}

/// Tampilan Live TV bergaya TiviMate:
/// - 3-Column Cascading Layout (Grup/Kategori | Saluran | Timeline EPG Horizontal)
/// - Split View Atas (Detail Acara EPG + Live Video Preview di pojok kanan atas)
/// - OK 1x = Preview, OK 2x = Fullscreen tanpa reload stream
/// - Fullscreen Overlays khas TiviMate (OK: Info Bar, Kiri: Channel List Transparan,
///   Atas/Bawah: Zapping, Kanan / Long-Press OK: Quick Menu).
class TiviMateLiveView extends StatefulWidget {
  final XtreamService service;
  final Player player;
  final VideoController videoController;
  final List<XtreamCategory> categories;
  final List<LiveStream> streams;
  final List<FavoriteItem> favorites;
  final String liveFormat;
  final String defaultAspectRatio;
  final String decoderMode;
  final bool isLoading;
  final String? loadError;
  final LiveStream? initialPlayingChannel;
  final VoidCallback onRetry;
  final ValueChanged<List<FavoriteItem>> onFavoritesChanged;
  final ValueChanged<String> onLiveFormatChanged;
  final ValueChanged<String> onAspectRatioChanged;
  final ValueChanged<String>? onDecoderModeChanged;
  final ValueChanged<bool> onFullscreenChanged;

  const TiviMateLiveView({
    super.key,
    required this.service,
    required this.player,
    required this.videoController,
    required this.categories,
    required this.streams,
    required this.favorites,
    required this.liveFormat,
    required this.defaultAspectRatio,
    this.decoderMode = 'hw_plus',
    required this.isLoading,
    required this.loadError,
    this.initialPlayingChannel,
    required this.onRetry,
    required this.onFavoritesChanged,
    required this.onLiveFormatChanged,
    required this.onAspectRatioChanged,
    this.onDecoderModeChanged,
    required this.onFullscreenChanged,
  });

  @override
  State<TiviMateLiveView> createState() => TiviMateLiveViewState();
}

class TiviMateLiveViewState extends State<TiviMateLiveView> {
  static const String _groupAll = 'all';
  static const String _groupFavorites = '__favorites__';

  static const List<_AspectPreset> _aspectPresets = [
    _AspectPreset('fit', 'Auto (Fit)', BoxFit.contain, null),
    _AspectPreset('16:9', '16:9', BoxFit.fill, 16 / 9),
    _AspectPreset('4:3', '4:3', BoxFit.fill, 4 / 3),
    _AspectPreset('fill', 'Zoom (Crop)', BoxFit.cover, null),
    _AspectPreset('stretch', 'Stretch', BoxFit.fill, null),
  ];

  final FocusNode _fullscreenRootFocus = FocusNode();
  final FocusNode _firstChannelFocus = FocusNode();
  final FocusNode _overlayFirstFocus = FocusNode();
  final FocusNode _quickMenuFirstFocus = FocusNode();

  final Map<int, List<EpgListing>> _epgCache = {};
  final Set<int> _epgFetching = {};
  final List<StreamSubscription<dynamic>> _playerSubs = [];

  String _selectedGroupId = _groupAll;
  LiveStream? _focusedChannel;
  LiveStream? _playingChannel;
  bool _isFullscreen = false;

  // Overlay saat fullscreen
  bool _showInfoBar = false;
  bool _showChannelOverlay = false;
  bool _showQuickMenu = false;

  // Metadata real-time dari MediaKit
  bool _isBuffering = false;
  bool _isPlaying = false;
  int? _videoWidth;
  int? _videoHeight;
  double? _videoFps;
  String? _videoCodec;
  String? _audioCodec;
  String? _audioChannels;
  String? _playerError;

  int _aspectIndex = 0;
  String _osdMessage = '';
  bool _userPaused = false;
  int _reconnectAttempts = 0;
  Timer? _infoBarTimer;
  Timer? _osdTimer;
  Timer? _epgDebounce;
  Timer? _reconnectTimer;
  DateTime? _fullscreenOkDownAt;
  bool _fullscreenLongPressFired = false;

  @override
  void initState() {
    super.initState();
    _syncAspectIndex(widget.defaultAspectRatio);
    _bindPlayerStreams();

    if (widget.initialPlayingChannel != null) {
      _playingChannel = widget.initialPlayingChannel;
      _focusedChannel = widget.initialPlayingChannel;
      _loadEpgForChannelAndNeighbors(widget.initialPlayingChannel!);
    } else if (widget.streams.isNotEmpty) {
      _focusedChannel = widget.streams.first;
      _playInPreview(widget.streams.first);
    }
  }

  @override
  void didUpdateWidget(covariant TiviMateLiveView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      for (final sub in _playerSubs) {
        sub.cancel();
      }
      _playerSubs.clear();
      _bindPlayerStreams();
      if (_playingChannel != null) {
        _openChannelMedia(_playingChannel!);
      }
    }
    if (oldWidget.defaultAspectRatio != widget.defaultAspectRatio) {
      _syncAspectIndex(widget.defaultAspectRatio);
    }
    if (oldWidget.streams.isEmpty && widget.streams.isNotEmpty) {
      _focusedChannel ??= widget.streams.first;
      if (_playingChannel == null) {
        _playInPreview(widget.streams.first);
      }
    }
  }

  void _syncAspectIndex(String key) {
    final idx = _aspectPresets.indexWhere((e) => e.key == key);
    if (idx >= 0) _aspectIndex = idx;
  }

  void _bindPlayerStreams() {
    _playerSubs.add(
      widget.player.stream.playing.listen((v) {
        if (!mounted) return;
        if (v) _reconnectAttempts = 0;
        if (_isPlaying != v) {
          setState(() => _isPlaying = v);
        }
      }),
    );
    _playerSubs.add(
      widget.player.stream.completed.listen((completed) {
        if (!mounted || !completed || _userPaused || _playingChannel == null) {
          return;
        }
        if (_reconnectAttempts >= 5) return;
        _reconnectAttempts++;
        _reconnectTimer?.cancel();
        _showOsd('Menyambung ulang (${_reconnectAttempts}/5)...');
        final target = _playingChannel!;
        _reconnectTimer = Timer(const Duration(milliseconds: 1500), () {
          if (mounted && !_userPaused && _playingChannel?.streamId == target.streamId) {
            _openChannelMedia(target, forceReopen: true);
          }
        });
      }),
    );
    _playerSubs.add(
      widget.player.stream.buffering.listen((v) {
        if (mounted && _isBuffering != v) {
          setState(() => _isBuffering = v);
        }
      }),
    );
    _playerSubs.add(
      widget.player.stream.width.listen((v) {
        if (mounted && _videoWidth != v) {
          setState(() => _videoWidth = v);
        }
      }),
    );
    _playerSubs.add(
      widget.player.stream.height.listen((v) {
        if (mounted && _videoHeight != v) {
          setState(() => _videoHeight = v);
        }
      }),
    );
    _playerSubs.add(
      widget.player.stream.track.listen((track) {
        if (!mounted) return;
        setState(() {
          _videoFps = track.video.fps;
          _videoCodec = track.video.codec;
          _audioCodec = track.audio.codec;
          _audioChannels = track.audio.channels;
        });
      }),
    );
    _playerSubs.add(
      widget.player.stream.audioParams.listen((params) {
        if (!mounted) return;
        if (params.channels != null && params.channels!.isNotEmpty) {
          setState(() => _audioChannels = params.channels);
        }
      }),
    );
    _playerSubs.add(
      widget.player.stream.error.listen((err) {
        if (mounted && err.isNotEmpty) {
          setState(() {
            _playerError = err;
            _isBuffering = false;
          });
        }
      }),
    );
  }

  @override
  void dispose() {
    _infoBarTimer?.cancel();
    _osdTimer?.cancel();
    _epgDebounce?.cancel();
    _reconnectTimer?.cancel();
    for (final sub in _playerSubs) {
      sub.cancel();
    }
    _playerSubs.clear();
    _fullscreenRootFocus.dispose();
    _firstChannelFocus.dispose();
    _overlayFirstFocus.dispose();
    _quickMenuFirstFocus.dispose();
    WakelockPlus.disable();
    MediaPlayerManager.instance.stop();
    super.dispose();
  }

  /// Dipanggil dari luar (Dashboard) bila tombol Back sistem ditekan saat fullscreen.
  bool handleSystemBack() {
    if (!_isFullscreen) return false;
    if (_showQuickMenu) {
      setState(() => _showQuickMenu = false);
      _fullscreenRootFocus.requestFocus();
      return true;
    }
    if (_showChannelOverlay) {
      setState(() => _showChannelOverlay = false);
      _fullscreenRootFocus.requestFocus();
      return true;
    }
    if (_showInfoBar) {
      _infoBarTimer?.cancel();
      setState(() => _showInfoBar = false);
      _fullscreenRootFocus.requestFocus();
      return true;
    }
    _exitFullscreen();
    return true;
  }

  Future<void> _playInPreview(
    LiveStream channel, {
    Duration debounce = const Duration(milliseconds: 120),
    bool forceReopen = false,
  }) async {
    _userPaused = false;
    _reconnectAttempts = 0;
    _reconnectTimer?.cancel();
    setState(() {
      _playingChannel = channel;
      _focusedChannel = channel;
      _playerError = null;
      _isBuffering = true;
    });
    _loadEpgForChannelAndNeighbors(channel);
    await _openChannelMedia(
      channel,
      debounce: debounce,
      forceReopen: forceReopen,
    );
  }

  Future<void> _openChannelMedia(
    LiveStream channel, {
    Duration debounce = Duration.zero,
    bool forceReopen = false,
  }) async {
    final url = widget.service.buildLiveUrl(
      channel.streamId,
      extension: widget.liveFormat,
    );
    try {
      await MediaPlayerManager.instance.playUrl(
        url,
        debounce: debounce,
        forceReopen: forceReopen,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _playerError = 'Gagal membuka stream: $e';
          _isBuffering = false;
        });
      }
    }
  }

  void _onChannelActivated(LiveStream channel) {
    if (_playingChannel?.streamId == channel.streamId) {
      // OK 2x pada saluran aktif -> langsung Fullscreen tanpa reload!
      _enterFullscreen();
    } else {
      // OK 1x pada saluran baru -> putar di kotak Preview kanan atas
      _playInPreview(channel);
    }
  }

  void _enterFullscreen() {
    if (_playingChannel == null) return;
    WakelockPlus.enable();
    setState(() {
      _isFullscreen = true;
      _showInfoBar = true;
      _showChannelOverlay = false;
      _showQuickMenu = false;
    });
    widget.onFullscreenChanged(true);
    _scheduleInfoBarHide();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fullscreenRootFocus.requestFocus();
    });
  }

  void _exitFullscreen() {
    _infoBarTimer?.cancel();
    WakelockPlus.disable();
    setState(() {
      _isFullscreen = false;
      _showInfoBar = false;
      _showChannelOverlay = false;
      _showQuickMenu = false;
    });
    widget.onFullscreenChanged(false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _firstChannelFocus.requestFocus();
    });
  }

  void _scheduleInfoBarHide({Duration duration = const Duration(seconds: 5)}) {
    _infoBarTimer?.cancel();
    _infoBarTimer = Timer(duration, () {
      if (mounted && _isFullscreen && _showInfoBar) {
        setState(() => _showInfoBar = false);
      }
    });
  }

  void _showOsd(String text) {
    _osdTimer?.cancel();
    setState(() => _osdMessage = text);
    _osdTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _osdMessage = '');
    });
  }

  List<LiveStream> _channelsForGroup(String groupId) {
    if (groupId == _groupAll) return widget.streams;
    if (groupId == _groupFavorites) {
      final favIds = widget.favorites
          .where((f) => f.type == FavoriteType.live)
          .map((f) => f.id)
          .toSet();
      return widget.streams.where((s) => favIds.contains(s.streamId)).toList();
    }
    return widget.streams.where((s) => s.categoryId == groupId).toList();
  }

  int _groupCount(String groupId) => _channelsForGroup(groupId).length;

  bool _isFavorite(int streamId) {
    return widget.favorites.any(
      (f) => f.type == FavoriteType.live && f.id == streamId,
    );
  }

  Future<void> _toggleFavorite(LiveStream channel) async {
    final updated = await StorageService.toggleFavorite(
      FavoriteItem(
        type: FavoriteType.live,
        id: channel.streamId,
        title: channel.name,
        imageUrl: channel.streamIcon,
        categoryId: channel.categoryId,
      ),
    );
    widget.onFavoritesChanged(updated);
    final nowFav = updated.any(
      (f) => f.type == FavoriteType.live && f.id == channel.streamId,
    );
    _showOsd(
      nowFav
          ? '${channel.name} ditambahkan ke Favorit'
          : '${channel.name} dihapus dari Favorit',
    );
  }

  void _loadEpgForChannelAndNeighbors(LiveStream channel) {
    _epgDebounce?.cancel();
    _epgDebounce = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      final list = _channelsForGroup(_selectedGroupId);
      final idx = list.indexWhere((e) => e.streamId == channel.streamId);
      final targets = <LiveStream>[channel];
      if (idx >= 0) {
        for (int delta = -2; delta <= 4; delta++) {
          final targetIdx = idx + delta;
          if (targetIdx >= 0 && targetIdx < list.length) {
            targets.add(list[targetIdx]);
          }
        }
      }
      for (final ch in targets) {
        _fetchShortEpgIfNeeded(ch.streamId);
      }
    });
  }

  Future<void> _fetchShortEpgIfNeeded(int streamId) async {
    if (_epgCache.containsKey(streamId) || _epgFetching.contains(streamId)) {
      return;
    }
    _epgFetching.add(streamId);
    try {
      final listings = await widget.service.getShortEpg(streamId, limit: 4);
      if (mounted) {
        setState(() {
          _epgCache[streamId] = listings;
        });
      }
    } finally {
      _epgFetching.remove(streamId);
    }
  }

  Future<void> _zapChannel(int delta) async {
    final list = _channelsForGroup(_selectedGroupId);
    final activeList = list.isNotEmpty ? list : widget.streams;
    if (activeList.isEmpty) return;

    final currentIdx = _playingChannel == null
        ? 0
        : activeList.indexWhere((e) => e.streamId == _playingChannel!.streamId);
    final safeIdx = currentIdx < 0 ? 0 : currentIdx;
    final nextIdx = (safeIdx + delta + activeList.length) % activeList.length;
    final nextChannel = activeList[nextIdx];

    if (_isFullscreen) {
      setState(() => _showInfoBar = true);
      _scheduleInfoBarHide(duration: const Duration(seconds: 4));
    }
    await _playInPreview(
      nextChannel,
      debounce: const Duration(milliseconds: 300),
    );
  }

  void _cycleAspectRatio() {
    final nextIdx = (_aspectIndex + 1) % _aspectPresets.length;
    setState(() => _aspectIndex = nextIdx);
    final preset = _aspectPresets[nextIdx];
    StorageService.saveAspectRatio(preset.key);
    widget.onAspectRatioChanged(preset.key);
    _showOsd('Rasio Aspek: ${preset.label}');
  }

  Future<void> _toggleLiveFormat() async {
    final nextFormat = widget.liveFormat == 'ts' ? 'm3u8' : 'ts';
    await StorageService.saveLiveFormat(nextFormat);
    widget.onLiveFormatChanged(nextFormat);
    _showOsd('Format Stream: ${nextFormat.toUpperCase()}');
    if (_playingChannel != null) {
      await _playInPreview(
        _playingChannel!,
        debounce: Duration.zero,
        forceReopen: true,
      );
    }
  }

  String _qualityBadgeText() {
    final w = _videoWidth;
    final h = _videoHeight;
    final parts = <String>[];
    if (w != null && h != null && w > 0 && h > 0) {
      if (h >= 2100) {
        parts.add('4K');
      } else if (h >= 1000) {
        parts.add('FHD');
      } else if (h >= 700) {
        parts.add('HD');
      } else {
        parts.add('SD');
      }
      parts.add('${w}x$h');
    }
    if (_videoFps != null && _videoFps! > 0) {
      parts.add('${_videoFps!.round()} FPS');
    }
    if (_videoCodec != null && _videoCodec!.isNotEmpty) {
      parts.add(_videoCodec!.toUpperCase());
    }
    if (_audioCodec != null && _audioCodec!.isNotEmpty) {
      final ch = (_audioChannels != null && _audioChannels!.isNotEmpty)
          ? ' $_audioChannels'
          : '';
      parts.add('${_audioCodec!.toUpperCase()}$ch');
    }
    if (parts.isEmpty) return widget.liveFormat.toUpperCase();
    return parts.join(' • ');
  }

  Future<void> _openTrackPicker({required bool isAudio}) async {
    final tracks = widget.player.state.tracks;
    final current = widget.player.state.track;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        if (isAudio) {
          final audios = tracks.audio;
          return AlertDialog(
            title: const Text('Pilih Trek Audio'),
            content: SizedBox(
              width: 440,
              child: audios.isEmpty
                  ? const Text('Tidak ada trek audio tambahan terdeteksi.')
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: audios.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (_, idx) {
                        final track = audios[idx];
                        final selected = current.audio.id == track.id;
                        final label = _describeAudioTrack(track, idx);
                        return TvFocusable(
                          autofocus: selected || idx == 0,
                          onPressed: () {
                            widget.player.setAudioTrack(track);
                            Navigator.of(ctx).pop();
                            _showOsd('Audio: $label');
                          },
                          builder: (_, isFocused) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            color: isFocused
                                ? AppTheme.accentBlue
                                : (selected
                                    ? AppTheme.surfaceElevated
                                    : AppTheme.surface),
                            child: Row(
                              children: [
                                Icon(
                                  selected
                                      ? Icons.check_circle_rounded
                                      : Icons.audiotrack_rounded,
                                  size: 18,
                                  color: isFocused
                                      ? Colors.white
                                      : (selected
                                          ? AppTheme.accentBlueBright
                                          : AppTheme.textSecondary),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      color: isFocused
                                          ? Colors.white
                                          : AppTheme.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          );
        } else {
          final subs = tracks.subtitle;
          return AlertDialog(
            title: const Text('Pilih Subtitle'),
            content: SizedBox(
              width: 440,
              child: subs.isEmpty
                  ? const Text('Tidak ada trek subtitle tersedia.')
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: subs.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (_, idx) {
                        final track = subs[idx];
                        final selected = current.subtitle.id == track.id;
                        final label = _describeSubtitleTrack(track, idx);
                        return TvFocusable(
                          autofocus: selected || idx == 0,
                          onPressed: () {
                            widget.player.setSubtitleTrack(track);
                            Navigator.of(ctx).pop();
                            _showOsd('Subtitle: $label');
                          },
                          builder: (_, isFocused) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            color: isFocused
                                ? AppTheme.accentBlue
                                : (selected
                                    ? AppTheme.surfaceElevated
                                    : AppTheme.surface),
                            child: Row(
                              children: [
                                Icon(
                                  selected
                                      ? Icons.check_circle_rounded
                                      : Icons.subtitles_rounded,
                                  size: 18,
                                  color: isFocused
                                      ? Colors.white
                                      : (selected
                                          ? AppTheme.accentBlueBright
                                          : AppTheme.textSecondary),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      color: isFocused
                                          ? Colors.white
                                          : AppTheme.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          );
        }
      },
    );
  }

  Future<void> _openFavoritesQuickPicker() async {
    final favLive = _channelsForGroup(_groupFavorites);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Saluran Favorit'),
        content: SizedBox(
          width: 440,
          height: 360,
          child: favLive.isEmpty
              ? const Center(
                  child: Text(
                    'Belum ada saluran favorit. Tekan lama OK pada saluran untuk menambahkan.',
                    textAlign: TextAlign.center,
                  ),
                )
              : ListView.separated(
                  itemCount: favLive.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, idx) {
                    final ch = favLive[idx];
                    return TvFocusable(
                      autofocus: idx == 0,
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _playInPreview(ch);
                      },
                      builder: (_, isFocused) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        color: isFocused
                            ? AppTheme.accentBlue
                            : AppTheme.surface,
                        child: Row(
                          children: [
                            _ChannelLogoBox(url: ch.streamIcon, size: 32),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                ch.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isFocused
                                      ? Colors.white
                                      : AppTheme.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }

  String _describeAudioTrack(AudioTrack track, int index) {
    if (track.id == 'auto') return 'Otomatis (Default)';
    if (track.id == 'no') return 'Matikan Audio';
    final parts = <String>[
      if (track.title != null && track.title!.isNotEmpty) track.title!,
      if (track.language != null && track.language!.isNotEmpty)
        track.language!.toUpperCase(),
      if (track.codec != null && track.codec!.isNotEmpty)
        track.codec!.toUpperCase(),
    ];
    return parts.isEmpty ? 'Trek Audio #${index + 1}' : parts.join(' • ');
  }

  String _describeSubtitleTrack(SubtitleTrack track, int index) {
    if (track.id == 'auto') return 'Otomatis';
    if (track.id == 'no') return 'Nonaktif';
    final parts = <String>[
      if (track.title != null && track.title!.isNotEmpty) track.title!,
      if (track.language != null && track.language!.isNotEmpty)
        track.language!.toUpperCase(),
    ];
    return parts.isEmpty ? 'Subtitle #${index + 1}' : parts.join(' • ');
  }

  bool _isActivateKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.gameButtonA;
  }

  KeyEventResult _handleFullscreenKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;

    if (event is KeyDownEvent) {
      if (key == LogicalKeyboardKey.escape) {
        handleSystemBack();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.goBack) {
        return KeyEventResult.ignored;
      }

      if (_showChannelOverlay) {
        if (key == LogicalKeyboardKey.arrowRight) {
          setState(() => _showChannelOverlay = false);
          _fullscreenRootFocus.requestFocus();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }

      if (_showQuickMenu) {
        if (key == LogicalKeyboardKey.arrowLeft) {
          setState(() => _showQuickMenu = false);
          _fullscreenRootFocus.requestFocus();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }

      // Saat tidak ada overlay list/quick menu terbuka:
      if (_isActivateKey(key)) {
        _fullscreenOkDownAt = DateTime.now();
        _fullscreenLongPressFired = false;
        return KeyEventResult.handled;
      }

      if (key == LogicalKeyboardKey.arrowLeft) {
        setState(() {
          _showChannelOverlay = true;
          _showInfoBar = false;
          _showQuickMenu = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _overlayFirstFocus.requestFocus();
        });
        return KeyEventResult.handled;
      }

      if (key == LogicalKeyboardKey.arrowRight) {
        setState(() {
          _showQuickMenu = true;
          _showInfoBar = false;
          _showChannelOverlay = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _quickMenuFirstFocus.requestFocus();
        });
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

      if (key == LogicalKeyboardKey.mediaPlayPause) {
        _userPaused = _isPlaying;
        MediaPlayerManager.instance.playOrPause();
        _showOsd(_isPlaying ? 'Jeda' : 'Putar');
        return KeyEventResult.handled;
      }
    } else if (event is KeyRepeatEvent) {
      if (!_showChannelOverlay && !_showQuickMenu && _isActivateKey(key)) {
        final downAt = _fullscreenOkDownAt;
        if (!_fullscreenLongPressFired &&
            downAt != null &&
            DateTime.now().difference(downAt).inMilliseconds >= 450) {
          _fullscreenLongPressFired = true;
          setState(() {
            _showQuickMenu = true;
            _showInfoBar = false;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _quickMenuFirstFocus.requestFocus();
          });
        }
        return KeyEventResult.handled;
      }
    } else if (event is KeyUpEvent) {
      if (!_showChannelOverlay && !_showQuickMenu && _isActivateKey(key)) {
        final wasLong = _fullscreenLongPressFired;
        _fullscreenOkDownAt = null;
        _fullscreenLongPressFired = false;
        if (!wasLong) {
          setState(() => _showInfoBar = !_showInfoBar);
          if (_showInfoBar) {
            _scheduleInfoBarHide();
          } else {
            _infoBarTimer?.cancel();
          }
        }
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.accentBlue),
      );
    }

    if (widget.loadError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 46, color: AppTheme.danger),
            const SizedBox(height: 12),
            Text(
              widget.loadError!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 14),
            ),
            const SizedBox(height: 16),
            TvFocusable(
              onPressed: widget.onRetry,
              builder: (_, isFocused) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                color: isFocused ? AppTheme.accentBlueBright : AppTheme.accentBlue,
                child: const Text(
                  'Muat Ulang Live TV',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final preset = _aspectPresets[_aspectIndex];

    return Stack(
      fit: StackFit.expand,
      children: [
        // Lapisan dasar: TV Guide saat normal, hitam pekat saat Fullscreen
        if (!_isFullscreen)
          _buildTvGuideLayout()
        else
          const Positioned.fill(child: ColoredBox(color: Colors.black)),

        // SATU widget Video persisten agar perpindahan Preview <-> Fullscreen tanpa remount/pause
        Positioned(
          top: _isFullscreen ? 0 : 14,
          right: _isFullscreen ? 0 : 16,
          left: _isFullscreen ? 0 : null,
          bottom: _isFullscreen ? 0 : null,
          width: _isFullscreen ? null : 306,
          height: _isFullscreen ? null : 170,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(_isFullscreen ? 0 : 7),
            child: ColoredBox(
              color: Colors.black,
              child: RepaintBoundary(
                child: Video(
                  key: const ValueKey('persistent_live_video'),
                  controller: widget.videoController,
                  controls: NoVideoControls,
                  pauseUponEnteringBackgroundMode: false,
                  fit: preset.fit,
                  aspectRatio: preset.aspectRatio,
                ),
              ),
            ),
          ),
        ),

        // Overlay kotak Preview (saat TV Guide) atau Overlay Fullscreen TiviMate
        if (!_isFullscreen)
          Positioned(
            top: 14,
            right: 16,
            width: 306,
            height: 170,
            child: _buildPreviewOverlayBox(),
          )
        else
          Positioned.fill(child: _buildFullscreenOverlayLayer()),
      ],
    );
  }

  // ===========================================================================
  // 1. MODE TV GUIDE (3-COLUMN CASCADING LAYOUT + TOP PREVIEW SPLIT VIEW)
  // ===========================================================================
  Widget _buildTvGuideLayout() {
    final highlighted = _focusedChannel ?? _playingChannel;
    final highlightedEpg =
        highlighted != null ? (_epgCache[highlighted.streamId] ?? []) : <EpgListing>[];
    final currentProgram = highlightedEpg.isNotEmpty ? highlightedEpg.first : null;
    final visibleChannels = _channelsForGroup(_selectedGroupId);

    return Column(
      children: [
        // BAGIAN ATAS: Split View (Detail EPG Kiri + Live Video Preview Kanan Atas)
        Container(
          height: 196,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          decoration: const BoxDecoration(
            color: AppTheme.surface,
            border: Border(
              bottom: BorderSide(color: AppTheme.borderSubtle, width: 1),
            ),
          ),
          child: Row(
            children: [
              // Kiri: Sinopsis EPG & Info Stream
              Expanded(
                child: highlighted == null
                    ? const Center(
                        child: Text(
                          'Pilih saluran untuk melihat detail program EPG.',
                          style: TextStyle(color: AppTheme.textSecondary),
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _ChannelLogoBox(url: highlighted.streamIcon, size: 38),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (highlighted.num > 0)
                                          Container(
                                            margin: const EdgeInsets.only(right: 8),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppTheme.surfaceElevated,
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              '${highlighted.num}',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: AppTheme.textSecondary,
                                              ),
                                            ),
                                          ),
                                        Expanded(
                                          child: Text(
                                            highlighted.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 19,
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.textPrimary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 1.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppTheme.danger,
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: const Text(
                                            'LIVE',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          _playingChannel?.streamId == highlighted.streamId
                                              ? _qualityBadgeText()
                                              : widget.liveFormat.toUpperCase(),
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: AppTheme.accentBlueBright,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Text(
                                          DateFormat('HH:mm').format(DateTime.now()),
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: AppTheme.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (currentProgram != null) ...[
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    currentProgram.title.isNotEmpty
                                        ? currentProgram.title
                                        : 'Acara Berlangsung',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                                if (currentProgram.timeRangeLabel.isNotEmpty)
                                  Text(
                                    currentProgram.timeRangeLabel,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.accentBlueBright,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: currentProgram.progress > 0
                                    ? currentProgram.progress
                                    : 0.25,
                                minHeight: 3,
                                backgroundColor: AppTheme.borderSubtle,
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  AppTheme.accentBlue,
                                ),
                              ),
                            ),
                            const SizedBox(height: 7),
                            Expanded(
                              child: Text(
                                currentProgram.description.isNotEmpty
                                    ? currentProgram.description
                                    : 'Tidak ada deskripsi program untuk siaran ini.',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  height: 1.35,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ),
                          ] else
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'EPG tidak tersedia. Tekan OK untuk preview, tekan OK lagi pada saluran aktif untuk Fullscreen.',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          const Text(
                            'OK: Preview  •  OK 2×: Fullscreen  •  Tahan OK: Favorit',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppTheme.textMuted,
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(width: 18),
              // Slot kosong untuk kotak Video Preview Live (diisi oleh Video persisten di Stack luar)
              const SizedBox(width: 306, height: 170),
            ],
          ),
        ),

        // BAGIAN BAWAH: 3 Kolom Cascading (Grup | Saluran | TV Guide Horizontal)
        Expanded(
          child: Row(
            children: [
              // KOLOM 1: Daftar Grup / Kategori dengan jumlah saluran
              Container(
                width: 205,
                decoration: const BoxDecoration(
                  color: AppTheme.surface,
                  border: Border(
                    right: BorderSide(color: AppTheme.borderSubtle, width: 1),
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.centerLeft,
                      decoration: const BoxDecoration(
                        color: AppTheme.surfacePanel,
                        border: Border(
                          bottom: BorderSide(
                            color: AppTheme.borderSubtle,
                            width: 1,
                          ),
                        ),
                      ),
                      child: const Text(
                        'GRUP SALURAN',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textMuted,
                          letterSpacing: 0.7,
                        ),
                      ),
                    ),
                    Expanded(
                      child: FocusTraversalGroup(
                        policy: OrderedTraversalPolicy(),
                        child: _buildGroupListView(
                          onSelectGroup: (groupId) {
                            setState(() => _selectedGroupId = groupId);
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // KOLOM 2 + KOLOM 3: Daftar Saluran sejajar lurus dengan Timeline EPG Horizontal
              Expanded(
                child: Column(
                  children: [
                    // Header Kolom Saluran & Timeline EPG
                    Container(
                      height: 34,
                      decoration: const BoxDecoration(
                        color: AppTheme.surfacePanel,
                        border: Border(
                          bottom: BorderSide(
                            color: AppTheme.borderSubtle,
                            width: 1,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 286,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            alignment: Alignment.centerLeft,
                            decoration: const BoxDecoration(
                              border: Border(
                                right: BorderSide(
                                  color: AppTheme.borderSubtle,
                                  width: 1,
                                ),
                              ),
                            ),
                            child: Text(
                              'SALURAN (${visibleChannels.length})',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textMuted,
                                letterSpacing: 0.7,
                              ),
                            ),
                          ),
                          Expanded(child: _buildEpgTimelineHeader()),
                        ],
                      ),
                    ),
                    // Daftar Baris Saluran + Grid EPG Horizontal
                    Expanded(
                      child: visibleChannels.isEmpty
                          ? const Center(
                              child: Text(
                                'Tidak ada saluran di grup ini.',
                                style: TextStyle(color: AppTheme.textSecondary),
                              ),
                            )
                          : FocusTraversalGroup(
                              policy: OrderedTraversalPolicy(),
                              child: ListView.builder(
                                itemExtent: 64,
                                itemCount: visibleChannels.length,
                                itemBuilder: (context, index) {
                                  final ch = visibleChannels[index];
                                  final isActivePreview =
                                      _playingChannel?.streamId == ch.streamId;
                                  final isFav = _isFavorite(ch.streamId);
                                  final epgList = _epgCache[ch.streamId] ?? [];
                                  final nowEpg =
                                      epgList.isNotEmpty ? epgList.first : null;

                                  return TvFocusable(
                                    focusNode:
                                        index == 0 ? _firstChannelFocus : null,
                                    autofocus: index == 0,
                                    borderRadius: BorderRadius.circular(6),
                                    focusBorderColor: AppTheme.focusHighlight,
                                    borderWidth: 1.8,
                                    onFocus: () {
                                      setState(() => _focusedChannel = ch);
                                      _loadEpgForChannelAndNeighbors(ch);
                                    },
                                    onPressed: () => _onChannelActivated(ch),
                                    onLongPress: () => _toggleFavorite(ch),
                                    builder: (_, isFocused) {
                                      return Container(
                                        decoration: BoxDecoration(
                                          color: isFocused
                                              ? AppTheme.accentBlue
                                              : (isActivePreview
                                                  ? AppTheme.surfaceElevated
                                                  : AppTheme.background),
                                          border: const Border(
                                            bottom: BorderSide(
                                              color: AppTheme.borderSubtle,
                                              width: 0.8,
                                            ),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            // KOLOM 2: Info Saluran
                                            Container(
                                              width: 286,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 8,
                                              ),
                                              decoration: BoxDecoration(
                                                border: Border(
                                                  right: BorderSide(
                                                    color: isFocused
                                                        ? Colors.white
                                                            .withAlpha(60)
                                                        : AppTheme.borderSubtle,
                                                    width: 1,
                                                  ),
                                                ),
                                              ),
                                              child: Row(
                                                children: [
                                                  SizedBox(
                                                    width: 30,
                                                    child: Text(
                                                      '${ch.num > 0 ? ch.num : index + 1}',
                                                      textAlign: TextAlign.center,
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: isFocused
                                                            ? Colors.white
                                                            : AppTheme.textMuted,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  _ChannelLogoBox(
                                                    url: ch.streamIcon,
                                                    size: 34,
                                                  ),
                                                  const SizedBox(width: 10),
                                                  Expanded(
                                                    child: Column(
                                                      mainAxisAlignment:
                                                          MainAxisAlignment
                                                              .center,
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          ch.name,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 13.5,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: isFocused
                                                                ? Colors.white
                                                                : AppTheme
                                                                    .textPrimary,
                                                          ),
                                                        ),
                                                        const SizedBox(height: 2),
                                                        Text(
                                                          nowEpg != null &&
                                                                  nowEpg.title
                                                                      .isNotEmpty
                                                              ? nowEpg.title
                                                              : 'Siaran Langsung',
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            color: isFocused
                                                                ? Colors.white
                                                                    .withAlpha(
                                                                        220)
                                                                : AppTheme
                                                                    .textSecondary,
                                                          ),
                                                        ),
                                                        const SizedBox(height: 3),
                                                        ClipRRect(
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(2),
                                                          child:
                                                              LinearProgressIndicator(
                                                            value: nowEpg != null &&
                                                                    nowEpg.progress >
                                                                        0
                                                                ? nowEpg
                                                                    .progress
                                                                : 0.0,
                                                            minHeight: 2.5,
                                                            backgroundColor:
                                                                isFocused
                                                                    ? Colors
                                                                        .white
                                                                        .withAlpha(
                                                                            60)
                                                                    : AppTheme
                                                                        .borderSubtle,
                                                            valueColor:
                                                                AlwaysStoppedAnimation<
                                                                    Color>(
                                                              isFocused
                                                                  ? Colors.white
                                                                  : AppTheme
                                                                      .accentBlue,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  if (isActivePreview)
                                                    Padding(
                                                      padding:
                                                          const EdgeInsets.only(
                                                        left: 6,
                                                      ),
                                                      child: Icon(
                                                        Icons.equalizer_rounded,
                                                        size: 16,
                                                        color: isFocused
                                                            ? Colors.white
                                                            : AppTheme
                                                                .accentBlueBright,
                                                      ),
                                                    ),
                                                  if (isFav)
                                                    Padding(
                                                      padding:
                                                          const EdgeInsets.only(
                                                        left: 4,
                                                      ),
                                                      child: Icon(
                                                        Icons.star_rounded,
                                                        size: 15,
                                                        color: isFocused
                                                            ? Colors.white
                                                            : AppTheme.warning,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),

                                            // KOLOM 3: Grid EPG Horizontal Sejajar Baris Saluran
                                            Expanded(
                                              child: _buildHorizontalEpgRow(
                                                epgList,
                                                isRowFocused: isFocused,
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
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGroupListView({required ValueChanged<String> onSelectGroup}) {
    final allGroups = <_GroupEntry>[
      _GroupEntry(_groupAll, 'All Channels', _groupCount(_groupAll)),
      _GroupEntry(_groupFavorites, 'Favorites', _groupCount(_groupFavorites)),
      for (final c in widget.categories)
        if (c.categoryId != 'all')
          _GroupEntry(c.categoryId, c.categoryName, _groupCount(c.categoryId)),
    ];

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
      itemCount: allGroups.length,
      itemBuilder: (context, index) {
        final g = allGroups[index];
        final isSelected = g.id == _selectedGroupId;
        return TvFocusable(
          borderRadius: BorderRadius.circular(6),
          focusBorderColor: AppTheme.focusHighlight,
          borderWidth: 1.6,
          onPressed: () => onSelectGroup(g.id),
          onFocus: () => onSelectGroup(g.id),
          builder: (_, isFocused) {
            return Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              color: isFocused
                  ? AppTheme.accentBlue
                  : (isSelected ? AppTheme.surfaceElevated : Colors.transparent),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      g.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isSelected || isFocused
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: isFocused
                            ? Colors.white
                            : (isSelected
                                ? AppTheme.textPrimary
                                : AppTheme.textSecondary),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${g.count}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isFocused
                          ? Colors.white.withAlpha(220)
                          : AppTheme.textMuted,
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildEpgTimelineHeader() {
    final now = DateTime.now();
    final fmt = DateFormat('HH:mm');
    final slots = [
      now,
      now.add(const Duration(minutes: 30)),
      now.add(const Duration(hours: 1)),
      now.add(const Duration(minutes: 90)),
    ];
    return Row(
      children: slots.asMap().entries.map((entry) {
        final idx = entry.key;
        final t = entry.value;
        return Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.centerLeft,
            decoration: const BoxDecoration(
              border: Border(
                right: BorderSide(color: AppTheme.borderSubtle, width: 0.8),
              ),
            ),
            child: Row(
              children: [
                if (idx == 0)
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: const BoxDecoration(
                      color: AppTheme.accentBlue,
                      shape: BoxShape.circle,
                    ),
                  ),
                Text(
                  idx == 0 ? 'Sekarang (${fmt.format(t)})' : fmt.format(t),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: idx == 0
                        ? AppTheme.accentBlueBright
                        : AppTheme.textMuted,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildHorizontalEpgRow(
    List<EpgListing> listings, {
    required bool isRowFocused,
  }) {
    if (listings.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.centerLeft,
        child: Text(
          'Tidak ada data EPG',
          style: TextStyle(
            fontSize: 12,
            color: isRowFocused ? Colors.white.withAlpha(180) : AppTheme.textMuted,
          ),
        ),
      );
    }

    final visible = listings.take(3).toList();
    return Row(
      children: visible.asMap().entries.map((entry) {
        final idx = entry.key;
        final item = entry.value;
        final isNow = idx == 0;
        return Expanded(
          flex: isNow ? 4 : 3,
          child: Container(
            height: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isRowFocused
                  ? Colors.white.withAlpha(isNow ? 30 : 12)
                  : (isNow
                      ? AppTheme.surfacePanel
                      : AppTheme.surface.withAlpha(150)),
              border: Border(
                right: BorderSide(
                  color: isRowFocused
                      ? Colors.white.withAlpha(45)
                      : AppTheme.borderSubtle,
                  width: 0.8,
                ),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title.isNotEmpty ? item.title : 'Program TV',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: isNow ? FontWeight.w700 : FontWeight.w500,
                    color: isRowFocused
                        ? Colors.white
                        : (isNow ? AppTheme.textPrimary : AppTheme.textSecondary),
                  ),
                ),
                const SizedBox(height: 3),
                if (item.timeRangeLabel.isNotEmpty)
                  Text(
                    item.timeRangeLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: isRowFocused
                          ? Colors.white.withAlpha(205)
                          : (isNow
                              ? AppTheme.accentBlueBright
                              : AppTheme.textMuted),
                    ),
                  ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildPreviewOverlayBox() {
    return TvFocusable(
      borderRadius: BorderRadius.circular(7),
      onPressed: _enterFullscreen,
      builder: (_, isFocused) {
        return SizedBox(
          width: 306,
          height: 170,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_isBuffering && _playerError == null)
                const Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: AppTheme.accentBlue,
                    ),
                  ),
                ),
              if (_playerError != null)
                Container(
                  color: Colors.black.withAlpha(190),
                  padding: const EdgeInsets.all(10),
                  child: const Center(
                    child: Text(
                      'Stream Preview Error\nTekan OK untuk cek di Fullscreen',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppTheme.danger,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  color: Colors.black.withAlpha(170),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.play_arrow_rounded,
                        size: 14,
                        color: AppTheme.accentBlueBright,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          _playingChannel?.name ?? 'Preview',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.fullscreen_rounded,
                        size: 15,
                        color: isFocused
                            ? AppTheme.accentBlueBright
                            : AppTheme.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ===========================================================================
  // 2. MODE FULLSCREEN TIVIMATE + OVERLAYS
  // ===========================================================================
  Widget _buildFullscreenOverlayLayer() {
    final preset = _aspectPresets[_aspectIndex];
    final ch = _playingChannel;
    final epg = ch != null ? (_epgCache[ch.streamId] ?? []) : <EpgListing>[];
    final nowEpg = epg.isNotEmpty ? epg.first : null;
    final nextEpg = epg.length > 1 ? epg[1] : null;

    return Focus(
      focusNode: _fullscreenRootFocus,
      autofocus: true,
      onKeyEvent: _handleFullscreenKey,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (_showChannelOverlay || _showQuickMenu) {
            setState(() {
              _showChannelOverlay = false;
              _showQuickMenu = false;
            });
            _fullscreenRootFocus.requestFocus();
          } else {
            setState(() => _showInfoBar = !_showInfoBar);
            if (_showInfoBar) _scheduleInfoBarHide();
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [

              // Buffering indicator
              if (_isBuffering && _playerError == null)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.background.withAlpha(210),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: AppTheme.accentBlue,
                          ),
                        ),
                        SizedBox(width: 12),
                        Text(
                          'Memuat siaran...',
                          style: TextStyle(color: Colors.white, fontSize: 13.5),
                        ),
                      ],
                    ),
                  ),
                ),

              // Error banner
              if (_playerError != null)
                Center(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 480),
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppTheme.surfacePanel.withAlpha(240),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.danger),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Gagal Memutar Saluran',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _playerError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TvFocusable(
                              autofocus: true,
                              onPressed: () {
                                if (ch != null) {
                                  _playInPreview(
                                    ch,
                                    debounce: Duration.zero,
                                    forceReopen: true,
                                  );
                                }
                              },
                              builder: (_, isFocused) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 9,
                                ),
                                color: isFocused
                                    ? AppTheme.accentBlue
                                    : AppTheme.surfaceElevated,
                                child: const Text('Coba Lagi'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            TvFocusable(
                              onPressed: _toggleLiveFormat,
                              builder: (_, isFocused) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 9,
                                ),
                                color: isFocused
                                    ? AppTheme.accentBlue
                                    : AppTheme.surfaceElevated,
                                child: Text(
                                  'Ubah ke ${widget.liveFormat == 'ts' ? 'HLS' : 'TS'}',
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            TvFocusable(
                              onPressed: _exitFullscreen,
                              builder: (_, isFocused) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 9,
                                ),
                                color: isFocused
                                    ? AppTheme.accentBlue
                                    : AppTheme.surfaceElevated,
                                child: const Text('TV Guide'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

              // OSD Singkat Pojok Kanan Atas
              if (_osdMessage.isNotEmpty)
                Positioned(
                  top: 24,
                  right: 28,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.background.withAlpha(220),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: AppTheme.accentBlue),
                    ),
                    child: Text(
                      _osdMessage,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),

              // OVERLAY 1: INFO BAR TRANSPARAN DI BAWAH (Tekan OK / Zapping)
              if (_showInfoBar && !_showChannelOverlay && !_showQuickMenu && ch != null)
                Positioned(
                  left: 28,
                  right: 28,
                  bottom: 24,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.background.withAlpha(220),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.borderSubtle),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            _ChannelLogoBox(url: ch.streamIcon, size: 52),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      if (ch.num > 0)
                                        Text(
                                          '${ch.num}  ',
                                          style: const TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.accentBlueBright,
                                          ),
                                        ),
                                      Expanded(
                                        child: Text(
                                          ch.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        DateFormat('HH:mm').format(DateTime.now()),
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          nowEpg != null && nowEpg.title.isNotEmpty
                                              ? '${nowEpg.title} (${nowEpg.timeRangeLabel})'
                                              : 'Siaran Langsung',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: AppTheme.textPrimary,
                                          ),
                                        ),
                                      ),
                                      if (nextEpg != null && nextEpg.title.isNotEmpty) ...[
                                        const SizedBox(width: 16),
                                        Text(
                                          'Berikutnya: ${nextEpg.title}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 7),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(2),
                                    child: LinearProgressIndicator(
                                      value: nowEpg != null && nowEpg.progress > 0
                                          ? nowEpg.progress
                                          : 0.25,
                                      minHeight: 3,
                                      backgroundColor: AppTheme.borderSubtle,
                                      valueColor: const AlwaysStoppedAnimation<Color>(
                                        AppTheme.accentBlue,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.surfaceElevated,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                _qualityBadgeText(),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.accentBlueBright,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.surfaceElevated,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                'Rasio: ${preset.label}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ),
                            const Spacer(),
                            const Text(
                              'Kiri: Daftar Saluran  •  Atas/Bawah: Zapping  •  Kanan / Tahan OK: Menu',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppTheme.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

              // OVERLAY 2: DAFTAR GRUP & SALURAN TRANSPARAN DI SISI KIRI (Tekan Kiri)
              if (_showChannelOverlay) _buildLeftChannelOverlay(),

              // OVERLAY 3: QUICK MENU TIVIMATE DI SISI KANAN (Tekan Kanan / Tahan OK)
              if (_showQuickMenu) _buildRightQuickMenu(),
            ],
          ),
      ),
    );
  }

  Widget _buildLeftChannelOverlay() {
    final visible = _channelsForGroup(_selectedGroupId);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: 560,
        height: double.infinity,
        decoration: BoxDecoration(
          color: AppTheme.background.withAlpha(226),
          border: const Border(
            right: BorderSide(color: AppTheme.borderSubtle, width: 1),
          ),
        ),
        child: SafeArea(
          child: Row(
            children: [
              // Grup
              Container(
                width: 195,
                decoration: const BoxDecoration(
                  border: Border(
                    right: BorderSide(color: AppTheme.borderSubtle, width: 1),
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.centerLeft,
                      child: const Text(
                        'GRUP',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textMuted,
                        ),
                      ),
                    ),
                    Expanded(
                      child: FocusTraversalGroup(
                        policy: OrderedTraversalPolicy(),
                        child: _buildGroupListView(
                          onSelectGroup: (id) {
                            setState(() => _selectedGroupId = id);
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Saluran
              Expanded(
                child: Column(
                  children: [
                    Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.centerLeft,
                      child: Row(
                        children: [
                          Text(
                            'SALURAN (${visible.length})',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textMuted,
                            ),
                          ),
                          const Spacer(),
                          const Text(
                            'Kanan / Back: Tutup',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: AppTheme.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: FocusTraversalGroup(
                        policy: OrderedTraversalPolicy(),
                        child: ListView.builder(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          itemExtent: 54,
                          itemCount: visible.length,
                          itemBuilder: (_, idx) {
                            final ch = visible[idx];
                            final isCurrent =
                                _playingChannel?.streamId == ch.streamId;
                            final epg = _epgCache[ch.streamId];
                            final nowTitle = (epg != null && epg.isNotEmpty)
                                ? epg.first.title
                                : '';

                            return TvFocusable(
                              focusNode: idx == 0 ? _overlayFirstFocus : null,
                              autofocus: idx == 0,
                              borderRadius: BorderRadius.circular(6),
                              focusBorderColor: AppTheme.focusHighlight,
                              borderWidth: 1.6,
                              onPressed: () {
                                _playInPreview(ch);
                                setState(() => _showChannelOverlay = false);
                                _fullscreenRootFocus.requestFocus();
                              },
                              onLongPress: () => _toggleFavorite(ch),
                              builder: (_, isFocused) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                color: isFocused
                                    ? AppTheme.accentBlue
                                    : (isCurrent
                                        ? AppTheme.surfaceElevated
                                        : Colors.transparent),
                                child: Row(
                                  children: [
                                    _ChannelLogoBox(
                                      url: ch.streamIcon,
                                      size: 30,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            ch.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: isFocused
                                                  ? Colors.white
                                                  : AppTheme.textPrimary,
                                            ),
                                          ),
                                          if (nowTitle.isNotEmpty)
                                            Text(
                                              nowTitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: isFocused
                                                    ? Colors.white.withAlpha(210)
                                                    : AppTheme.textSecondary,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (isCurrent)
                                      Icon(
                                        Icons.play_arrow_rounded,
                                        size: 18,
                                        color: isFocused
                                            ? Colors.white
                                            : AppTheme.accentBlueBright,
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRightQuickMenu() {
    final ch = _playingChannel;
    final isFav = ch != null && _isFavorite(ch.streamId);
    final preset = _aspectPresets[_aspectIndex];

    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        width: 310,
        height: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
        decoration: BoxDecoration(
          color: AppTheme.background.withAlpha(232),
          border: const Border(
            left: BorderSide(color: AppTheme.borderSubtle, width: 1),
          ),
        ),
        child: SafeArea(
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: ListView(
              children: [
                const Padding(
                  padding: EdgeInsets.only(left: 6, bottom: 12),
                  child: Text(
                    'MENU CEPAT',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textMuted,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                _QuickMenuItem(
                  focusNode: _quickMenuFirstFocus,
                  autofocus: true,
                  icon: isFav ? Icons.star_rounded : Icons.star_border_rounded,
                  label: isFav ? 'Hapus dari Favorit' : 'Tambah ke Favorit',
                  onPressed: () {
                    if (ch != null) _toggleFavorite(ch);
                  },
                ),
                const SizedBox(height: 6),
                _QuickMenuItem(
                  icon: Icons.bookmarks_rounded,
                  label: 'Daftar Saluran Favorit',
                  onPressed: _openFavoritesQuickPicker,
                ),
                const SizedBox(height: 6),
                _QuickMenuItem(
                  icon: Icons.audiotrack_rounded,
                  label: 'Audio Track (AC3 / EAC3)',
                  onPressed: () => _openTrackPicker(isAudio: true),
                ),
                const SizedBox(height: 6),
                _QuickMenuItem(
                  icon: Icons.subtitles_rounded,
                  label: 'Subtitles',
                  onPressed: () => _openTrackPicker(isAudio: false),
                ),
                const SizedBox(height: 6),
                _QuickMenuItem(
                  icon: Icons.sync_rounded,
                  label:
                      'Sinkronisasi Audio (${formatAudioDelayMs(MediaPlayerManager.instance.audioDelayMs)})',
                  onPressed: () async {
                    await showAudioSyncDialog(context);
                    if (mounted) setState(() {});
                  },
                ),
                const SizedBox(height: 6),
                _QuickMenuItem(
                  icon: Icons.aspect_ratio_rounded,
                  label: 'Rasio Aspek: ${preset.label}',
                  onPressed: _cycleAspectRatio,
                ),
                const SizedBox(height: 6),
                _QuickMenuItem(
                  icon: Icons.swap_horiz_rounded,
                  label: 'Format: ${widget.liveFormat.toUpperCase()}',
                  onPressed: _toggleLiveFormat,
                ),
                if (widget.onDecoderModeChanged != null) ...[
                  const SizedBox(height: 6),
                  _QuickMenuItem(
                    icon: Icons.memory_rounded,
                    label: 'Decoder: ${decoderModeLabel(widget.decoderMode)}',
                    onPressed: () {
                      const order = ['hw_plus', 'hw', 'sw'];
                      final nextIdx =
                          (order.indexOf(widget.decoderMode) + 1) % order.length;
                      final nextMode = order[nextIdx];
                      _showOsd('Decoder: ${decoderModeLabel(nextMode)}');
                      widget.onDecoderModeChanged?.call(nextMode);
                    },
                  ),
                ],
                const SizedBox(height: 6),
                _QuickMenuItem(
                  icon: Icons.view_list_rounded,
                  label: 'Kembali ke TV Guide',
                  onPressed: _exitFullscreen,
                ),
                const SizedBox(height: 6),
                _QuickMenuItem(
                  icon: Icons.close_rounded,
                  label: 'Tutup Menu',
                  onPressed: () {
                    setState(() => _showQuickMenu = false);
                    _fullscreenRootFocus.requestFocus();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupEntry {
  final String id;
  final String name;
  final int count;

  const _GroupEntry(this.id, this.name, this.count);
}

class _ChannelLogoBox extends StatelessWidget {
  final String url;
  final double size;

  const _ChannelLogoBox({required this.url, required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppTheme.surfacePanel,
        borderRadius: BorderRadius.circular(5),
      ),
      child: url.isNotEmpty
          ? CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.contain,
              errorWidget: (_, __, ___) => const Icon(
                Icons.tv_rounded,
                size: 16,
                color: AppTheme.textMuted,
              ),
            )
          : const Icon(
              Icons.tv_rounded,
              size: 16,
              color: AppTheme.textMuted,
            ),
    );
  }
}

class _QuickMenuItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  final bool autofocus;

  const _QuickMenuItem({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.focusNode,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(7),
      focusBorderColor: AppTheme.focusHighlight,
      borderWidth: 1.6,
      onPressed: onPressed,
      builder: (_, isFocused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        color: isFocused ? AppTheme.accentBlue : AppTheme.surfacePanel,
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: isFocused ? Colors.white : AppTheme.accentBlueBright,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: isFocused ? Colors.white : AppTheme.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
